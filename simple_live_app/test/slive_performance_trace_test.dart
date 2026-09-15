import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/app/performance/slive_performance_trace.dart';

import 'support/performance_trace_test_sink.dart';

void main() {
  test('非 profile 构建默认关闭观测', () {
    expect(appPerformanceTrace.enabled, isFalse);
  });

  test('关闭时同步操作仅执行一次且不调用时间线后端', () {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: false, sink: sink);
    var calls = 0;
    final result = Object();
    expect(
        trace.sync('sync', () {
          calls++;
          return result;
        }),
        same(result));
    trace.instant('marker');
    expect(calls, 1);
    expect(sink.events, isEmpty);
  });

  test('关闭时原样返回异步 Future，不多加一层等待', () async {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: false, sink: sink);
    final pending = Completer<int>();
    expect(trace.async('async', () => pending.future), same(pending.future));
    pending.complete(42);
    expect(await pending.future, 42);
    expect(sink.events, isEmpty);
  });

  test('关闭时保留动作同步抛错语义', () {
    final trace =
        SlivePerformanceTrace(enabled: false, sink: RecordingPerformanceSink());
    final error = StateError('expected');
    expect(() => trace.sync<void>('sync', () => throw error),
        throwsA(same(error)));
    expect(() => trace.async<void>('async', () => throw error),
        throwsA(same(error)));
  });

  test('同步阶段成对关闭，嵌套阶段保持栈顺序', () {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: true, sink: sink);
    expect(trace.sync('outer', () => trace.sync('inner', () => 7)), 7);
    expect(sink.events.map((e) => '${e['event']}:${e['name']}'), [
      'sync_start:outer',
      'sync_start:inner',
      'sync_end:inner',
      'sync_end:outer',
    ]);
  });

  test('同步阶段失败仍结束记录且原异常不被吞掉', () {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: true, sink: sink);
    final error = StateError('expected');
    expect(() => trace.sync<void>('sync', () => throw error),
        throwsA(same(error)));
    expect(sink.events.map((e) => e['event']), ['sync_start', 'sync_end']);
  });

  test('异步阶段覆盖整个等待且返回原值', () async {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: true, sink: sink);
    final pending = Completer<Object>();
    final result = Object();
    final operation = trace.async('async', () => pending.future);
    expect(sink.events.map((e) => e['event']), ['async_start']);
    pending.complete(result);
    expect(await operation, same(result));
    expect(sink.events.map((e) => e['event']), ['async_start', 'async_end']);
  });

  test('并行阶段可乱序结束，不被计时包装串行化', () async {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: true, sink: sink);
    final rust = Completer<void>();
    final database = Completer<void>();
    final first = trace.async('rust', () => rust.future);
    final second = trace.async('database', () => database.future);
    expect(sink.events.map((e) => e['name']), ['rust', 'database']);
    database.complete();
    await second;
    expect(
        sink.events.last, {'event': 'async_end', 'name': 'database', 'id': 1});
    rust.complete();
    await first;
    expect(sink.events.last, {'event': 'async_end', 'name': 'rust', 'id': 0});
  });

  for (final synchronous in [true, false]) {
    test('异步阶段${synchronous ? '同步抛出' : 'Future 失败'}仍关闭并透传异常', () async {
      final sink = RecordingPerformanceSink();
      final trace = SlivePerformanceTrace(enabled: true, sink: sink);
      final error = StateError('expected');
      final operation = trace.async<void>('async', () {
        if (synchronous) throw error;
        return Future<void>.error(error);
      });
      await expectLater(operation, throwsA(same(error)));
      expect(sink.events.map((e) => e['event']), ['async_start', 'async_end']);
    });
  }

  test('标记只转发调用者显式提供的技术参数', () {
    final sink = RecordingPerformanceSink();
    final trace = SlivePerformanceTrace(enabled: true, sink: sink);
    const arguments = {'page_id': 3, 'first_visit': true};
    trace.instant('navigation', arguments: arguments);
    expect(sink.events.single,
        {'event': 'instant', 'name': 'navigation', 'arguments': arguments});
  });

  test('真实 Dart Timeline 后端支持同步、并行异步与即时标记', () async {
    const trace = SlivePerformanceTrace(enabled: true);
    expect(trace.sync('Slive.test.sync', () => 3), 3);
    expect(await trace.async('Slive.test.async', () async => 4), 4);
    trace.instant('Slive.test.marker');
  });
}
