import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/src/rust/frb_generated.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'support/smart_dialog_host.dart';
import 'support/tracked_danmaku_mask.dart';

void main() {
  // Loads the host library and checks its generated API hash. No Rust mock API.
  setUpAll(RustLib.init);
  tearDownAll(RustLib.dispose);

  testWidgets('前台第51条发布后才去重，低频保持500ms处理和24ms发布', (tester) async {
    await _withChat(tester, (h) async {
      for (var index = 0; index < 50; index++) {
        h.send('preload');
      }
      final mask = h.trackMask();
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.controller.messages, hasLength(50));
      expect(mask.batches, isEmpty);
      h.send('preload-51');
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.controller.messages, hasLength(51));

      h.send('same');
      h.send('same');
      await tester.pump(const Duration(milliseconds: 499));
      expect(mask.batches, isEmpty);
      expect(h.controller.drawn, hasLength(51));
      await tester.pump(const Duration(milliseconds: 1));
      expect(mask.batches, [
        ['same', 'same'],
      ]);
      expect(h.controller.drawn, hasLength(52));
      expect(h.controller.messages, hasLength(51));
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.texts, [...List.filled(50, 'preload'), 'preload-51', 'same']);
    });
  });

  testWidgets('首个24ms内的前台突发仍全部预加载，聊天只保留最近400条', (tester) async {
    await _withChat(tester, (h) async {
      for (var index = 0; index < 1000; index++) {
        h.send('preload-$index');
      }
      final mask = h.trackMask();
      expect(h.controller.messages, isEmpty);
      expect(h.controller.drawn, hasLength(1000));
      expect(mask.batches, isEmpty);
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.texts, List.generate(400, (index) => 'preload-${600 + index}'));
      h.send('filtered');
      await tester.pump(const Duration(milliseconds: 500));
      expect(mask.batches.single, ['filtered']);
    });
  });

  testWidgets('第256条立即处理整批，后续消息按顺序进入下一批', (tester) async {
    await _withChat(tester, (h) async {
      final mask = await h.prime(tester);
      for (var index = 0; index < 255; index++) {
        h.send('message-$index');
      }
      expect(mask.batches, isEmpty);
      h.send('message-255');
      expect(
        mask.batches.single,
        List.generate(256, (index) => 'message-$index'),
      );
      h.send('message-256');
      await tester.pump(const Duration(milliseconds: 499));
      expect(mask.batches, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(mask.batches.last, ['message-256']);
      expect(
        h.controller.drawn,
        List.generate(257, (index) => 'message-$index'),
      );
    });
  });

  testWidgets('系统消息立即发布，待发布普通消息仍等24ms并保持原顺序', (tester) async {
    await _withChat(tester, (h) async {
      h.send('pending-1');
      h.send('pending-2');
      h.controller.addSysMsg('system');
      expect(h.texts, ['system']);
      await tester.pump(const Duration(milliseconds: 23));
      expect(h.texts, ['system']);
      await tester.pump(const Duration(milliseconds: 1));
      expect(h.texts, ['system', 'pending-1', 'pending-2']);
    }, maskEnabled: false);
  });

  testWidgets('24ms内切换上拉状态仍按发布时状态补足最早消息及最新100条', (tester) async {
    await _withChat(tester, (h) async {
      h.controller.addSysMsg('existing');
      for (var index = 0; index < 3000; index++) {
        h.send('pending-$index');
      }
      h.controller.addSysMsg('system');
      h.controller.disableAutoScroll.value = true;
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.texts, [
        'existing',
        'system',
        ...List.generate(398, (index) => 'pending-$index'),
      ]);
      h.controller.resumeChatAutoScroll();
      expect(h.texts, [
        ...List.generate(300, (index) => 'pending-${98 + index}'),
        ...List.generate(100, (index) => 'pending-${2900 + index}'),
      ]);
    }, maskEnabled: false);
  });

  testWidgets('后台20000条原始输入全部去重，零聊天通知，恢复保留最近400个结果', (tester) async {
    await _withChat(tester, (h) async {
      final mask = await h.prime(tester);
      var notifications = 0;
      final subscription = h.controller.messages.listen((_) => notifications++);
      try {
        h.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
        final inputs = [
          for (var index = 0; index < 10000; index++) ...[
            'message-$index',
            'message-$index',
          ],
        ];
        for (final text in inputs) {
          h.send(text);
        }
        await tester.pump(const Duration(milliseconds: 500));
        expect(mask.batches.every((batch) => batch.length <= 256), isTrue);
        expect(mask.batches.expand((batch) => batch), inputs);
        expect(h.controller.messages, hasLength(51));
        expect(h.controller.drawn, isEmpty);
        expect(notifications, 0);

        h.controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(notifications, 1);
        expect(
          h.texts,
          List.generate(400, (index) => 'message-${9600 + index}'),
        );
        expect(h.controller.drawn, isEmpty);
        h.send('message-9999');
        h.send('foreground');
        await tester.pump(const Duration(milliseconds: 500));
        expect(h.controller.drawn, ['foreground']);
      } finally {
        await subscription.cancel();
      }
    });
  });

  testWidgets('恢复前排空后台余批且不补播，后台预加载也在51条后进入去重', (tester) async {
    await _withChat(tester, (h) async {
      h.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      for (var index = 0; index < 51; index++) {
        h.send('preload-$index');
      }
      final mask = h.trackMask();
      h.send('same');
      h.send('same');
      expect(mask.batches, isEmpty);
      expect(h.controller.messages, isEmpty);
      h.controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(mask.batches.single, ['same', 'same']);
      expect(h.controller.messages, hasLength(52));
      expect(h.texts.last, 'same');
      expect(h.controller.drawn, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(mask.batches, hasLength(1));
    });
  });

  testWidgets('关闭去重时后台聊天同样有界且只在恢复时发布', (tester) async {
    await _withChat(tester, (h) async {
      h.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      for (var index = 0; index < 2000; index++) {
        h.send('message-$index');
      }
      await tester.pump(const Duration(seconds: 5));
      expect(h.controller.rustDanmakuMask, isNull);
      expect(h.controller.messages, isEmpty);
      h.controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(h.texts, List.generate(400, (index) => 'message-${1600 + index}'));
      expect(h.controller.drawn, isEmpty);
    }, maskEnabled: false);
  });

  testWidgets('上拉阅读时保留400条原记录，恢复自动滚动追加后台最新100条', (tester) async {
    await _withChat(tester, (h) async {
      for (var index = 0; index < 400; index++) {
        h.send('visible-$index');
      }
      await tester.pump(const Duration(milliseconds: 24));
      h.controller.disableAutoScroll.value = true;
      h.controller.drawn.clear();
      h.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      for (var index = 0; index < 1000; index++) {
        h.send('background-$index');
      }
      h.controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(h.texts, List.generate(400, (index) => 'visible-$index'));
      h.controller.resumeChatAutoScroll();
      expect(h.texts, [
        ...List.generate(300, (index) => 'visible-${100 + index}'),
        ...List.generate(100, (index) => 'background-${900 + index}'),
      ]);
      expect(h.controller.drawn, isEmpty);
    }, maskEnabled: false);
  });

  testWidgets('系统和礼物仍计入预加载，关键词先屏蔽，礼物与进场不进Rust', (tester) async {
    await _withChat(tester, (h) async {
      for (var index = 0; index < 49; index++) {
        h.send('preload-$index');
      }
      final mask = h.trackMask();
      await tester.pump(const Duration(milliseconds: 24));
      h.controller.addSysMsg('system');
      expect(h.controller.messages, hasLength(50));
      h.controller.onWSMessage(_message('gift', type: LiveMessageType.gift));
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.controller.messages, hasLength(51));
      h.settings.shieldList.assignAll(['blocked']);
      h.send('blocked');
      h.send('allowed');
      h.controller.onWSMessage(_message('vip', type: LiveMessageType.vipEnter));
      h.controller.liveStatus.value = false;
      final drawnBefore = h.controller.drawn.length;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 24));
      expect(mask.batches.single, ['allowed']);
      expect(h.texts.skip(49), ['system', 'gift', 'vip', 'allowed']);
      expect(h.controller.drawn, hasLength(drawnBefore));
    });
  });

  testWidgets('设置改变先处理旧批，再使用新的窗口、归一化和频次', (tester) async {
    await _withChat(tester, (h) async {
      final oldMask = await h.prime(tester);
      h.send('A!');
      h.send('a');
      h.settings.danmuTextNormalization.value = false;
      h.settings.danmuFrequencyControl.value = true;
      h.settings.danmuMaxFrequency.value = 3;
      h.settings.danmuWindowMs.value = 20;
      h.send('B');
      expect(oldMask.batches.single, ['A!', 'a']);
      expect(oldMask.disposeCalls, 1);
      final newMask = h.trackMask();
      for (var index = 0; index < 3; index++) {
        h.send('B');
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 24));
      expect(h.texts.skip(51), ['A!', 'B', 'B', 'B']);
      for (final text in ['Case', 'Case', 'Case', 'case']) {
        h.send(text);
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.controller.drawn.skip(4), ['Case', 'Case', 'Case', 'case']);
      newMask.clockMs = BigInt.from(20999);
      h.send('B');
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.controller.drawn.where((text) => text == 'B'), hasLength(3));
      newMask.clockMs = BigInt.from(21000);
      h.send('B');
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.controller.drawn.where((text) => text == 'B'), hasLength(4));
    });
  });

  testWidgets('关闭去重先提交旧批，重新开启使用空历史并按当前配置', (tester) async {
    await _withChat(tester, (h) async {
      final oldMask = await h.prime(tester);
      h.send('same');
      h.settings.danmakuMaskEnable.value = false;
      h.send('same');
      expect(oldMask.batches.single, ['same']);
      expect(oldMask.disposeCalls, 1);
      expect(h.controller.rustDanmakuMask, isNull);
      expect(h.controller.drawn, ['same', 'same']);
      h.settings.danmakuMaskEnable.value = true;
      h.send('same');
      final newMask = h.trackMask();
      await tester.pump(const Duration(milliseconds: 500));
      expect(newMask.batches.single, ['same']);
      expect(h.controller.drawn, ['same', 'same', 'same']);
    });
  });

  testWidgets('换房丢弃旧余批并释放旧实例，旧回调无效，新房按当前配置重建', (tester) async {
    await pumpSmartDialogHost(tester);
    await _withChat(tester, (h) async {
      final oldMask = await h.prime(tester);
      h.send('same');
      await tester.pump(const Duration(milliseconds: 500));
      h.send('obsolete');
      final socket = _HoldingDanmaku();
      h.controller.liveDanmaku = socket;
      h.controller.initDanmau(socket, 0);
      h.settings.danmuFrequencyControl.value = true;
      h.settings.danmuMaxFrequency.value = 2;
      final switching = h.controller.resetRoom(h.controller.site, 'new-room');
      try {
        socket.onMessage?.call(_message('late-old-room'));
        expect(oldMask.disposeCalls, 1);
        expect(h.controller.messages, isEmpty);
        expect(oldMask.batches.expand((batch) => batch), ['same']);
        for (var index = 0; index < 51; index++) {
          h.controller.addSysMsg('new-preload-$index');
        }
        final newMask = h.trackMask();
        for (var index = 0; index < 3; index++) {
          h.send('same');
        }
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 24));
        expect(newMask.batches.single, ['same', 'same', 'same']);
        expect(h.texts.skip(51), ['same', 'same']);
      } finally {
        socket.stopped.complete();
        await tester.pump();
        await switching;
      }
      expect(h.controller.loadCount, 1);
    });
  });

  testWidgets('同房刷新只丢弃旧余批，保留窗口历史并取消旧timer', (tester) async {
    await _withChat(tester, (h) async {
      final mask = await h.prime(tester);
      h.send('same');
      await tester.pump(const Duration(milliseconds: 500));
      h.send('obsolete');
      await h.controller.refreshRoom();
      h.send('same');
      await tester.pump(const Duration(milliseconds: 500));
      expect(mask.batches, [
        ['same'],
        ['same'],
      ]);
      expect(mask.disposeCalls, 0);
      expect(h.controller.drawn, ['same']);
      expect(h.controller.loadCount, 1);
    });
  });

  testWidgets('关闭取消未处理批，等待socket停止后只释放一次真实Rust实例', (tester) async {
    await _withChat(tester, (h) async {
      final mask = await h.prime(tester);
      final socket = _HoldingDanmaku();
      h.controller.liveDanmaku = socket;
      h.send('pending');
      h.controller.onDelete();
      h.send('after-close');
      try {
        await tester.pump(const Duration(seconds: 1));
        await tester.idle();
        expect(socket.stopCalls, 1);
        expect(mask.batches, isEmpty);
        expect(mask.disposeCalls, 0);
      } finally {
        socket.stopped.complete();
      }
      await tester.pump();
      await tester.idle();
      h.controller.onDelete();
      expect(mask.disposeCalls, 1);
      expect(h.controller.drawn, isEmpty);
    });
  });
}

