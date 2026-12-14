import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('新查询立即开始，旧请求完成不能清除新请求的加载状态', () async {
    final (controller, site) = _controller();
    _setQuery(controller, 'old');
    final oldRequest = controller.refreshData();

    _setQuery(controller, 'new');
    final newRequest = controller.refreshData();
    expect(site.rooms.map((request) => request.keyword), ['old', 'new']);

    site.rooms[0].complete('old-room');
    await oldRequest;
    expect(controller.list, isEmpty);
    expect(controller.loadding, isTrue);
    expect(controller.pageLoadding.value, isTrue);

    site.rooms[1].complete('new-room', hasMore: false);
    await newRequest;
    expect(_roomIds(controller), ['new-room']);
    expect(controller.loadding, isFalse);
    expect(controller.currentPage, 2);
    expect(controller.canLoadMore.value, isFalse);
    await controller.loadData();
    expect(site.rooms, hasLength(2));
  });

  test('新结果先返回时，迟到的旧结果不能覆盖它', () async {
    final (controller, site) = _controller();
    _setQuery(controller, 'old');
    final oldRequest = controller.refreshData();
    _setQuery(controller, 'new');
    final newRequest = controller.refreshData();
    expect(site.rooms, hasLength(2));

    site.rooms[1].complete('new-room', hasMore: false);
    await newRequest;
    site.rooms[0].complete('old-room');
    await oldRequest;

    expect(_roomIds(controller), ['new-room']);
    expect(controller.currentPage, 2);
    expect(controller.canLoadMore.value, isFalse);
    await controller.loadData();
    expect(site.rooms, hasLength(2));
  });

  test('失效请求的错误不覆盖新查询，也不提前结束加载', () async {
    final (controller, site) = _controller();
    _setQuery(controller, 'old');
    final oldRequest = controller.refreshData();
    _setQuery(controller, 'new');
    final newRequest = controller.refreshData();

    site.rooms[0].completion.completeError(StateError('old query failed'));
    await oldRequest;
    expect(controller.pageError.value, isFalse);
    expect(controller.errorMsg.value, isEmpty);
    expect(controller.loadding, isTrue);
    expect(site.rooms, hasLength(2));

    site.rooms[1].complete('new-room');
    await newRequest;
    expect(_roomIds(controller), ['new-room']);
  });

  test('旧查询分页不能追加到新查询或推进新查询页码', () async {
    final (controller, site) = _controller();
    _setQuery(controller, 'old');
    final first = controller.refreshData();
    site.rooms[0].complete('old-first');
    await first;
    final next = controller.loadData();
    expect(site.rooms[1].page, 2);

    _setQuery(controller, 'new');
    final current = controller.refreshData();
    expect(site.rooms, hasLength(3));
    expect(site.rooms[2].page, 1);
    site.rooms[2].complete('new-first');
    await current;
    site.rooms[1].complete('old-second', hasMore: false);
    await next;

    expect(_roomIds(controller), ['new-first']);
    expect(controller.currentPage, 2);
    expect(controller.canLoadMore.value, isTrue);
  });

  test('切换查询原子重置旧分页、空态和错误状态', () async {
    final (controller, site) = _controller();
    controller
      ..currentPage = 7
      ..canLoadMore.value = true
      ..pageEmpty.value = true
      ..pageError.value = true
      ..errorMsg.value = 'old failure';

    _setQuery(controller, 'new');
    expect(controller.currentPage, 1);
    expect(controller.canLoadMore.value, isFalse);
    expect(controller.pageEmpty.value, isFalse);
    expect(controller.pageError.value, isFalse);
    expect(controller.errorMsg.value, isEmpty);

    final loading = controller.loadData();
    expect(site.rooms.single.page, 1);
    site.rooms.single.complete('new-first');
    await loading;
  });

  test('控制器关闭后不提交迟到结果或错误', () async {
    for (final fail in [false, true]) {
      final (controller, site) = _controller();
      _setQuery(controller, 'closing');
      final loading = controller.refreshData();
      controller.onDelete();

      if (fail) {
        site.rooms.single.completion.completeError(StateError('closed query'));
      } else {
        site.rooms.single.complete('closed-room');
      }
      await loading;

      expect(controller.list, isEmpty);
      expect(controller.currentPage, 1);
      expect(controller.pageError.value, isFalse);
      expect(controller.errorMsg.value, isEmpty);
    }
  });

  testWidgets('房间请求进行中切到主播不会把旧房间结果强转成主播', (tester) async {
    final (controller, site) = _controller();
    Get.put(controller, tag: controller.site.id);
    _setQuery(controller, 'live');
    final oldRequest = controller.refreshData();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(body: SearchListView(controller.site.id)),
      ),
    );

    _setQuery(controller, 'live', mode: 1);
    final newRequest = controller.refreshData();
    site.rooms.single.complete('old-room');
    await oldRequest;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(controller.list, isEmpty);
    expect(site.anchors, hasLength(1));

    site.anchors.single.completion.complete(
      LivePage<LiveAnchorItem>(
        hasMore: false,
        items: [
          LiveAnchorItem(
            roomId: 'anchor-room',
            avatar: '',
            userName: 'current anchor',
            liveStatus: true,
          ),
        ],
      ),
    );
    await newRequest;
    await tester.pump();
    expect(controller.canLoadMore.value, isFalse);
    await controller.loadData();
    expect(site.anchors, hasLength(1));
    expect(find.text('current anchor'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('提交查询使所有站点的旧请求失效，仍只主动请求当前站点', (tester) async {
    final firstSite = _registerSite('search-first');
    final secondSite = _registerSite('search-second');
    Get.put<AppSettingsController>(
      _SearchSettings()..siteSort.assignAll(['search-first', 'search-second']),
    );
    final search = Get.put(AppSearchController());
    search.searchController.text = 'old';
    search.doSearch();
    expect(firstSite.rooms, hasLength(1));
    expect(secondSite.rooms, isEmpty);

    search.tabController.index = 1;
    expect(secondSite.rooms, hasLength(1));
    search.searchController.text = 'new';
    search.doSearch();
    expect(firstSite.rooms, hasLength(1));
    expect(secondSite.rooms.map((request) => request.keyword), ['old', 'new']);

    firstSite.rooms.single.complete('old-first');
    secondSite.rooms[0].complete('old-second');
    secondSite.rooms[1].complete('new-second');
    await tester.pump();
    search.tabController.index = 0;
    expect(firstSite.rooms.map((request) => request.keyword), ['old', 'new']);
    firstSite.rooms[1].complete('new-first');
    await tester.pump();

    expect(
      _roomIds(Get.find<SearchListController>(tag: 'search-first')),
      ['new-first'],
    );
    expect(
      _roomIds(Get.find<SearchListController>(tag: 'search-second')),
      ['new-second'],
    );
    search.searchController.clear();
    search.doSearch();
    expect(firstSite.rooms, hasLength(2));
    expect(secondSite.rooms, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  for (final nextKeyword in ['new', 'old']) {
    testWidgets('原生搜索分页等待不能阻挡新提交查询（$nextKeyword）', (tester) async {
      final (controller, site) = _controller();
      Get.put(controller, tag: controller.site.id);
      _setQuery(controller, 'old');
      final first = controller.refreshData();
      site.rooms.single.complete('old-first', count: 48);
      await first;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(body: SearchListView(controller.site.id)),
        ),
      );
      expect(find.byType(SliveNativeRefreshView), findsOneWidget);

      controller.scrollController.jumpTo(
        controller.scrollController.position.maxScrollExtent,
      );
      await tester.pump();
      expect(site.rooms.map((request) => request.page), [1, 2]);

      // 真实原生刷新还在等待旧分页；更换查询也必须解除这条 UI 等待链。
      controller.scrollController.jumpTo(0);
      await tester.pump();
      controller.scrollToTopOrRefresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(site.rooms, hasLength(2));

      _setQuery(controller, nextKeyword);
      final next = controller.refreshData();
      expect(site.rooms[2].keyword, nextKeyword);
      expect(site.rooms[2].page, 1);
      site.rooms[2].complete('new-first', count: 48);
      await next;
      await tester.pump();

      controller.scrollController.jumpTo(
        controller.scrollController.position.maxScrollExtent,
      );
      await tester.pump();
      expect(site.rooms, hasLength(4));
      expect(site.rooms[3].keyword, nextKeyword);
      expect(site.rooms[3].page, 2);

      final firstPageIds = List.generate(48, (index) => 'new-first-$index');
      expect(_roomIds(controller), firstPageIds);
      expect(controller.loadding, isTrue);
      site.rooms[3].complete('new-second');
      await tester.pump();
      expect(_roomIds(controller), [...firstPageIds, 'new-second']);

      // 旧分页晚到也不能触发先前排队的刷新，或覆盖当前查询的数据。
      site.rooms[1].complete('old-second');
      await tester.pumpAndSettle();
      expect(_roomIds(controller), [...firstPageIds, 'new-second']);
      expect(controller.currentPage, 3);
      expect(site.rooms, hasLength(4));
      expect(tester.takeException(), isNull);
    });
  }
}

void _setQuery(
  SearchListController controller,
  String keyword, {
  int mode = 0,
}) {
  controller.setQuery(keyword, mode: mode);
}

(SearchListController, _SearchSite) _controller() {
  final site = _SearchSite();
  final controller = SearchListController(_site('search-test', site));
  addTearDown(controller.onDelete.call);
  return (controller, site);
}

_SearchSite _registerSite(String id) {
  final site = _SearchSite();
  Sites.allSites[id] = _site(id, site);
  addTearDown(() async {
    if (Get.isRegistered<AppSearchController>()) {
      await Get.delete<AppSearchController>(force: true);
    }
    Sites.allSites.remove(id);
  });
  return site;
}

Site _site(String id, _SearchSite liveSite) => Site(
  id: id,
  liveSite: liveSite,
  logo: '',
  name: id,
  iconData: Icons.live_tv,
);

Iterable<String> _roomIds(SearchListController controller) =>
    controller.list.cast<LiveRoomItem>().map((item) => item.roomId);

class _RoomRequest {
  _RoomRequest(this.keyword, this.page);

  final String keyword;
  final int page;
  final completion = Completer<LivePage<LiveRoomItem>>();

  void complete(String id, {int count = 1, bool hasMore = true}) {
    completion.complete(
      LivePage<LiveRoomItem>(
        hasMore: hasMore,
        items: List.generate(
          count,
          (index) => LiveRoomItem(
            roomId: count == 1 ? id : '$id-$index',
            title: id,
            cover: '',
            userName: id,
          ),
        ),
      ),
    );
  }
}

class _SearchSite extends LiveSite {
  final rooms = <_RoomRequest>[];
  final anchors =
      <
        ({
          String keyword,
          int page,
          Completer<LivePage<LiveAnchorItem>> completion,
        })
      >[];

  @override
  Future<LivePage<LiveRoomItem>> searchRooms(String keyword, {int page = 1}) {
    final request = _RoomRequest(keyword, page);
    rooms.add(request);
    return request.completion.future;
  }

  @override
  Future<LivePage<LiveAnchorItem>> searchAnchors(
    String keyword, {
    int page = 1,
  }) {
    final completion = Completer<LivePage<LiveAnchorItem>>();
    anchors.add((keyword: keyword, page: page, completion: completion));
    return completion.future;
  }
}

class _SearchSettings extends AppSettingsController {
  // 只读取测试站点顺序，不启动持久化或平台设置。
  @override
  // ignore: must_call_super
  void onInit() {}
}
