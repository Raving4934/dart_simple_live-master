import 'dart:async';
import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/src/rust/api/danmaku_mask.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'support/smart_dialog_host.dart';

void main() {
  testWidgets('选线只打开选中 Media，并保留 HTTPS 策略和请求头', (tester) async {
    await _withPlayback(tester, (h) async {
      h.settings.playerForceHttps.value = true;
      h.controller.playUrls.assignAll([
        'http://line-a.invalid/live?redirect=http://origin.invalid/a',
        'http://line-b.invalid/live?token=fixture',
      ]);
      h.controller.playHeaders = {
        'Referer': 'https://room.invalid/',
        'X-Test': '1',
      };

      await h.selectLine(tester, 1);

      final call = h.platform.opens.single;
      expect(call.playable, isA<Media>());
      expect(call.selected.uri, 'https://line-b.invalid/live?token=fixture');
      expect(call.selected.httpHeaders, {
        'Referer': 'https://room.invalid/',
        'X-Test': '1',
      });
      expect(call.play, isTrue);
      expect(h.controller.currentLineIndex, 1);
      expect(h.controller.currentLineInfo.value, '线路2');
      expect(h.controller.playerRuntimeReady.value, isTrue);
      expect(h.platform.volumes, [h.settings.playerVolume.value]);
      expect(h.controller.configurationCalls, 1);
    });
  });

  testWidgets('open 主动发 playing 但无 progress 时，每线仅重试两次再顺序换线', (tester) async {
    await _withPlayback(tester, (h) async {
      await h.selectLine(tester, 0);
      h.platform.emitError('first failure');
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA]);
      expect(h.controller.mediaErrorRetryCount, 1);

      h.platform.emitError('second failure');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 999));
      expect(h.platform.opens, hasLength(2));
      await tester.pump(const Duration(milliseconds: 1));
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineA]);
      expect(h.controller.mediaErrorRetryCount, 2);

      h.platform.emitError('third failure');
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineA, _lineB]);
      expect(h.controller.currentLineIndex, 1);
      expect(h.controller.mediaErrorRetryCount, 0);
    });
  });

  testWidgets('同一失败的 error 和 completed 合并为一次恢复', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      final retryOpen = h.platform.holdNextOpen();

      h.platform.emitError('one failed media');
      h.platform.emitCompleted();
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA]);
      expect(h.controller.mediaErrorRetryCount, 1);

      retryOpen.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(h.platform.opens, hasLength(2));
      expect(h.controller.mediaErrorRetryCount, 1);
    });
  });

  testWidgets('成功进度重置预算，pause/play 的 playing 状态不重置预算', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      final retryOpen = h.platform.holdNextOpen();
      h.platform.emitError('retry once');
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, 1);

      h.platform.emitPlaying(false);
      h.platform.emitPlaying(true);
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, 1);

      h.platform.emitPosition(const Duration(milliseconds: 50));
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, 1);
      retryOpen.complete();
      await tester.pump();
      h.platform.emitPosition(const Duration(milliseconds: 100));
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, 0);

      h.platform.emitError('new failure after genuine progress');
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, 1);
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineA]);
    });
  });

  testWidgets('失败后等待重试时旧媒体的 position 不算新尝试成功', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      h.platform.emitError('retry one');
      await tester.pump();
      h.platform.emitError('retry two waits');
      await tester.pump();
      final countWhileWaiting = h.controller.mediaErrorRetryCount;

      h.platform.emitPosition(const Duration(seconds: 8));
      await tester.pump();
      expect(h.controller.mediaErrorRetryCount, countWhileWaiting);

      await tester.pump(const Duration(seconds: 1));
      expect(h.controller.mediaErrorRetryCount, 2);
      h.platform.emitError('exhausted');
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineA, _lineB]);
    });
  });

  testWidgets('旧 generation 的一秒等待不吞新线路在 open 内发出的错误', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      h.platform.emitError('old retry one');
      await tester.pump();
      h.platform.emitError('old retry two waits');
      await tester.pump();

      final newOpen = h.platform.holdNextOpen();
      final switching = h.controller.changePlayLine(1);
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineB]);
      expect(h.platform.opens.last.finished, isFalse);
      h.platform.emitError('new line failure while open is pending');
      await tester.pump();
      newOpen.complete();
      await tester.pump();
      await switching;

      // Recovery of the new line does not wait for the obsolete 1 second timer.
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineB, _lineB]);
      expect(h.controller.mediaErrorRetryCount, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineB, _lineB]);
      expect(h.controller.currentLineIndex, 1);
      expect(h.controller.mediaErrorRetryCount, 1);
    });
  });

  testWidgets('旧等待结束不能清掉新线路正在等待的第二次恢复', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      h.platform.emitError('old retry one');
      await tester.pump();
      h.platform.emitError('old wait starts at zero');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await h.selectLine(tester, 1);
      h.platform.emitError('new retry one');
      await tester.pump();
      h.platform.emitError('new wait starts at 250ms');
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineB, _lineB]);

      await tester.pump(const Duration(milliseconds: 750));
      expect(h.platform.opens, hasLength(4));
      await tester.pump(const Duration(milliseconds: 250));
      expect(h.platform.selectedUris, [_lineA, _lineA, _lineB, _lineB, _lineB]);
      expect(h.controller.mediaErrorRetryCount, 2);
    });
  });

  testWidgets('旧 open 未结束时连切两线，只让最新 generation 打开媒体', (tester) async {
    await _withPlayback(tester, (h) async {
      final oldOpen = h.platform.holdNextOpen();
      final oldSelection = h.controller.changePlayLine(0);
      await tester.pump();
      expect(h.platform.opens, hasLength(1));
      final intermediate = h.controller.changePlayLine(1);
      final latest = h.controller.changePlayLine(2);
      await tester.pump();
      expect(h.platform.opens, hasLength(1));

      // This is still the old media: the selected new generation has not opened.
      h.platform.emitPosition(const Duration(seconds: 30));
      await tester.pump();
      oldOpen.complete();
      await tester.pump();
      await Future.wait([oldSelection, intermediate, latest]);
      expect(h.platform.selectedUris, [_lineA, _lineC]);
      expect(h.controller.currentLineIndex, 2);
      expect(h.controller.currentLineInfo.value, '线路3');
      expect(h.controller.mediaErrorRetryCount, 0);
      expect(h.platform.state.position, Duration.zero);

      h.platform.emitError('new line has not produced progress');
      await tester.pump();
      expect(h.platform.selectedUris, [_lineA, _lineC, _lineC]);
      expect(h.controller.mediaErrorRetryCount, 1);
    });
  });

  testWidgets('本地清晰度结果晚到不能覆盖较新的 URL 和 headers', (tester) async {
    await _withPlayback(tester, (h) async {
      h.controller.currentQuality = 0;
      final old = h.controller.getPlayUrl();
      h.controller.currentQuality = 1;
      final latest = h.controller.getPlayUrl();
      expect(h.site.pendingUrls, hasLength(2));
      h.site.pendingUrls[1].complete(
        LivePlayUrl(
          urls: [_lineB],
          headers: {'X-Quality': 'new'},
        ),
      );
      await tester.pump();
      await latest;
      h.site.pendingUrls[0].complete(
        LivePlayUrl(
          urls: [_lineA],
          headers: {'X-Quality': 'old'},
        ),
      );
      await tester.pump();
      await old;
      expect(h.platform.selectedUris, [_lineB]);
      expect(h.controller.currentQualityInfo.value, 'high');
      expect(h.controller.playHeaders, {'X-Quality': 'new'});
      expect(h.platform.opens.single.selected.httpHeaders, {
        'X-Quality': 'new',
      });
    });
  });

  testWidgets('真实关闭使等待中的恢复失效并取消播放器事件监听', (tester) async {
    await _withPlayback(tester, (h) async {
      h.platform.emitPlayingOnOpen = false;
      await h.selectLine(tester, 0);
      h.platform.emitError('retry one');
      await tester.pump();
      h.platform.emitError('retry two waits');
      await tester.pump();
      h.controller.onDelete();
      expect(h.controller.isClosed, isTrue);
      h.platform.emitError('late after close');
      await tester.pump(const Duration(seconds: 1));
      await tester.idle();
      expect(h.platform.opens, hasLength(2));
      expect(h.platform.pauseCalls, 1);
      expect(h.platform.disposed, isTrue);
      expect(h.mask.disposeCalls, 1);
    });
  });

  for (final boundary in ['runtime', 'configuration', 'open']) {
    testWidgets('首次清晰度加载的 $boundary 异常保留错误归属和原有提示', (tester) async {
      await pumpSmartDialogHost(tester);
      const connectivity = MethodChannel(
        'dev.fluttercommunity.plus/connectivity',
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        connectivity,
        (_) async => ['wifi'],
      );
      try {
        await _withPlayback(tester, (h) async {
          final failure = StateError('fixture $boundary failed');
          switch (boundary) {
            case 'runtime':
              h.platform.volumeFailure = failure;
            case 'configuration':
              h.controller.configurationFailure = failure;
            case 'open':
              h.platform.openFailure = failure;
          }
          final loading = h.controller.getPlayQualites();
          await tester.pump();
          expect(h.site.pendingUrls, hasLength(1));
          h.site.pendingUrls.single.complete(LivePlayUrl(urls: [_lineA]));
          await tester.pump();
          await loading;
          await tester.pump(const Duration(milliseconds: 200));
          expect(
            Log.debugLogs.any(
              (entry) => entry.content.contains(
                '读取播放清晰度失败: $failure',
              ),
            ),
            isTrue,
          );
          expect(find.text('无法读取播放清晰度'), findsOneWidget);
          await dismissSmartDialogToasts(tester);
        });
      } finally {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          connectivity,
          null,
        );
      }
    });
  }

  testWidgets('历史保存失败仍等待 WebSocket 停止并释放 Rust，保留原错误', (tester) async {
    final failure = StateError('fixture disk full');
    var writes = 0;
    final history = HistoryService(
      historyReader: (_) => null,
      historyWriter: (_) async {
        writes++;
        throw failure;
      },
    );
    await _withPlayback(tester, (h) async {
      final socket = _HoldingDanmaku();
      h.controller.liveDanmaku = socket;
      await history.start(
        History(
          id: 'playback-fixture_room',
          roomId: 'room',
          siteId: 'playback-fixture',
          userName: 'fixture',
          face: '',
          updateTime: DateTime(2026, 12, 14),
        ),
      );
      await tester.pump();
      final cleanupErrors = <Object>[];
      runZonedGuarded(
        h.controller.onDelete.call,
        (error, _) => cleanupErrors.add(error),
      );
      try {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.idle();
        expect(socket.stopCalls, 1);
        expect(h.mask.disposeCalls, 0);
      } finally {
        socket.stopped.complete();
      }
      await tester.pump();
      await tester.idle();
      expect(writes, greaterThanOrEqualTo(2));
      expect(h.mask.disposeCalls, 1);
      expect(cleanupErrors, [same(failure)]);
    }, history: history);
  });

  testWidgets('最后一线自然完成与真实错误保持原有结束状态差别', (tester) async {
    await pumpSmartDialogHost(tester);
    for (final withError in [false, true]) {
      await _withPlayback(tester, (h) async {
        h.platform.emitPlayingOnOpen = false;
        h.controller.playUrls.assignAll([_lineA]);
        await h.selectLine(tester, 0);
        for (var failure = 0; failure < 3; failure++) {
          if (withError) {
            h.platform.emitError('fixture terminal error');
          } else {
            h.platform.emitCompleted();
          }
          await tester.pump();
          if (failure == 1) await tester.pump(const Duration(seconds: 1));
        }
        expect(h.platform.opens, hasLength(3));
        expect(h.controller.liveStatus.value, withError);
        expect(h.controller.errorMsg.value, withError ? '播放失败' : '');
      });
    }
    await dismissSmartDialogToasts(tester);
  });
}

