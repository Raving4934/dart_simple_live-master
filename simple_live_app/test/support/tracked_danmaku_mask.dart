import 'dart:typed_data';

import 'package:simple_live_app/src/rust/api/danmaku_mask.dart';

/// Records bridge inputs and releases while executing the real native filter.
class TrackedDanmakuMask implements DanmakuMask {
  TrackedDanmakuMask(this.native);

  final DanmakuMask native;
  final List<List<String>> batches = [];
  BigInt? clockMs;
  int disposeCalls = 0;

  @override
  Uint8List allowListBatch({
    required List<String> texts,
    required BigInt nowMs,
  }) {
    batches.add(List.of(texts));
    return native.allowListBatch(texts: texts, nowMs: clockMs ?? nowMs);
  }

  @override
  void dispose() {
    disposeCalls++;
    native.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected opaque operation: ${invocation.memberName}');
}
