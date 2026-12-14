import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/slive_scroll_behavior.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

void main() {
  testWidgets('Android 分页网格统一原生刷新与 Clamping 物理', (tester) async {
    final controller = BasePageController<String>()..list.add('room');
    addTearDown(controller.onClose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 1,
            mainAxisExtent: 100,
            itemBuilder: (_, index) => Text(controller.list[index]),
          ),
        ),
      ),
    );
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(
      tester.widget<GridView>(find.byType(GridView)).physics,
      isA<ClampingScrollPhysics>(),
    );
  });

  testWidgets('嵌套纵向列表结束滚动不能触发外层加载更多', (tester) async {
    final inner = ScrollController();
    addTearDown(inner.dispose);
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            onRefresh: () async {},
            onLoad: () async {
              loads++;
            },
            child: ListView(
              children: [
                SizedBox(
                  height: 200,
                  child: ListView.builder(
                    controller: inner,
                    itemExtent: 50,
                    itemCount: 10,
                    itemBuilder: (_, i) => Text('inner $i'),
                  ),
                ),
                const SizedBox(height: 1000),
              ],
            ),
          ),
        ),
      ),
    );
    inner.jumpTo(inner.position.maxScrollExtent);
    await tester.pump();
    expect(loads, 0);
  });

  testWidgets('加载未完成时连续滚动结束只发起一次请求', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final pending = Completer<void>();
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            onRefresh: () async {},
            onLoad: () {
              loads++;
              return pending.future;
            },
            child: ListView.builder(
              controller: scroll,
              itemExtent: 100,
              itemCount: 30,
              itemBuilder: (_, i) => Text('item $i'),
            ),
          ),
        ),
      ),
    );
    final end = scroll.position.maxScrollExtent;
    scroll.jumpTo(end - 100);
    await tester.pump();
    expect(loads, 1);
    scroll.jumpTo(end);
    await tester.pump();
    expect(loads, 1);
    pending.complete();
    await tester.pump();
    scroll.jumpTo(end - 50);
    await tester.pump();
    expect(loads, 2);
  });

  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
  ]) {
    testWidgets('$platform 分页网格统一刷新并使用平台滚动物理', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = BasePageController<String>()..list.add('room');
      addTearDown(controller.onClose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: PageGridView(
              pageController: controller,
              crossAxisCount: 1,
              mainAxisExtent: 100,
              itemBuilder: (_, index) => Text(controller.list[index]),
            ),
          ),
        ),
      );
      expect(find.byType(SliveNativeRefreshView), findsOneWidget);
      final physics = tester.widget<GridView>(find.byType(GridView)).physics;
      expect(
        physics,
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
            ? isA<BouncingScrollPhysics>()
            : isA<ClampingScrollPhysics>(),
      );
      expect(physics!.parent, isA<AlwaysScrollableScrollPhysics>());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Android 瀑布流分支也默认原生刷新', (tester) async {
    final controller = BasePageController<String>()..list.add('masonry room');
    addTearDown(controller.onClose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 2,
            itemBuilder: (_, index) =>
                SizedBox(height: 80, child: Text(controller.list[index])),
          ),
        ),
      ),
    );
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.text('masonry room'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fling 过程中不分页，停止后接近底部才加载', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            onRefresh: () async {},
            onLoad: () async {
              loads++;
            },
            child: ListView.builder(
              controller: scroll,
              physics: slivePlatformScrollPhysics,
              itemExtent: 100,
              itemCount: 50,
              itemBuilder: (_, i) => Text('item $i'),
            ),
          ),
        ),
      ),
    );
    scroll.jumpTo(scroll.position.maxScrollExtent - 800);
    await tester.pump();
    expect(loads, 0);
    await tester.fling(find.byType(ListView), const Offset(0, -300), 1800);
    await tester.pump(const Duration(milliseconds: 16));
    expect(scroll.position.isScrollingNotifier.value, isTrue);
    expect(loads, 0);
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(tester.takeException(), isNull);
  });

  for (final guard in ['no-more', 'loading']) {
    testWidgets('$guard 阻止滚动结束触发分页', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SliveNativeRefreshView(
              onRefresh: () async {},
              onLoad: () async {
                loads++;
              },
              canLoadMore: () => guard != 'no-more',
              isLoading: () => guard == 'loading',
              child: ListView.builder(
                controller: scroll,
                itemExtent: 100,
                itemCount: 30,
                itemBuilder: (_, i) => Text('item $i'),
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(loads, 0);
    });
  }

  testWidgets('已有网格刷新状态变化不重建卡片或丢失滚动位置', (tester) async {
    final controller = BasePageController<int>()
      ..list.addAll(List.generate(60, (i) => i));
    addTearDown(controller.onClose);
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 1,
            mainAxisExtent: 100,
            itemBuilder: (_, index) {
              builds++;
              return Text('room ${controller.list[index]}');
            },
          ),
        ),
      ),
    );
    controller.scrollController.jumpTo(500);
    await tester.pumpAndSettle();
    final beforeBuilds = builds;
    final beforeGrid = tester.element(find.byType(GridView));
    controller.pageLoadding.value = true;
    await tester.pump();
    controller.pageLoadding.value = false;
    await tester.pump();
    expect(builds, beforeBuilds);
    expect(tester.element(find.byType(GridView)), same(beforeGrid));
    expect(controller.scrollController.offset, 500);
    expect(tester.takeException(), isNull);
  });

  testWidgets('分页未完成时真实下拉刷新必须排队而不是被控制器忽略', (tester) async {
    final controller = _PendingPageController()
      ..list.addAll(List.generate(30, (i) => i))
      ..currentPage = 2
      ..canLoadMore.value = true;
    addTearDown(controller.onClose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        scrollBehavior: const SliveScrollBehavior(),
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 1,
            mainAxisExtent: 100,
            itemBuilder: (_, i) => Text('room ${controller.list[i]}'),
          ),
        ),
      ),
    );
    controller.scrollController.jumpTo(
      controller.scrollController.position.maxScrollExtent,
    );
    await tester.pump();
    expect(controller.requests, [2]);
    expect(controller.loadding, isTrue);

    controller.scrollController.jumpTo(0);
    await tester.pump();
    await tester.drag(find.byType(GridView), const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.requests, [2]);
    expect(controller.list.first, 0);

    controller.nextPage.complete(LivePage(items: [30], hasMore: true));
    await tester.pump();
    expect(controller.requests, [2, 1]);
    expect(controller.loadding, isTrue);
    expect(controller.pageLoadding.value, isFalse);
    expect(controller.list.first, 0); // 新的第一页未到达前保留旧数据。

    controller.firstPage.complete(LivePage(items: [1000, 1001], hasMore: true));
    await tester.pumpAndSettle();
    expect(controller.list, [1000, 1001]);
    expect(controller.currentPage, 2);
    expect(controller.requests, [2, 1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首次刷新与交互刷新共享同一个进行中的任务', (tester) async {
    final pending = Completer<void>();
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            firstRefresh: true,
            onRefresh: () {
              refreshes++;
              return pending.future;
            },
            child: ListView(children: const [Text('room')]),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(refreshes, 1);
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh;
    final first = refresh();
    final second = refresh();
    await tester.pump();
    expect(refreshes, 1);
    expect(first, same(second));
    pending.complete();
    await tester.pump();
    await Future.wait([first, second]);
  });

  testWidgets('等待分页的刷新在页面卸载后不再启动', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final pendingLoad = Completer<void>();
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            onRefresh: () async {
              refreshes++;
            },
            onLoad: () => pendingLoad.future,
            child: ListView.builder(
              controller: scroll,
              itemExtent: 100,
              itemCount: 30,
              itemBuilder: (_, i) => Text('item $i'),
            ),
          ),
        ),
      ),
    );
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpWidget(const SizedBox());
    pendingLoad.complete();
    await tester.pump();
    await refresh;
    expect(refreshes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('刷新执行中禁止开启分页，刷新结束后可恢复分页', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final pendingRefresh = Completer<void>();
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SliveNativeRefreshView(
            onRefresh: () => pendingRefresh.future,
            onLoad: () async {
              loads++;
            },
            child: ListView.builder(
              controller: scroll,
              itemExtent: 100,
              itemCount: 30,
              itemBuilder: (_, i) => Text('item $i'),
            ),
          ),
        ),
      ),
    );
    final refreshing = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pump();
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(loads, 0);
    pendingRefresh.complete();
    await tester.pump();
    await refreshing;
    scroll.jumpTo(scroll.position.maxScrollExtent - 50);
    await tester.pump();
    expect(loads, 1);
    expect(tester.takeException(), isNull);
  });
}

class _PendingPageController extends BasePageController<int> {
  final requests = <int>[];
  final nextPage = Completer<LivePage<int>>();
  final firstPage = Completer<LivePage<int>>();

  @override
  Future<LivePage<int>> getData(int page) {
    requests.add(page);
    return page == 1 ? firstPage.future : nextPage.future;
  }
}
