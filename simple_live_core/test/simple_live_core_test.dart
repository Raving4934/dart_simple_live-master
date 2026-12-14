import 'dart:async';
import 'dart:io';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void testBiliSite() {
  final site = BiliBiliSite();
  // Lazy shared prerequisites also allow an individual test to be selected.
  late final recommendations = site.getRecommendRooms();
  late final categories = site.getCategores();
  late final Future<LiveRoomDetail> roomDetail = recommendations.then(
    (result) => _findLiveRoom(site, result.items),
  );
  late final Future<List<LivePlayQuality>> playQualities = roomDetail.then(
    (detail) => site.getPlayQualites(detail: detail),
  );

  test('getRecommendRooms', () async {
    final result = await recommendations;
    expect(result, isNotNull);
    expect(result.items, isNotEmpty);
    for (final item in result.items) {
      expect(item.roomId, isNotEmpty);
      expect(item.title, isNotEmpty);
      expect(item.cover, isNotEmpty);
      expect(item.userName, isNotEmpty);
    }
    print('recommendations=${result.items.length}');
  });

  test('getCategores', () async {
    final result = await categories;
    expect(result, isNotEmpty);
    for (final item in result) {
      expect(item.name, isNotEmpty);
      for (final child in item.children) {
        expect(child.name, isNotEmpty);
        expect(child.id, isNotEmpty);
        expect(child.parentId, isNotEmpty);
      }
    }
  });

  test('getCategoryRooms', () async {
    final category = (await categories).first.children.first;
    final result = await site.getCategoryRooms(category);
    expect(result, isNotNull);
    expect(result.items, isNotEmpty);
    for (final item in result.items) {
      expect(item.roomId, isNotEmpty);
      expect(item.title, isNotEmpty);
      expect(item.cover, isNotEmpty);
      expect(item.userName, isNotEmpty);
    }
  });

  test('searchRooms', () async {
    final result = await site.searchRooms('LOL');
    expect(result, isNotNull);
    expect(result.items, isNotEmpty);
    for (final item in result.items) {
      expect(item.roomId, isNotEmpty);
      expect(item.title, isNotEmpty);
      expect(item.cover, isNotEmpty);
      expect(item.userName, isNotEmpty);
    }
  });

  test('searchAnchors', () async {
    final result = await site.searchAnchors('联盟');
    expect(result, isNotNull);
    expect(result.items, isNotEmpty);
    for (final item in result.items) {
      expect(item.roomId, isNotEmpty);
      expect(item.userName, isNotEmpty);
    }
  });

  test('getRoomDetail', () async {
    final detail = await roomDetail;
    expect(detail, isNotNull);
    expect(detail.roomId, isNotEmpty);
    expect(detail.status, isTrue);
    expect(detail.danmakuData, isNotNull);
    print('selected live room=${detail.roomId}');
  });

  test('getPlayQuality', () async {
    final qualities = await playQualities;
    expect(qualities, isNotEmpty);
    for (final item in qualities) {
      expect(item.quality, isNotEmpty);
      expect(item.data, isNotNull);
    }
    print('qualities=${qualities.length}');
  });

  test('getPlayUrls', () async {
    final urls = await site.getPlayUrls(
      detail: await roomDetail,
      quality: (await playQualities).first,
    );
    expect(urls, isNotNull);
    expect(urls.urls, isNotEmpty);
    print('play urls=${urls.urls.length}');
  });

  test('getDanmaku', () async {
    final detail = await roomDetail;
    final danmaku = site.getDanmaku();
    expect(danmaku, isNotNull);
    expect(danmaku, isA<LiveDanmaku>());
    var closed = false;
    var ready = false;
    var msgCount = 0;
    final firstReady = Completer<void>();
    final connectionClock = Stopwatch()..start();
    final startupCloseNotifications = <String>[];
    final messageTypes = <LiveMessageType, int>{};
    var describeChannel = () => 'channel not ready';
    danmaku.onReady = () {
      ready = true;
      if (!firstReady.isCompleted) firstReady.complete();
      final channel = (danmaku as BiliBiliDanmaku).webScoketUtils?.webSocket;
      describeChannel = () =>
          'code=${channel?.closeCode} reason=${channel?.closeReason}';
      print('danmaku ready at ${connectionClock.elapsedMilliseconds}ms');
    };
    danmaku.onClose = (message) {
      if (ready) {
        // Once ready, even a later successful reconnect cannot erase a close.
        closed = true;
      } else {
        startupCloseNotifications.add(message);
      }
      print(
        'danmaku close at ${connectionClock.elapsedMilliseconds}ms '
        '(ready=$ready): '
        '$message; ${describeChannel()}',
      );
    };
    danmaku.onMessage = (message) {
      msgCount++;
      messageTypes.update(
        message.type,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    };
    try {
      await danmaku.start(detail.danmakuData);
      // start() launches connect(); it does not mean the socket is ready yet.
      await firstReady.future.timeout(const Duration(seconds: 30));
      // Observe a full 30 seconds after the first successful handshake.
      await Future<void>.delayed(const Duration(seconds: 30));
      print(
        'danmaku ready=$ready closed=$closed messages=$msgCount '
        'types=$messageTypes startupCloseNotifications=$startupCloseNotifications',
      );
      expect(ready, isTrue);
      expect(closed, isFalse);
      expect(msgCount, greaterThan(0));
    } finally {
      await danmaku.stop();
    }
  });
}

Future<LiveRoomDetail> _findLiveRoom(
  LiveSite site,
  List<LiveRoomItem> rooms,
) async {
  final checked = <String>[];
  // A recommended room can go offline between listing and detail retrieval.
  // Only an offline status chooses another candidate; API errors still fail.
  for (final room in rooms.take(5)) {
    final detail = await site.getRoomDetail(roomId: room.roomId);
    checked.add('${room.roomId}:${detail.status}');
    print('candidate room=${room.roomId} live=${detail.status}');
    if (detail.status) return detail;
  }
  throw StateError('No live room among checked recommendations: $checked');
}

void main() {
  CoreLog.requestLogType = RequestLogType.short;
  final enabled = Platform.environment['RUN_LIVE_INTEGRATION_TESTS'] == 'true';
  group(
    'bili live integration tests',
    testBiliSite,
    skip: enabled ? false : '设置 RUN_LIVE_INTEGRATION_TESTS=true 后运行公网集成测试',
    // Budget includes prerequisites, up to five offline candidates, ready wait
    // and the stable observation. HTTP/parse errors still fail immediately.
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
