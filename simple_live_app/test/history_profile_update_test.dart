// Draft destination: simple_live_app/test/history_profile_update_test.dart.
// Not executed: the root task owns the Flutter runner.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/local_sync_data_merger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同 ID 资料更新后的计时写入保留新资料和全部观看增量', () async {
    final fixture = _SessionFixture({
      'a': _history('a', total: 100, pending: 10),
    });
    await fixture.service.start(_history('a'));
    fixture.clock.advance(10);

    await fixture.service.commitHistory(
      () async {
        fixture.records['a'] = fixture.records['a']!.copyWith(
          userName: '新主播',
          face: 'new-avatar',
        );
      },
      sourceId: 'a',
      targetId: 'a',
    );
    fixture.clock.advance(5);
    await fixture.service.stop(expectedRoomId: 'a');

    final result = fixture.records['a']!;
    expect(result.userName, '新主播');
    expect(result.face, 'new-avatar');
    expect(result.duration.inSeconds, 115);
    expect(result.syncDuration, 25);
  });

  test('可空历史参与活动会话 rebase 时按零计算但不改写原字段', () async {
    final nullable = _history('a')..watchDuration = null;
    final fixture = _SessionFixture({'a': nullable});
    await fixture.service.start(_history('a'));
    await fixture.service.commitHistory(
      () async {
        fixture.records['a'] = fixture.records['a']!.copyWith(userName: '新主播');
      },
      sourceId: 'a',
      targetId: 'a',
    );
    expect(nullable.watchDuration, isNull);
    expect(fixture.records['a']!.watchDuration, isNull);
    expect(fixture.service.curLiveRoomHistory!.watchDuration, isNull);
    expect(fixture.service.curLiveRoomHistory!.duration, Duration.zero);
    fixture.clock.advance(3);
    await fixture.service.stop(expectedRoomId: 'a');
    expect(fixture.records['a']!.duration.inSeconds, 3);
    expect(fixture.records['a']!.syncDuration, 3);
    expect(nullable.watchDuration, isNull);
  });

  test('亚秒 checkpoint 与提交耗时按累计整数秒结算，pending 不丢秒或重复', () async {
    final fixture = _SessionFixture({
      'a': _history('a'),
      'b': _history('b', total: 100, pending: 10),
    });
    await fixture.service.start(_history('a'));
    fixture.clock.advanceMilliseconds(600);
    await fixture.service.commitHistory(
      () async {
        fixture.records['a'] = fixture.records['a']!.copyWith(userName: '刷新资料');
      },
      sourceId: 'a',
      targetId: 'a',
    );
    expect(fixture.records['a']!.duration.inSeconds, 0);
    expect(fixture.records['a']!.syncDuration, 0);
    fixture.clock.advanceMilliseconds(600);
    await fixture.service.commitHistory(
      () async {
        fixture.move('a', 'b');
        fixture.clock.advanceMilliseconds(1100);
      },
      sourceId: 'a',
      targetId: 'b',
    );
    await fixture.service.stop(expectedRoomId: 'a');
    expect(fixture.records['b']!.duration.inSeconds, 102);
    expect(fixture.records['b']!.syncDuration, 12);
    final synced = HistorySyncResource()
        .merge([fixture.records['b']!], [_history('b', total: 90)])
        .single;
    expect(synced.duration.inSeconds, 102);
  });

  test('资料提交等待已经排队的历史写入，不被迟到旧快照覆盖', () async {
    final writing = Completer<void>();
    final release = Completer<void>();
    final operations = <String>[];
    final fixture = _SessionFixture(
      {},
      beforeWrite: (history) async {
        operations.add('write:${history.duration.inSeconds}');
        if (!writing.isCompleted) {
          writing.complete();
          await release.future;
        }
      },
    );
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    await fixture.service.start(_history('a'));
    await writing.future;
    fixture.clock.advance(4);
    var committed = false;
    final updating = fixture.service.commitHistory(
      () async {
        committed = true;
        operations.add('commit');
        fixture.records['a'] = fixture.records['a']!.copyWith(userName: '新主播');
      },
      sourceId: 'a',
      targetId: 'a',
    );
    await Future<void>.delayed(Duration.zero);
    expect(committed, isFalse);

    release.complete();
    await updating;
    fixture.clock.advance(2);
    await fixture.service.stop(expectedRoomId: 'a');
    expect(operations, ['write:0', 'write:4', 'commit', 'write:6']);
    expect(fixture.records['a']!.userName, '新主播');
    expect(fixture.records['a']!.duration.inSeconds, 6);
  });

  for (final activeId in ['a', 'b']) {
    test('迁移时活动房间 $activeId 重设基线且原播放器仍能停止会话', () async {
      final fixture = _SessionFixture({
        'a': _history('a', total: 100, pending: 10),
        'b': _history('b', total: 200, pending: 20),
      });
      await fixture.service.start(_history(activeId));
      fixture.clock.advance(5);
      await fixture.service.commitHistory(
        () async {
          fixture.move('a', 'b');
          fixture.clock.advance(4); // 数据库提交期间仍在观看。
        },
        sourceId: 'a',
        targetId: 'b',
      );
      fixture.clock.advance(3);
      await fixture.service.stop(expectedRoomId: activeId);

      expect(fixture.service.curLiveRoomHistory, isNull);
      expect(fixture.clock.running, isFalse);
      expect(fixture.records['a']!.deleted, isTrue);
      expect(fixture.records['b']!.userName, '新主播');
      expect(fixture.records['b']!.duration.inSeconds, 312);
      expect(fixture.records['b']!.syncDuration, 132);
    });
  }

  testWidgets('提交中的 Timer 与新房间 start 在同一会话队列中顺序执行', (tester) async {
    final fixture = _SessionFixture(
      {
        'a': _history('a', total: 100, pending: 10),
        'b': _history('b', total: 200, pending: 20),
      },
      saveInterval: const Duration(seconds: 1),
      registerTeardown: false,
    );
    final entered = Completer<void>();
    final release = Completer<void>();
    try {
      await fixture.service.start(_history('a'));
      fixture.clock.advance(5);
      final updating = fixture.service.commitHistory(
        () async {
          entered.complete();
          await release.future;
          fixture.move('a', 'b');
        },
        sourceId: 'a',
        targetId: 'b',
      );
      await tester.pump();
      expect(entered.isCompleted, isTrue);
      fixture.clock.advance(3);
      await tester.pump(const Duration(seconds: 3));
      final changing = fixture.service.start(_history('c'));
      expect(fixture.service.curLiveRoomHistory!.id, 'a');
      release.complete();
      await tester.pump();
      await updating;
      await changing;
      fixture.clock.advance(2);
      await fixture.service.stop(expectedRoomId: 'c');

      expect(fixture.records['a']!.deleted, isTrue);
      expect(fixture.records['b']!.duration.inSeconds, 308);
      expect(fixture.records['c']!.duration.inSeconds, 2);
      expect(tester.takeException(), isNull);
    } finally {
      if (!release.isCompleted) release.complete();
      await tester.pump();
      // 锁和异步清理仍在本案例的 FakeAsync 域内，不能留给外层 tearDown。
      await fixture.service.stop();
    }
  });

  test('提交失败保留原错误、原会话身份和后续计时基线', () async {
    final fixture = _SessionFixture({
      'a': _history('a', total: 100, pending: 10),
    });
    await fixture.service.start(_history('a'));
    fixture.clock.advance(5);
    final failure = StateError('commit failed');
    await expectLater(
      fixture.service.commitHistory<void>(
        () async => throw failure,
        sourceId: 'a',
        targetId: 'b',
      ),
      throwsA(same(failure)),
    );
    fixture.clock.advance(2);
    await fixture.service.stop(expectedRoomId: 'a');
    expect(fixture.records['a']!.userName, '原主播');
    expect(fixture.records['a']!.duration.inSeconds, 107);
    expect(fixture.records['a']!.syncDuration, 17);
    expect(fixture.records.containsKey('b'), isFalse);
    expect(fixture.clock.running, isFalse);
  });

  group('持久历史删除状态与同步', () {
    late Directory directory;
    late DBService database;

    setUpAll(Hive.registerAdapters);
    setUp(() async {
      Get.testMode = true;
      directory = await Directory.systemTemp.createTemp(
        'history_profile_test_',
      );
      Hive.init(directory.path);
      database = Get.put(DBService());
      await database.init();
    });
    tearDown(() async {
      Get.reset();
      await Hive.close();
      await directory.delete(recursive: true);
    });

    test('迁出墓碑重开 Box 后仍隐藏，普通取消关注的历史仍可见且同步包含全集', () async {
      final gone = _history('gone', total: 100).copyWith(deleted: true);
      final visible = _history('visible', total: 20);
      await database.historyBox.putAll({'gone': gone, 'visible': visible});
      await database.followBox.put(
        'visible',
        FollowUser(
          id: 'visible',
          roomId: 'visible',
          siteId: 'test',
          userName: '主播',
          face: '',
          addTime: DateTime(2026),
          deleted: true,
        ),
      );
      await database.flush();
      await Hive.close();
      await database.init();

      expect(database.getHistory('gone'), isNull);
      expect(database.getHistories().map((history) => history.id), ['visible']);
      expect(database.historyBox.get('gone')!.deleted, isTrue);
      expect(
        (await HistorySyncResource().loadLocal()).map((item) => item.id),
        unorderedEquals(['gone', 'visible']),
      );
    });

    test('旧八字段 Hive 历史无需 deleted 字段即可读取', () async {
      await Hive.close();
      Hive.registerAdapter<History>(_LegacyHistoryAdapter(), override: true);
      addTearDown(() {
        Hive.registerAdapter<History>(HistoryAdapter(), override: true);
      });
      await database.init();
      await database.historyBox.put(
        'legacy',
        _history('legacy', total: 100, pending: 10),
      );
      await database.flush();
      await Hive.close();
      Hive.registerAdapter<History>(HistoryAdapter(), override: true);
      await database.init();
      final restored = database.getHistory('legacy')!;
      expect(restored.deleted, isFalse);
      expect(restored.duration.inSeconds, 100);
      expect(restored.syncDuration, 10);
    });

    test('旧 JSON 缺少 deleted 按正常记录读取，重新观看从零开始并可同步恢复', () async {
      final oldJson = _history('a', total: 100).toJson()..remove('deleted');
      expect(History.fromJson(oldJson).deleted, isFalse);
      final deletion = _history('a', total: 100).copyWith(deleted: true);
      await database.historyBox.put('a', deletion);
      final clock = _Clock();
      final service = HistoryService(clock: clock);
      addTearDown(service.stop);
      await service.start(_history('a').copyWith(updateTime: DateTime.now()));
      clock.advance(3);
      await service.stop(expectedRoomId: 'a');
      final watched = database.getHistory('a')!;
      expect(watched.deleted, isFalse);
      expect(watched.duration.inSeconds, 3);
      final merged = HistorySyncResource().merge([watched], [deletion]);
      expect(merged.single.deleted, isFalse);
      expect(merged.single.duration.inSeconds, 3);
    });
  });

  test('源 History 墓碑压制旧远端，目标域 pending 保持下一次同步总量', () {
    final deletedAt = DateTime(2026, 12, 14);
    final tombstone = _history(
      'a',
      total: 100,
    ).copyWith(deleted: true, updateTime: deletedAt);
    final target = _history('b', total: 300, pending: 120);
    final merged = HistorySyncResource().merge(
      [tombstone, target],
      [_history('a', total: 90), _history('b', total: 180)],
    );
    expect(merged.singleWhere((item) => item.id == 'a').deleted, isTrue);
    expect(
      merged.singleWhere((item) => item.id == 'b').duration.inSeconds,
      300,
    );
    expect(merged.singleWhere((item) => item.id == 'b').syncDuration, 0);

    final repeated = HistorySyncResource().merge(merged, merged);
    expect(
      repeated.singleWhere((item) => item.id == 'b').duration.inSeconds,
      300,
    );
    expect(repeated.singleWhere((item) => item.id == 'a').deleted, isTrue);
  });

  test('仅本地的新目标首次同步清零输出，继续观看后三秒不重复累加', () {
    final resource = HistorySyncResource();
    final local = _history('b', total: 100, pending: 100);
    final remoteSource = _history('a', total: 100, pending: 30);
    final first = resource.merge([local], [remoteSource]);
    final firstTarget = first.singleWhere((item) => item.id == 'b');
    expect(firstTarget.duration.inSeconds, 100);
    expect(first.every((item) => item.syncDuration == 0), isTrue);
    expect(local.syncDuration, 100);
    expect(remoteSource.syncDuration, 30);
    expect(firstTarget, isNot(same(local)));

    final watched = firstTarget.copyWith(
      watchDuration: const Duration(seconds: 103).toHMSString(),
      syncDuration: 3,
    );
    final second = resource.merge([watched], first);
    final secondTarget = second.singleWhere((item) => item.id == 'b');
    expect(secondTarget.duration.inSeconds, 103);
    expect(secondTarget.syncDuration, 0);
    expect(watched.syncDuration, 3);
  });

  test('历史总量格式不同但秒数一致时不重复增加 pending', () {
    final local = _history(
      'a',
      total: 180,
      pending: 30,
    ).copyWith(watchDuration: '00:03:00');
    final remote = _history('a', total: 180);
    final merged = HistorySyncResource().merge([local], [remote]).single;
    expect(merged.duration.inSeconds, 180);
    expect(merged.syncDuration, 0);
  });

  test('本地同步相同时间墓碑胜，较新观看可恢复，显式覆盖保持恢复语义', () {
    final alive = _history('a');
    final deleted = alive.copyWith(deleted: true);
    final incomingAlive = LocalSyncDataMerger.histories(
      existing: [deleted],
      incoming: [alive],
      overlay: false,
    );
    expect(incomingAlive['a']!.deleted, isTrue);
    final incomingDeleted = LocalSyncDataMerger.histories(
      existing: [alive],
      incoming: [deleted],
      overlay: false,
    );
    expect(incomingDeleted['a']!.deleted, isTrue);
    final watched = alive.copyWith(
      updateTime: alive.updateTime.add(const Duration(seconds: 1)),
    );
    expect(
      LocalSyncDataMerger.histories(
        existing: [deleted],
        incoming: [watched],
        overlay: false,
      )['a']!.deleted,
      isFalse,
    );
    expect(
      LocalSyncDataMerger.histories(
        existing: [deleted],
        incoming: [alive],
        overlay: true,
      )['a']!.deleted,
      isFalse,
    );
  });
}

