import 'dart:async';

import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:flutter_easyrefresh/easy_refresh.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  testWidgets('原生 PageGridView 顶部重复点击只复用一个刷新任务', (tester) async {
    final controller = _RefreshProbeController()
      ..list.addAll(List.generate(4, (index) => index));
    addTearDown(controller.onClose);

    await tester.pumpWidget(_pageGridApp(controller));
    await tester.pump();

    controller.scrollToTopOrRefresh();
    controller.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(controller.refreshCalls, 1);

    controller.refreshCompletion.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('原生 PageGridView 非顶部点击只滚动到顶，不额外刷新', (tester) async {
    final controller = _RefreshProbeController()
      ..list.addAll(List.generate(40, (index) => index));
    addTearDown(controller.onClose);

    await tester.pumpWidget(_pageGridApp(controller));
    await tester.pump();
    controller.scrollController.jumpTo(500);
    await tester.pump();

    controller.scrollToTopOrRefresh();
    await tester.pumpAndSettle();

    expect(controller.scrollController.offset, 0);
    expect(controller.refreshCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原生 PageGridView 分页进行中刷新会排队，卸载后不再回调', (tester) async {
    final controller = _PendingPageController()
      ..list.addAll(List.generate(30, (index) => index))
      ..currentPage = 2
      ..canLoadMore.value = true;
    addTearDown(controller.onClose);

    await tester.pumpWidget(_pageGridApp(controller));
    await tester.pump();
    controller.scrollController
        .jumpTo(controller.scrollController.position.maxScrollExtent);
    await tester.pump();
    expect(controller.requests, [2]);

    controller.scrollController.jumpTo(0);
    await tester.pump();
    controller.scrollToTopOrRefresh();
    controller.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    await tester.pump();
    expect(controller.requests, [2]);

    await tester.pumpWidget(const SizedBox());
    controller.nextPage.complete(LivePage(items: [30], hasMore: true));
    await tester.pumpAndSettle();

    expect(controller.requests, [2]);
    expect(controller.list.first, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原生 PageGridView 分页完成后刷新从第一页替换旧列表', (tester) async {
    final controller = _PendingPageController()
      ..list.addAll(List.generate(30, (index) => index))
      ..currentPage = 2
      ..canLoadMore.value = true;
    addTearDown(controller.onClose);

    await tester.pumpWidget(_pageGridApp(controller));
    await tester.pump();
    controller.scrollController
        .jumpTo(controller.scrollController.position.maxScrollExtent);
    await tester.pump();

    controller.scrollController.jumpTo(0);
    await tester.pump();
    controller.scrollToTopOrRefresh();
    controller.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    controller.nextPage.complete(LivePage(items: [30], hasMore: true));
    await tester.pump();
    expect(controller.requests, [2, 1]);

    controller.firstPage.complete(LivePage(items: [1000, 1001], hasMore: true));
    await tester.pumpAndSettle();

    expect(controller.list, [1000, 1001]);
    expect(controller.currentPage, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('legacy EasyRefresh 页面仍由 scrollToTopOrRefresh 触发刷新',
      (tester) async {
    final controller = _RefreshProbeController()
      ..list.addAll(List.generate(4, (index) => index));
    addTearDown(controller.onClose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageGridView(
            pageController: controller,
            crossAxisCount: 1,
            mainAxisExtent: 100,
            useNativeScrollPhysics: false,
            itemBuilder: (_, index) => Text('${controller.list[index]}'),
          ),
        ),
      ),
    );
    await tester.pump();

    controller.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(find.byType(EasyRefresh), findsOneWidget);
    expect(controller.refreshCalls, 1);
    controller.refreshCompletion.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    controller.scrollToTopOrRefresh();
    await tester.pump();
    expect(controller.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CategoryListView 原生绑定支持重复点击，卸载后旧绑定不再触发', (tester) async {
    const tag = 'category-refresh-binding-test';
    final site = Site(
      id: tag,
      name: '测试平台',
      logo: '',
      iconData: Icons.live_tv_rounded,
      liveSite: LiveSite(),
    );
    final controller = _RefreshProbeCategoryController(site)
      ..list.addAll(
        List.generate(
          5,
          (index) => AppLiveCategory(
            id: 'category-$index',
            name: '分类 $index',
            children: List.generate(
              18,
              (childIndex) => LiveSubCategory(
                id: '$index-$childIndex',
                name: '子分类 $childIndex',
                parentId: 'category-$index',
              ),
              growable: false,
            ),
          ),
        ),
      );
    Get.put<CategoryListController>(controller, tag: tag);
    addTearDown(() async {
      await Get.delete<CategoryListController>(tag: tag, force: true);
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CategoryListView(tag)),
      ),
    );
    await tester.pump();

    controller.scrollToTopOrRefresh();
    controller.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.refreshCalls, 1);

    controller.refreshCompletion.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    controller.scrollToTopOrRefresh();
    await tester.pump();
    expect(controller.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶部刷新指示器展开期间不允许插入分页', (tester) async {
    final controller = BasePageController<int>();
    addTearDown(controller.onClose);
    final pending = Completer<void>();
    var loads = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SliveNativeRefreshView(
          refreshController: controller,
          onRefresh: () => pending.future,
          onLoad: () async {
            loads++;
          },
          child: ListView.builder(
            controller: controller.scrollController,
            itemCount: 30,
            itemExtent: 100,
            itemBuilder: (_, i) => Text('room $i'),
          ),
        ),
      ),
    ));
    controller.scrollToTopOrRefresh();
    // show() 尚在展开动画中，还没调用业务 onRefresh，也必须阻止新分页。
    controller.scrollController
        .jumpTo(controller.scrollController.position.maxScrollExtent);
    await tester.pump();
    expect(loads, 0);
    await tester.pump(const Duration(milliseconds: 300));
    pending.complete();
    await tester.pumpAndSettle();
    controller.scrollController
        .jumpTo(controller.scrollController.position.maxScrollExtent - 20);
    await tester.pump();
    expect(loads, 1);
  });

  testWidgets('原生容器替换控制器后只保留新控制器入口', (tester) async {
    final oldController = _RefreshProbeController()..list.add(1);
    final newController = _RefreshProbeController()..list.add(2);
    addTearDown(oldController.onClose);
    addTearDown(newController.onClose);
    await tester.pumpWidget(_pageGridApp(oldController));
    await tester.pumpWidget(_pageGridApp(newController));
    oldController.scrollToTopOrRefresh();
    newController.scrollToTopOrRefresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(oldController.refreshCalls, 0);
    expect(newController.refreshCalls, 1);
    newController.refreshCompletion.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('旧绑定解绑不能抹掉新绑定', () async {
    final controller = BasePageController<int>();
    addTearDown(controller.onClose);
    var firstCalls = 0;
    var secondCalls = 0;

    final firstToken = controller.bindRefreshEntrypoint(() async {
      firstCalls++;
    });
    final secondToken = controller.bindRefreshEntrypoint(() async {
      secondCalls++;
    });

    controller.unbindRefreshEntrypoint(firstToken);
    controller.scrollToTopOrRefresh();
    await Future<void>.delayed(Duration.zero);

    expect(firstCalls, 0);
    expect(secondCalls, 1);

    controller.unbindRefreshEntrypoint(secondToken);
  });
}

Widget _pageGridApp(BasePageController<int> controller) {
  return MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android),
    home: Scaffold(
      body: PageGridView(
        pageController: controller,
        crossAxisCount: 1,
        mainAxisExtent: 100,
        useNativeScrollPhysics: true,
        itemBuilder: (_, index) => Text('${controller.list[index]}'),
      ),
    ),
  );
}

class _RefreshProbeController extends BasePageController<int> {
  int refreshCalls = 0;
  final refreshCompletion = Completer<void>();

  @override
  Future<void> refreshData() async {
    refreshCalls++;
    await refreshCompletion.future;
  }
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

class _RefreshProbeCategoryController extends CategoryListController {
  _RefreshProbeCategoryController(super.site);

  int refreshCalls = 0;
  final refreshCompletion = Completer<void>();

  @override
  Future<void> refreshData() async {
    refreshCalls++;
    await refreshCompletion.future;
  }
}