const _lineA = 'https://line-a.invalid/live';
const _lineB = 'https://line-b.invalid/live';
const _lineC = 'https://line-c.invalid/live';

Future<void> _withPlayback(
  WidgetTester tester,
  Future<void> Function(_PlaybackHarness harness) body, {
  HistoryService? history,
}) async {
  Get.testMode = true;
  final settings = _MemorySettings();
  Get.put<AppSettingsController>(settings);
  // No history session is started, so production stop(expectedRoomId) uses no DB.
  Get.put<HistoryService>(history ?? HistoryService());
  final harness = _PlaybackHarness(settings);
  try {
    await body(harness);
  } finally {
    harness.controller.onDelete();
    harness.platform.releaseAllOpens();
    for (final result in harness.site.pendingUrls) {
      if (!result.isCompleted) result.complete(LivePlayUrl(urls: []));
    }
    await tester.pump(const Duration(seconds: 2));
    await tester.idle();
    // Idempotent fallback for the test runner's idle task policy.
    await harness.platform.dispose();
    harness.controller.scrollController.dispose();
    Log.debugLogs.clear();
    Get.reset();
  }
}

class _PlaybackHarness {
  _PlaybackHarness(this.settings) {
    controller =
        _PlaybackRoomController(
            platform,
            Site(
              id: 'playback-fixture',
              name: 'fixture',
              logo: '',
              iconData: Icons.live_tv,
              liveSite: site,
            ),
          )
          ..danmakuController = null
          ..rustDanmakuMask = mask
          ..liveStatus.value = true;
    controller.playUrls.assignAll([_lineA, _lineB, _lineC]);
    controller.qualites.assignAll([
      LivePlayQuality(quality: 'low', data: 0),
      LivePlayQuality(quality: 'high', data: 1),
    ]);
    controller.detail.value = LiveRoomDetail(
      roomId: 'room',
      title: 'fixture',
      cover: '',
      userName: 'fixture',
      userAvatar: '',
      online: 0,
      status: true,
      url: 'https://room.invalid/',
    );
  }