class _SessionFixture {
  _SessionFixture(
    this.records, {
    Future<void> Function(History)? beforeWrite,
    Duration saveInterval = const Duration(days: 1),
    bool registerTeardown = true,
  }) {
    service = HistoryService(
      clock: clock,
      saveInterval: saveInterval,
      historyReader: (id) => records[id],
      historyWriter: (history) async {
        await beforeWrite?.call(history);
        records[history.id] = history.copyWith();
      },
    );
    if (registerTeardown) addTearDown(service.stop);
  }

  final Map<String, History> records;
  final _Clock clock = _Clock();
  late final HistoryService service;

  void move(String sourceId, String targetId) {
    final source = records[sourceId]!;
    final target = records[targetId]!;
    records[targetId] = target.copyWith(
      userName: '新主播',
      watchDuration: (source.duration + target.duration).toHMSString(),
      syncDuration: source.duration.inSeconds + target.syncDuration,
    );
    records[sourceId] = source.copyWith(
      deleted: true,
      syncDuration: 0,
      updateTime: DateTime.now(),
    );
  }
}

History _history(String id, {int total = 0, int pending = 0}) => History(
  id: id,
  roomId: id,
  siteId: 'test',
  userName: '原主播',
  face: 'old-avatar',
  updateTime: DateTime(2026, 9, 2),
  watchDuration: Duration(seconds: total).toHMSString(),
  syncDuration: pending,
);

class _Clock implements HistorySessionClock {
  Duration value = Duration.zero;
  bool running = false;

  void advance(int seconds) {
    if (running) value += Duration(seconds: seconds);
  }

  void advanceMilliseconds(int milliseconds) {
    if (running) value += Duration(milliseconds: milliseconds);
  }

  @override
  Duration get elapsed => value;
  @override
  void reset() => value = Duration.zero;
  @override
  void start() => running = true;
  @override
  void stop() => running = false;
}

class _LegacyHistoryAdapter extends HistoryAdapter {
  @override
  void write(BinaryWriter writer, History obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.roomId)
      ..writeByte(2)
      ..write(obj.siteId)
      ..writeByte(3)
      ..write(obj.userName)
      ..writeByte(4)
      ..write(obj.face)
      ..writeByte(5)
      ..write(obj.updateTime)
      ..writeByte(6)
      ..write(obj.watchDuration)
      ..writeByte(7)
      ..write(obj.syncDuration);
  }
}
