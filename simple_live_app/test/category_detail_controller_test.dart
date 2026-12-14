import 'dart:async';

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/slive_theme.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_app/widgets/status/app_error_widget.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/core_error.dart';

void main() {
  late Logger originalLogger;
  late LogFileWriter? originalLogFileWriter;
  late List<DebugLogModel> originalDebugLogs;

  setUp(() {
    // 保留真实错误处理，只隔离日志输出及测试产生的调试记录。
    originalLogger = Log.logger;
    originalLogFileWriter = Log.logFileWriter;
    originalDebugLogs = List<DebugLogModel>.of(Log.debugLogs);
    Log.logger = Logger(level: Level.off);
    Log.logFileWriter = null;
    Log.debugLogs.clear();
  });

  tearDown(() async {
    final testLogger = Log.logger;
    Log.logger = originalLogger;
    Log.logFileWriter = originalLogFileWriter;
    Log.debugLogs.value = originalDebugLogs;
    await testLogger.close();
  });

  test('全部分类对象和指定页码原样传入站点', () async {
    final category = _allGamesCategory();
    final result = _roomsResult('room-1');
    final liveSite = _FakeCategorySite([() => result, () => result]);
    final controller = _createController(liveSite, category: category);
    addTearDown(controller.onClose);

    for (final page in [1, 7]) {
      final pageResult = await controller.getData(page);
      expect(pageResult, same(result));
    }

    expect(liveSite.requests, hasLength(2));
    expect(liveSite.requests.map((request) => request.page), [1, 7]);
    for (final request in liveSite.requests) {
      expect(request.category, same(category));
      expect(request.category.parentId, '2');
      expect(request.category.id, '0');
      expect(request.category.name, '全部网游');
    }
  });

  test('分类房间保留平台最后一页标记，不发出第三页请求', () async {
    final liveSite = _FakeCategorySite([
      () => _roomsResult('first-room', hasMore: true),
      () => _roomsResult('last-room'),
    ]);
    final controller = _createController(liveSite);
    addTearDown(controller.onClose);

    await controller.loadData();
    await controller.loadData();
    await controller.loadData();

    expect(liveSite.requests.map((request) => request.page), [1, 2]);
    expect(controller.list.map((room) => room.roomId), [
      'first-room',
      'last-room',
    ]);
    expect(controller.canLoadMore.value, isFalse);
    expect(controller.currentPage, 3);
  });

  testWidgets('首屏 CoreError 显示可读原因，点击重新加载后刷新成功恢复', (tester) async {
    const message = '哔哩哔哩分类直播暂时不可用，请稍后重试';
    final result = _roomsResult('retry-room');
    final liveSite = _FakeCategorySite([
      () => throw CoreError(message),
      () => result,
    ]);
    final controller = _createController(liveSite);
    addTearDown(controller.onClose);

    await controller.refreshData();

    expect(liveSite.requests, hasLength(1));
    expect(controller.list, isEmpty);
    expect(controller.pageError.value, isTrue);
    expect(controller.errorMsg.value, message);
    expect(controller.pageEmpty.value, isFalse);
    expect(controller.loadding, isFalse);
    expect(controller.pageLoadding.value, isFalse);

    // 首次请求由上方控制器调用触发，避免宿主再自动刷新而跳过错误状态。
    await tester.pumpWidget(
      MaterialApp(
        theme: AppStyle.light(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6F8FD8)),
          glassMode: SliveGlassMode.soft,
        ),
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 1,
            mainAxisExtent: 80,
            showPageLoadding: true,
            itemBuilder: (_, index) => Text(controller.list[index].title),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(AppErrorWidget), findsOneWidget);
    expect(find.text(message), findsOneWidget);
    expect(liveSite.requests, hasLength(1));

    // 使用现有 PageGridView -> AppErrorWidget -> refreshData 的真实连接。
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await tester.pumpAndSettle();

    expect(liveSite.requests.map((request) => request.page), [1, 1]);
    expect(
      liveSite.requests.map((request) => request.category),
      everyElement(same(controller.subCategory)),
    );
    expect(controller.list, orderedEquals(result.items));
    expect(controller.pageError.value, isFalse);
    expect(controller.pageEmpty.value, isFalse);
    expect(controller.loadding, isFalse);
    expect(controller.pageLoadding.value, isFalse);
    expect(find.byType(AppErrorWidget), findsNothing);
    expect(find.text(message), findsNothing);
    expect(find.text(result.items.single.title), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有列表刷新期间及 CoreError 失败后均保留旧数据', (tester) async {
    const message = '分类直播刷新失败，请稍后重试';
    final result = _roomsResult('existing-room');
    final refreshResult = Completer<LivePage<LiveRoomItem>>();
    final liveSite = _FakeCategorySite([
      () => result,
      () => refreshResult.future,
    ]);
    final controller = _createController(liveSite);
    addTearDown(controller.onClose);

    // 已有列表的失败分支会展示 Toast；初始化真实宿主，不覆盖 handleError。
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(
          toastBuilder: (message) => Text(message),
        ),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    await controller.loadData();
    final previousItems = List<LiveRoomItem>.of(controller.list);
    expect(previousItems, orderedEquals(result.items));

    try {
      final refreshing = controller.refreshData();

      expect(controller.loadding, isTrue);
      expect(controller.pageLoadding.value, isFalse);
      expect(controller.canLoadMore.value, isFalse);
      expect(controller.currentPage, 2);
      expect(controller.list, orderedEquals(previousItems));

      refreshResult.completeError(CoreError(message));
      await refreshing;
      await tester.pump();

      expect(liveSite.requests, hasLength(2));
      expect(controller.list, orderedEquals(previousItems));
      expect(controller.pageError.value, isFalse);
      expect(controller.pageEmpty.value, isFalse);
      expect(controller.loadding, isFalse);
      expect(controller.pageLoadding.value, isFalse);
      expect(find.text(message), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      final dismissing = SmartDialog.dismiss<void>(
        status: SmartStatus.allToast,
      );
      await tester.pump(SmartDialog.config.toast.animationTime);
      await tester.pump(const Duration(milliseconds: 50));
      await dismissing;
      await tester.pumpAndSettle();
    }
  });
}

LiveSubCategory _allGamesCategory() {
  // 本地透传测试夹具，不依赖线上分类接口的实时返回。
  return LiveSubCategory(id: '0', parentId: '2', name: '全部网游');
}

LivePage<LiveRoomItem> _roomsResult(String roomId, {bool hasMore = false}) {
  return LivePage<LiveRoomItem>(
    hasMore: hasMore,
    items: [
      LiveRoomItem(
        roomId: roomId,
        title: '直播间 $roomId',
        cover: '',
        userName: 'tester',
      ),
    ],
  );
}

CategoryDetailController _createController(
  _FakeCategorySite liveSite, {
  LiveSubCategory? category,
}) {
  return CategoryDetailController(
    site: Site(
      id: 'category-test',
      name: '哔哩哔哩',
      logo: '',
      iconData: Icons.live_tv,
      liveSite: liveSite,
    ),
    subCategory: category ?? _allGamesCategory(),
  );
}

class _FakeCategorySite extends LiveSite {
  _FakeCategorySite(this.responses);

  final List<FutureOr<LivePage<LiveRoomItem>> Function()> responses;
  final List<({LiveSubCategory category, int page})> requests = [];

  @override
  Future<LivePage<LiveRoomItem>> getCategoryRooms(
    LiveSubCategory category, {
    int page = 1,
  }) async {
    requests.add((category: category, page: page));
    if (responses.isEmpty) {
      throw StateError('发生未预期的额外分类请求');
    }
    return responses.removeAt(0)();
  }
}