  final _MemorySettings settings;
  final _ControlledSite site = _ControlledSite();
  final _FakePlatformPlayer platform = _FakePlatformPlayer();
  final _UnusedDanmakuMask mask = _UnusedDanmakuMask();
  late final _PlaybackRoomController controller;

  Future<void> selectLine(WidgetTester tester, int index) async {
    final selected = controller.changePlayLine(index);
    await tester.pump();
    await selected;
    await tester.pump();
  }
}

class _MemorySettings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _ControlledSite extends LiveSite {
  final List<Completer<LivePlayUrl>> pendingUrls = [];

  @override
  Future<List<LivePlayQuality>> getPlayQualites({
    required LiveRoomDetail detail,
  }) async => [
    LivePlayQuality(quality: 'low', data: 0),
    LivePlayQuality(quality: 'high', data: 1),
  ];

  @override
  Future<LivePlayUrl> getPlayUrls({
    required LiveRoomDetail detail,
    required LivePlayQuality quality,
  }) {
    final result = Completer<LivePlayUrl>();
    pendingUrls.add(result);
    return result.future;
  }
}

class _HoldingDanmaku extends LiveDanmaku {
  final stopped = Completer<void>();
  int stopCalls = 0;
  @override
  Future<void> stop() {
    stopCalls++;
    return stopped.future;
  }
}

