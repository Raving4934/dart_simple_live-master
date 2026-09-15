import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/performance/slive_performance_trace.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';

import 'support/performance_trace_test_sink.dart';

void main() {
  test('关闭测量不改变首次挂载、保活及越界处理', () {
    final sink = RecordingPerformanceSink();
    final controller = IndexedController(
      performanceTrace: SlivePerformanceTrace(enabled: false, sink: sink),
    )..items.add(Constant.allHomePages['user']!);
    addTearDown(controller.onClose);
    controller.setIndex(0);
    expect(controller.pages[0], isA<MinePage>());
    final firstPage = controller.pages[0];
    controller.setIndex(0);
    controller.setIndex(-1);
    controller.setIndex(10);
    expect(controller.pages[0], same(firstPage));
    expect(controller.index.value, 0);
    expect(sink.events, isEmpty);
  });

  test('首次选择与重复点击分别标记，挂载耗时只记录一次', () {
    final sink = RecordingPerformanceSink();
    final controller = IndexedController(
      performanceTrace: SlivePerformanceTrace(enabled: true, sink: sink),
    )..items.add(Constant.allHomePages['user']!);
    addTearDown(controller.onClose);
    controller.setIndex(0);
    controller.setIndex(0);
    final selects = sink.events
        .where((e) =>
            e['event'] == 'sync_start' &&
            e['name'] == 'Slive.navigation.select')
        .toList();
    expect(selects[0]['arguments'], {
      'page_id': 3,
      'first_visit': true,
      'mounted_before_select': false,
      'reselect': false,
    });
    expect(selects[1]['arguments'], {
      'page_id': 3,
      'first_visit': false,
      'mounted_before_select': true,
      'reselect': true,
    });
    expect(
        sink.events.where((e) =>
            e['name'] == 'Slive.navigation.mount' &&
            e['event'] == 'sync_start'),
        hasLength(1));
  });

  test('已预热页面仍标记首次访问，不谎报为首次挂载', () {
    final sink = RecordingPerformanceSink();
    final controller = IndexedController(
      performanceTrace: SlivePerformanceTrace(enabled: true, sink: sink),
    )..items.add(Constant.allHomePages['user']!);
    addTearDown(controller.onClose);
    controller.pages[0] = const MinePage();
    controller.setIndex(0);
    expect(sink.events.first['arguments'], {
      'page_id': 3,
      'first_visit': true,
      'mounted_before_select': true,
      'reselect': true,
    });
    expect(sink.events.where((e) => e['name'] == 'Slive.navigation.mount'),
        isEmpty);
  });

  test('记录稳定业务页 ID，不依赖用户导航排序', () {
    final sink = RecordingPerformanceSink();
    final controller = IndexedController(
      performanceTrace: SlivePerformanceTrace(enabled: true, sink: sink),
    )..items.addAll(
        [Constant.allHomePages['user']!, Constant.allHomePages['recommend']!]);
    addTearDown(controller.onClose);
    controller.pages[0] = const MinePage();
    controller.pages[1] = const Text('already mounted home');
    controller.setIndex(0);
    controller.setIndex(1);
    controller.setIndex(0);
    final selects = sink.events.where((e) => e['event'] == 'sync_start');
    expect(selects.map((e) => (e['arguments'] as Map)['page_id']), [3, 0, 3]);
    expect(selects.map((e) => (e['arguments'] as Map)['first_visit']),
        [true, true, false]);
  });
}
