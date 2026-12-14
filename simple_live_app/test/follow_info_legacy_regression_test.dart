// Test services skip application lifecycle timers.
// ignore_for_file: must_call_super
// Baseline-compatible red fixture: only existing public APIs are referenced.
// Intended destination: simple_live_app/test/follow_info_legacy_regression_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'support/smart_dialog_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Hive.registerAdapters);

  testWidgets('同 ID 刷新资料保留备注、时长、标签与运行时快照', (tester) async {
    await pumpSmartDialogHost(tester);
    await tester.runAsync(() async {
      Get.testMode = true;
      final directory = await Directory.systemTemp.createTemp(
        'follow_profile_legacy_',
      );
      Hive.init(directory.path);
      final database = Get.put(DBService());
      await database.init();
      final service = Get.put<FollowService>(_FollowService());
      Get.put(HistoryService());
      Get.put<AppSettingsController>(_Settings());
      Sites.allSites['profile-probe'] = Site(
        id: 'profile-probe',
        name: '离线测试站点',
        logo: '',
        iconData: Icons.live_tv,
        liveSite: _Site(),
      );
      final source =
          FollowUser(
              id: 'profile-probe_1',
              roomId: '1',
              siteId: 'profile-probe',
              userName: '旧名字',
              face: 'old-avatar',
              addTime: DateTime.utc(2025, 2, 3),
              watchDuration: '00:01:40',
              watchDurationSec: 100,
              syncDuration: 11,
              tag: '常看',
              remark: '人工备注',
              romanName: 'rgbz',
            )
            ..liveStatus.value = 2
            ..cover.value = 'cover'
            ..title.value = 'title'
            ..online.value = 123;
      final tag = FollowUserTag(
        id: 'm',
        tag: '常看',
        userId: ['before', source.id, 'after'],
      );
      final history = History(
        id: source.id,
        roomId: source.roomId,
        siteId: source.siteId,
        userName: source.userName,
        face: source.face,
        updateTime: DateTime.utc(2025, 6, 7),
        watchDuration: '00:01:40',
        syncDuration: 9,
      );
      await database.addFollow(source);
      await database.tagBox.put(tag.id, tag);
      await database.addOrUpdateHistory(history);
      service.followList.assignAll([source]);
      service.followTagList.assignAll([tag]);
      final controller = FollowInfoController()..followUser.value = source;
      try {
        await controller.refreshData();
        final updated = database.followBox.get(source.id)!;
        final updatedHistory = database.historyBox.get(source.id)!;
        expect(
          {
            'name': updated.userName,
            'avatar': updated.face,
            'remark': updated.remark,
            'watchDuration': updated.watchDuration,
            'watchDurationSec': updated.watchDurationSec,
            'syncDuration': updated.syncDuration,
            'addTime': updated.addTime,
            'tagMembers': database.tagBox.get('m')!.userId,
            'runtime': [
              updated.liveStatus.value,
              updated.cover.value,
              updated.title.value,
              updated.online.value,
            ],
            'historyDuration': updatedHistory.watchDuration,
            'historyPending': updatedHistory.syncDuration,
            'historyTime': updatedHistory.updateTime,
            'loading': controller.pageLoadding.value,
          },
          {
            'name': '新名字',
            'avatar': 'new-avatar',
            'remark': '人工备注',
            'watchDuration': '00:01:40',
            'watchDurationSec': 100,
            'syncDuration': 11,
            'addTime': DateTime.utc(2025, 2, 3),
            'tagMembers': ['before', source.id, 'after'],
            'runtime': [2, 'cover', 'title', 123],
            'historyDuration': '00:01:40',
            'historyPending': 9,
            'historyTime': DateTime.utc(2025, 6, 7),
            'loading': false,
          },
        );
      } finally {
        controller.onDelete();
        Sites.allSites.remove('profile-probe');
        await HistoryService.instance.stop();
        Get.reset();
        await Hive.close();
        await directory.delete(recursive: true);
      }
    });
    await dismissSmartDialogToasts(tester);
  });
}

class _FollowService extends FollowService {
  @override
  Future<void> onInit() async {}
  @override
  void liveListSort() {}
}

class _Settings extends AppSettingsController {
  _Settings() {
    siteSort.assignAll(['profile-probe']);
  }
  @override
  void onInit() {}
}

class _Site extends LiveSite {
  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async =>
      LiveRoomDetail(
        roomId: roomId,
        title: '最新标题',
        cover: '',
        userName: '新名字',
        userAvatar: 'new-avatar',
        online: 900,
        status: true,
        url: 'https://example.invalid/1',
      );
}