class _PlaybackRoomController extends LiveRoomController {
  _PlaybackRoomController(_FakePlatformPlayer platform, Site site)
    : _player = _PlayerFacade(platform),
      super(pSite: site, pRoomId: 'room');

  final Player _player;
  int configurationCalls = 0;
  Object? configurationFailure;

  // Constructing a real Player would create NativePlayer before replacement.
  // This facade only forwards MediaKit's API and never implements recovery.
  @override
  Player get player => _player;

  // Native property writes and OS restoration are the only controller overrides.
  @override
  Future<void> initializePlayer() async {
    configurationCalls++;
    if (configurationFailure case final failure?) throw failure;
  }

  @override
  Future<void> resetSystem() async {}
}

class _UnusedDanmakuMask implements DanmakuMask {
  int disposeCalls = 0;
  @override
  void dispose() {
    disposeCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Rust call: ${invocation.memberName}');
}

class _PlayerFacade implements Player {
  _PlayerFacade(this.platform);
  @override
  PlatformPlayer? platform;
  @override
  PlayerState get state => platform!.state;
  @override
  PlayerStream get stream => platform!.stream;
  @override
  Future<void> open(Playable playable, {bool play = true}) =>
      platform!.open(playable, play: play);
  @override
  Future<void> setVolume(double volume) => platform!.setVolume(volume);
  @override
  Future<void> pause() => platform!.pause();
  @override
  Future<void> stop() => platform!.stop();
  @override
  Future<void> dispose() => platform!.dispose();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Player call: ${invocation.memberName}');
}

class _OpenCall {
  _OpenCall(this.playable, this.play, this.completion);
  final Playable playable;
  final bool play;
  final Completer<void>? completion;
  bool finished = false;
  Media get selected {
    final value = playable;
    if (value is Media) return value;
    final playlist = value as Playlist;
    return playlist.medias[playlist.index];
  }
}

class _FakePlatformPlayer extends PlatformPlayer {
  _FakePlatformPlayer() : super(configuration: const PlayerConfiguration());

