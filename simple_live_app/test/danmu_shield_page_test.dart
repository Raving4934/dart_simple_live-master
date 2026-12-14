import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late LocalStorageService storage;

  setUpAll(() async {
    Get.testMode = true;
    directory = await Directory.systemTemp.createTemp('shield_page_test_');
    Hive.init(directory.path);
    storage = Get.put(LocalStorageService());
    await storage.init();
  });

  setUp(() async {
    await storage.shieldBox.clear();
  });

  tearDown(() {
    Get.delete<DanmuShieldController>(force: true);
    Get.delete<AppSettingsController>(force: true);
  });

  tearDownAll(() async {
    await Hive.close();
    Get.reset();
    await directory.delete(recursive: true);
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    double keyboardInset = 0,
  }) async {
    await tester.binding.setSurfaceSize(size);
    Get.put(AppSettingsController());
    Get.put(DanmuShieldController());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: brightness == Brightness.light
            ? AppStyle.light()
            : AppStyle.darkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            viewInsets: EdgeInsets.only(bottom: keyboardInset),
          ),
          child: child!,
        ),
        home: const DanmuShieldPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> persistInteraction(
    WidgetTester tester,
    Future<void> Function() action,
  ) async {
    await tester.runAsync(() async {
      await action();
      await storage.synchronizedWrite<void>(() {});
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
  }

  testWidgets('空规则首帧正常显示空态', (tester) async {
    await pumpPage(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.text('已添加 0 个规则'), findsOneWidget);
    expect(find.text('暂无屏蔽规则'), findsOneWidget);
  });

  testWidgets('历史规则首次展示并响应外部同步替换', (tester) async {
    await tester.runAsync(() => storage.shieldBox.add('旧关键词'));
    await pumpPage(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('旧关键词'), findsOneWidget);
    expect(find.text('已添加 1 个规则'), findsOneWidget);
    expect(find.text('暂无屏蔽规则'), findsNothing);

    final settings = Get.find<AppSettingsController>();
    await tester.runAsync(
      () => settings.mergeShieldList(['新关键词', r'/\d+/'], overlay: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('旧关键词'), findsNothing);
    expect(find.text('新关键词'), findsOneWidget);
    expect(find.text(r'/\d+/'), findsOneWidget);
    expect(find.text('已添加 2 个规则'), findsOneWidget);
    expect(storage.shieldBox.keys.toSet(), {'新关键词', r'/\d+/'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('按钮和键盘提交实时更新规则并保持去重与持久化', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField), '  关键词  ');
    await persistInteraction(
      tester,
      () => tester.tap(find.byType(FilledButton)),
    );

    expect(find.text('关键词'), findsOneWidget);
    expect(find.text('已添加 1 个规则'), findsOneWidget);
    expect(find.text('暂无屏蔽规则'), findsNothing);
    expect(Get.find<DanmuShieldController>().textEditingController.text, '');

    for (final rule in [r'/\d+/', '关键词']) {
      await tester.enterText(find.byType(TextField), rule);
      await persistInteraction(
        tester,
        () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
    }

    expect(find.text('已添加 2 个规则'), findsOneWidget);
    expect(find.text(r'/\d+/'), findsOneWidget);
    expect(storage.shieldBox.values.toSet(), {'关键词', r'/\d+/'});
    expect(Get.find<DanmuShieldController>().textEditingController.text, '');
  });

  testWidgets('移除最后一条规则恢复空态并删除历史存储键', (tester) async {
    await tester.runAsync(() => storage.shieldBox.add('待删除'));
    await pumpPage(tester);
    await persistInteraction(tester, () => tester.tap(find.text('待删除')));

    expect(find.text('待删除'), findsNothing);
    expect(find.text('已添加 0 个规则'), findsOneWidget);
    expect(find.text('暂无屏蔽规则'), findsOneWidget);
    expect(storage.shieldBox.values, isEmpty);
    expect(Get.find<AppSettingsController>().shieldList, isEmpty);
  });

  for (final brightness in Brightness.values) {
    testWidgets('窄屏大字体和键盘下长规则可滚动删除 ${brightness.name}', (tester) async {
      final rule = List.filled(20, '长关键词').join();
      await tester.runAsync(() => storage.shieldBox.put(rule, rule));
      await pumpPage(
        tester,
        size: const Size(320, 640),
        brightness: brightness,
        textScale: 1.6,
        keyboardInset: 280,
      );
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text(rule),
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final bounds = tester.getRect(find.text(rule));
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));

      await persistInteraction(tester, () => tester.tap(find.text(rule)));
      expect(find.text('暂无屏蔽规则'), findsOneWidget);
      expect(storage.shieldBox.values, isEmpty);
    });
  }
}