Future<void> _withChat(
  WidgetTester tester,
  Future<void> Function(_ChatHarness harness) body, {
  bool maskEnabled = true,
}) async {
  Get.testMode = true;
  final settings = _MemorySettings()
    ..danmakuMaskEnable.value = maskEnabled
    ..danmuFrequencyControl.value = false;
  Get.put<AppSettingsController>(settings);
  Get.put<HistoryService>(HistoryService());
  final harness = _ChatHarness(settings);
  try {
    await body(harness);
  } finally {
    harness.controller.onDelete();
    await tester.pump(const Duration(seconds: 2));
    await tester.idle();
    harness.controller.scrollController.dispose();
    Log.debugLogs.clear();
    Get.reset();
  }
}

class _ChatHarness {
  _ChatHarness(this.settings);

  final _MemorySettings settings;
  final _ChatRoomController controller = _ChatRoomController()
    ..danmakuController = null
    ..liveStatus.value = true;

  List<String> get texts =>
      controller.messages.map((message) => message.message).toList();

  void send(String text) => controller.onWSMessage(_message(text));

  TrackedDanmakuMask trackMask() {
    final tracked = TrackedDanmakuMask(controller.rustDanmakuMask!)
      ..clockMs = BigInt.from(1000);
    controller.rustDanmakuMask = tracked;
    return tracked;
  }

