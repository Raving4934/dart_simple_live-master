// The fixture only initializes the two persisted ordering settings.
// ignore_for_file: must_call_super
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

const _visible = [
  Constant.kBiliBili,
  Constant.kDouyu,
  Constant.kHuya,
  Constant.kDouyin,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late LocalStorageService storage;
  late AppSettingsController settings;
  late IndexedSettingsController controller;

  setUp(() async {
    Get.testMode = true;
    directory = await Directory.systemTemp.createTemp('indexed_settings_');
    Hive.init(directory.path);
    storage = Get.put(LocalStorageService());
    await storage.init();
    settings = Get.put<AppSettingsController>(_SortSettings());
    controller = Get.put(IndexedSettingsController());
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<List<String>> seed(int hiddenPosition) async {
    final order = List<String>.of(_visible)
      ..insert(hiddenPosition, Constant.kTwitch);
    await storage.setValue(LocalStorageService.kSiteSort, order.join(','));
    settings.initSiteSort();
    return order;
  }

  final moves = [
    (from: 0, to: 3, expected: ['douyu', 'huya', 'douyin', 'bilibili']),
    (from: 3, to: 0, expected: ['douyin', 'bilibili', 'douyu', 'huya']),
    (from: 1, to: 2, expected: ['bilibili', 'huya', 'douyu', 'douyin']),
    (from: 2, to: 1, expected: ['bilibili', 'huya', 'douyu', 'douyin']),
    (from: 2, to: 2, expected: _visible),
  ];

  for (final hiddenPosition in [0, 2, 4]) {
    for (final move in moves) {
      test(
        'visible move ${move.from} to ${move.to} keeps Twitch at $hiddenPosition',
        () async {
          final initial = await seed(hiddenPosition);
          final homeOrder = settings.homeSort.toList();

          // onReorderItem already reports the destination after removal.
          controller.updateSiteSort(move.from, move.to);
          await storage.flush();

          expect(Sites.supportSites.map((site) => site.id), move.expected);
          expect(settings.siteSort[hiddenPosition], Constant.kTwitch);
          expect(settings.siteSort.toSet(), initial.toSet());
          expect(settings.siteSort, hasLength(initial.length));
          expect(settings.homeSort, homeOrder);
          expect(
            storage.settingsBox.get(LocalStorageService.kSiteSort),
            settings.siteSort.join(','),
          );
        },
      );
    }
  }

  test('repeated moves and Hive reopen keep one complete ordering', () async {
    final initial = await seed(2);
    controller.updateSiteSort(0, 3);
    expect(Sites.supportSites.map((site) => site.id), [
      'douyu',
      'huya',
      'douyin',
      'bilibili',
    ]);
    controller.updateSiteSort(3, 0);
    controller.updateSiteSort(0, 3);
    await storage.flush();
    final saved = settings.siteSort.toList();

    await Hive.close();
    await storage.init();
    settings.initSiteSort();

    expect(settings.siteSort, saved);
    expect(settings.siteSort[2], Constant.kTwitch);
    expect(settings.siteSort.toSet(), initial.toSet());
    expect(Sites.supportSites.map((site) => site.id), [
      'douyu',
      'huya',
      'douyin',
      'bilibili',
    ]);
    controller.updateSiteSort(3, 0);
    expect(settings.siteSort, initial);
  });

  test(
    'home ordering uses adjusted indices and leaves platform order intact',
    () async {
      final sites = await seed(0);
      final initial = Constant.allHomePages.keys.toList();

      controller.updateHomeSort(0, initial.length - 1);
      await storage.flush();

      expect(settings.homeSort, ['follow', 'category', 'user', 'recommend']);
      expect(
        storage.settingsBox.get(LocalStorageService.kHomeSort),
        'follow,category,user,recommend',
      );
      expect(settings.siteSort, sites);
      controller.updateHomeSort(initial.length - 1, 0);
      expect(settings.homeSort, initial);
    },
  );
}

class _SortSettings extends AppSettingsController {
  @override
  void onInit() {
    initSiteSort();
    initHomeSort();
  }
}