  final List<_OpenCall> opens = [];
  final List<double> volumes = [];
  final Queue<Completer<void>> _heldOpens = Queue();
  bool emitPlayingOnOpen = true;
  int pauseCalls = 0;
  bool disposed = false;
  Object? volumeFailure;
  Object? openFailure;

  List<String> get selectedUris =>
      opens.map((call) => call.selected.uri).toList();

  Completer<void> holdNextOpen() {
    final completion = Completer<void>();
    _heldOpens.add(completion);
    return completion;
  }

  void releaseAllOpens() {
    for (final completion in [
      ..._heldOpens,
      ...opens.map((call) => call.completion).whereType<Completer<void>>(),
    ]) {
      if (!completion.isCompleted) completion.complete();
    }
    _heldOpens.clear();
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    if (openFailure case final failure?) throw failure;
    final call = _OpenCall(
      playable,
      play,
      _heldOpens.isEmpty ? null : _heldOpens.removeFirst(),
    );
    opens.add(call);
    final playlist = playable is Playlist
        ? playable
        : Playlist([playable as Media]);
    state = PlayerState(playlist: playlist, volume: state.volume);
    playlistController.add(playlist);
    // Fixed MediaKit open calls stop(open:true), emitting false/false/zero,
    // then emits playing:true BEFORE its open Future finishes. No decoded frame
    // or positive position is implied by any of these events.
    playingController.add(false);
    completedController.add(false);
    positionController.add(Duration.zero);
    if (play && emitPlayingOnOpen) emitPlaying(true);
    if (call.completion != null) await call.completion!.future;
    call.finished = true;
  }

  void emitError(String message) => errorController.add(message);

  void emitCompleted() {
    state = state.copyWith(completed: true, playing: false);
    playingController.add(false);
    completedController.add(true);
  }

  void emitPlaying(bool value) {
    state = state.copyWith(playing: value);
    playingController.add(value);
  }

  void emitPosition(Duration value) {
    state = state.copyWith(position: value);
    positionController.add(value);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (volumeFailure case final failure?) throw failure;
    volumes.add(volume);
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    emitPlaying(false);
  }

  @override
  Future<void> stop() async {
    state = PlayerState(volume: state.volume);
    playingController.add(false);
    completedController.add(false);
    positionController.add(Duration.zero);
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await super.dispose();
  }
}