  Future<TrackedDanmakuMask> prime(WidgetTester tester) async {
    for (var index = 0; index < 51; index++) {
      send('preload-$index');
    }
    await tester.pump(const Duration(milliseconds: 24));
    controller.drawn.clear();
    return trackMask();
  }
}

LiveMessage _message(
  String text, {
  LiveMessageType type = LiveMessageType.chat,
}) => LiveMessage(
  type: type,
  userName: 'fixture',
  message: text,
  color: LiveMessageColor.white,
);

class _MemorySettings extends AppSettingsController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

class _ChatRoomController extends LiveRoomController {
  _ChatRoomController()
    : super(
        pSite: Site(
          id: 'chat-fixture',
          name: 'fixture',
          logo: '',
          iconData: Icons.live_tv,
          liveSite: _FixtureSite(),
        ),
        pRoomId: 'room',
      );

  final List<String> drawn = [];
  int loadCount = 0;
  final Player _player = _FixturePlayer();

  @override
  Player get player => _player;

  @override
  void addDanmaku(List<DanmakuContentItem> items) {
    drawn.addAll(items.map((item) => item.text));
  }

  @override
  Future<void> loadData() async {
    loadCount++;
  }

  @override
  Future<void> resetSystem() async {}
}

class _FixtureSite extends LiveSite {}

class _FixturePlayer implements Player {
  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected player operation: ${invocation.memberName}');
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
