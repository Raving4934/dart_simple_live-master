import 'package:simple_live_app/app/performance/slive_performance_trace.dart';

class RecordingPerformanceSink implements PerformanceTraceSink {
  final events = <Map<String, Object?>>[];
  final _syncNames = <String>[];
  int _nextAsyncId = 0;

  @override
  void startSync(String name, Map<String, Object?>? arguments) {
    _syncNames.add(name);
    events.add({'event': 'sync_start', 'name': name, 'arguments': arguments});
  }

  @override
  void finishSync() {
    events.add({'event': 'sync_end', 'name': _syncNames.removeLast()});
  }

  @override
  void Function() startAsync(String name, Map<String, Object?>? arguments) {
    final id = _nextAsyncId++;
    events.add({
      'event': 'async_start',
      'name': name,
      'id': id,
      'arguments': arguments
    });
    return () => events.add({'event': 'async_end', 'name': name, 'id': id});
  }

  @override
  void instant(String name, Map<String, Object?>? arguments) {
    events.add({'event': 'instant', 'name': name, 'arguments': arguments});
  }
}
