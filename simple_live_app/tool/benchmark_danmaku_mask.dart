import 'dart:convert';
import 'dart:io';

import 'package:simple_live_app/src/rust/api/danmaku_mask.dart';
import 'package:simple_live_app/src/rust/frb_generated.dart';

// Build the host library with `cargo build --release --locked` in rust/ first.
// Run from simple_live_app with the Dart executable and existing package config.
Future<void> main() async {
  await RustLib.init();
  try {
    for (final normalize in [false, true]) {
      for (final repeated in [false, true]) {
        final batches = List.generate(
          1000,
          (batch) => List.generate(
            256,
            (index) => repeated ? '同 一 条 弹 幕 ！' : '直播间消息 $batch-$index ！',
          ),
        );
        final warmup = DanmakuMask(
          windowSeconds: 15,
          useNormalization: normalize,
          maxFrequency: 1,
        );
        for (var batch = 0; batch < 100; batch++) {
          warmup.allowListBatch(
            texts: batches[batch],
            nowMs: BigInt.from(batch * 500),
          );
        }
        warmup.dispose();
        final mask = DanmakuMask(
          windowSeconds: 15,
          useNormalization: normalize,
          maxFrequency: 1,
        );
        final samples = <int>[];
        var allowed = 0;
        for (var batch = 0; batch < batches.length; batch++) {
          final watch = Stopwatch()..start();
          final result = mask.allowListBatch(
            texts: batches[batch],
            nowMs: BigInt.from(batch * 500),
          );
          watch.stop();
          samples.add(watch.elapsedMicroseconds);
          allowed += result.where((value) => value == 1).length;
        }
        mask.dispose();
        samples.sort();
        stdout.writeln(
          jsonEncode({
            'os': Platform.operatingSystem,
            'dart': Platform.version.split(' ').first,
            'normalization': normalize,
            'input': repeated ? 'repeated' : 'unique',
            'batches': batches.length,
            'batch_size': 256,
            'allowed': allowed,
            'batch_p50_us': samples[500],
            'batch_p95_us': samples[950],
            'batch_p99_us': samples[990],
            'batch_max_us': samples.last,
            'total_call_us': samples.reduce((sum, value) => sum + value),
          }),
        );
      }
    }
  } finally {
    RustLib.dispose();
  }
}
