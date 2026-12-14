import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';

import 'support/smart_dialog_host.dart';

void main() {
  test('刷新期间保留旧列表，成功后原位替换', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses.add(
      Future.value(LivePage(items: [1, 2], hasMore: true)),
    );
    await controller.loadData();
    expect(controller.list, [1, 2]);

    final refreshResult = Completer<LivePage<int>>();
    controller.responses.add(refreshResult.future);
    final refreshing = controller.refreshData();
    await Future<void>.delayed(Duration.zero);

    expect(controller.list, [1, 2]);
    expect(controller.pageLoadding.value, isFalse);

    refreshResult.complete(LivePage(items: [3, 4], hasMore: true));
    await refreshing;
    expect(controller.list, [3, 4]);
  });

  test('加载更多追加数据并保持正确页码', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses
      ..add(Future.value(LivePage(items: [1, 2], hasMore: true)))
      ..add(Future.value(LivePage(items: [3], hasMore: true)));
    await controller.loadData();
    await controller.loadData();
    expect(controller.list, [1, 2, 3]);
    expect(controller.currentPage, 3);
  });

  test('非空最后一页停止继续请求，刷新可重新开启分页', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses
      ..add(Future.value(const LivePage(items: [1], hasMore: true)))
      ..add(Future.value(const LivePage(items: [2], hasMore: false)))
      ..add(Future.value(const LivePage(items: [3], hasMore: true)));

    await controller.loadData();
    await controller.loadData();
    await controller.loadData();
    expect(controller.requests, [1, 2]);
    expect(controller.list, [1, 2]);
    expect(controller.currentPage, 3);
    expect(controller.canLoadMore.value, isFalse);

    await controller.refreshData();
    expect(controller.requests, [1, 2, 1]);
    expect(controller.list, [3]);
    expect(controller.currentPage, 2);
    expect(controller.canLoadMore.value, isTrue);
  });

  test('空的后续页即使声称有更多也停止，保留已有列表及页码', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses
      ..add(Future.value(const LivePage(items: [1], hasMore: true)))
      ..add(Future.value(const LivePage<int>(items: [], hasMore: true)));

    await controller.loadData();
    await controller.loadData();
    await controller.loadData();
    expect(controller.requests, [1, 2]);
    expect(controller.list, [1]);
    expect(controller.currentPage, 2);
    expect(controller.pageEmpty.value, isFalse);
    expect(controller.canLoadMore.value, isFalse);
  });

  testWidgets('刷新失败保留旧列表和原 next 页码', (tester) async {
    await pumpSmartDialogHost(tester);
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses.add(
      Future.value(LivePage(items: [1, 2], hasMore: true)),
    );
    await controller.loadData();
    final originalNextPage = controller.currentPage;

    controller.responses.add(
      Future<LivePage<int>>.error(StateError('refresh failed')),
    );
    await controller.refreshData();

    expect(controller.list, [1, 2]);
    expect(controller.currentPage, originalNextPage);
    expect(controller.canLoadMore.value, isTrue);
    await tester.pump();
    expect(find.text('Bad state: refresh failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await dismissSmartDialogToasts(tester);
  });

  test('成功刷新从第一页替换，空结果终止后续分页', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses
      ..add(Future.value(LivePage(items: [1, 2], hasMore: true)))
      ..add(Future.value(LivePage(items: [3], hasMore: true)))
      ..add(Future.value(LivePage(items: [], hasMore: true)));

    await controller.loadData();
    await controller.loadData();
    expect(controller.list, [1, 2, 3]);
    expect(controller.currentPage, 3);

    await controller.refreshData();

    expect(controller.requests, [1, 2, 1]);
    expect(controller.list, isEmpty);
    expect(controller.currentPage, 1);
    expect(controller.canLoadMore.value, isFalse);
    expect(controller.pageEmpty.value, isTrue);
  });

  testWidgets('分页失败保留 next 页并可重试', (tester) async {
    await pumpSmartDialogHost(tester);
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    controller.responses
      ..add(Future.value(LivePage(items: [1], hasMore: true)))
      ..add(Future<LivePage<int>>.error(StateError('page failed')))
      ..add(Future.value(const LivePage(items: [2], hasMore: false)));

    await controller.loadData();
    await controller.loadData();

    expect(controller.list, [1]);
    expect(controller.currentPage, 2);
    expect(controller.canLoadMore.value, isTrue);
    await tester.pump();
    expect(find.text('Bad state: page failed'), findsOneWidget);

    await controller.loadData();

    expect(controller.requests, [1, 2, 2]);
    expect(controller.list, [1, 2]);
    expect(controller.currentPage, 3);
    expect(controller.canLoadMore.value, isFalse);
    expect(tester.takeException(), isNull);
    await dismissSmartDialogToasts(tester);
  });

  test('并发 loadData 不会提前释放 loadding guard', () async {
    final controller = _TestPageController();
    addTearDown(controller.onClose);
    final pending = Completer<LivePage<int>>();
    controller.responses
      ..add(pending.future)
      ..add(Future.value(LivePage(items: [99], hasMore: true)));

    final first = controller.loadData();
    await Future<void>.delayed(Duration.zero);
    expect(controller.loadding, isTrue);

    await controller.loadData();
    expect(controller.loadding, isTrue);

    final third = controller.loadData();
    await Future<void>.delayed(Duration.zero);
    expect(controller.requests, [1]);
    expect(controller.loadding, isTrue);

    pending.complete(LivePage(items: [1], hasMore: true));
    await first;
    await third;
    expect(controller.list, [1]);
    expect(controller.loadding, isFalse);
  });
}

class _TestPageController extends BasePageController<int> {
  final List<Future<LivePage<int>>> responses = [];
  final List<int> requests = [];

  @override
  Future<LivePage<int>> getData(int page) {
    requests.add(page);
    return responses.removeAt(0);
  }
}
