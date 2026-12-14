import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('分类目录一次返回全部数据，停止分页但保留显式刷新', () async {
    final liveSite = _CategoriesSite();
    final controller = CategoryListController(
      Site(
        id: 'categories',
        name: 'categories',
        logo: '',
        iconData: Sites.allSites[Constant.kHuya]!.iconData,
        liveSite: liveSite,
      ),
    );
    addTearDown(controller.onClose);

    await controller.loadData();
    expect(controller.list.single.id, 'all');
    expect(controller.list.single.children.single.id, 'child');
    expect(controller.canLoadMore.value, isFalse);
    await controller.loadData();
    expect(liveSite.requests, 1);
    await controller.refreshData();
    expect(liveSite.requests, 2);
    expect(controller.list, hasLength(1));
  });

  test('历史一次读取全部记录，结束后不重复读库', () async {
    final db = Get.put<DBService>(_HistoryDb()) as _HistoryDb;
    final controller = HistoryController();
    addTearDown(controller.onClose);

    await controller.loadData();
    expect(controller.list.single.id, 'huya-history');
    expect(controller.canLoadMore.value, isFalse);
    await controller.loadData();
    expect(db.reads, 1);
    await controller.refreshData();
    expect(db.reads, 2);
    expect(controller.list, hasLength(1));
  });

  test('关注的全部、直播、离线及自定义标签均是完整单页结果', () async {
    Get.put<AppSettingsController>(_Settings());
    final service = Get.put<FollowService>(_Follows());
    final live = _follow('live');
    final offline = _follow('offline');
    service.followList.assignAll([live, offline]);
    service.liveList.assignAll([live]);
    service.notLiveList.assignAll([offline]);
    final custom = FollowUserTag(id: 'custom', tag: '收藏', userId: [live.id]);
    service.followTagList.add(custom);

    for (final (tag, ids) in [
      ('全部', [live.id, offline.id]),
      ('直播中', [live.id]),
      ('未开播', [offline.id]),
      ('收藏', [live.id]),
    ]) {
      final controller = FollowUserController()
        ..filterMode.value = tag == custom.tag
            ? custom
            : FollowUserTag(id: tag, tag: tag, userId: []);
      addTearDown(controller.onClose);
      await controller.loadData();
      expect(controller.list.map((follow) => follow.id), ids);
      expect(controller.canLoadMore.value, isFalse);
      await controller.loadData();
      expect(controller.list.map((follow) => follow.id), ids);
    }
  });
}

class _CategoriesSite extends LiveSite {
  int requests = 0;

  @override
  Future<List<LiveCategory>> getCategores() async {
    requests++;
    return [
      LiveCategory(
        id: 'all',
        name: '全部',
        children: [
          LiveSubCategory(id: 'child', name: '子分类', parentId: 'all'),
        ],
      ),
    ];
  }
}

class _HistoryDb extends DBService {
  int reads = 0;

  @override
  List<History> getHistories() {
    reads++;
    return [
      History(
        id: 'huya-history',
        roomId: 'history',
        siteId: 'huya',
        userName: 'history',
        face: '',
        updateTime: DateTime(2026),
      ),
    ];
  }
}

class _Follows extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

FollowUser _follow(String roomId) => FollowUser(
  id: 'huya-$roomId',
  roomId: roomId,
  siteId: 'huya',
  userName: roomId,
  face: '',
  addTime: DateTime(2026),
);
