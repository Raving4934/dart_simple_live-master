import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// 只在显式启用的 profile 构建中记录到 Flutter DevTools 的 Dart 时间线。
/// 默认构建不订阅帧回调、不启动计时器，也不写文件或上传数据。
const appPerformanceTrace = SlivePerformanceTrace(
  enabled: kProfileMode &&
      bool.fromEnvironment('SLIVE_PERFORMANCE_TRACE', defaultValue: false),
);

/// 把阶段边界与时间线后端分开，便于在单元测试中验证异常和并行阶段的生命周期。
abstract interface class PerformanceTraceSink {
  void startSync(String name, Map<String, Object?>? arguments);
  void finishSync();
  void Function() startAsync(String name, Map<String, Object?>? arguments);
  void instant(String name, Map<String, Object?>? arguments);
}

class TimelinePerformanceTraceSink implements PerformanceTraceSink {
  const TimelinePerformanceTraceSink();

  @override
  void startSync(String name, Map<String, Object?>? arguments) {
    developer.Timeline.startSync(name, arguments: arguments);
  }

  @override
  void finishSync() => developer.Timeline.finishSync();

  @override
  void Function() startAsync(String name, Map<String, Object?>? arguments) {
    final task = developer.TimelineTask()..start(name, arguments: arguments);
    return task.finish;
  }

  @override
  void instant(String name, Map<String, Object?>? arguments) {
    developer.Timeline.instantSync(name, arguments: arguments);
  }
}

class SlivePerformanceTrace {
  const SlivePerformanceTrace({
    required this.enabled,
    this.sink = const TimelinePerformanceTraceSink(),
  });

  final bool enabled;
  final PerformanceTraceSink sink;

  T sync<T>(String name, T Function() action,
      {Map<String, Object?>? arguments}) {
    if (!enabled) return action();
    sink.startSync(name, arguments);
    try {
      return action();
    } finally {
      sink.finishSync();
    }
  }

  Future<T> async<T>(String name, Future<T> Function() action,
      {Map<String, Object?>? arguments}) {
    // 关闭时直接透传原 Future，不改变等待关系或同步抛错语义。
    if (!enabled) return action();
    return _traceAsync(name, action, arguments);
  }

  Future<T> _traceAsync<T>(String name, Future<T> Function() action,
      Map<String, Object?>? arguments) async {
    // 每次调用有独立 task，允许 Rust、Hive 等阶段重叠且乱序完成。
    final finish = sink.startAsync(name, arguments);
    try {
      return await action();
    } finally {
      finish();
    }
  }

  void instant(String name, {Map<String, Object?>? arguments}) {
    if (enabled) sink.instant(name, arguments);
  }
}
