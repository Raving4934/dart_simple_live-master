// Settings fixture skips application startup IO.
// ignore_for_file: must_call_super
// Draft destination: simple_live_app/test/webdav_history_session_integration_test.dart.
// Not executed here: audit owns the Flutter runner and will capture red/green.
// All I/O is real temporary Hive storage or an in-memory WebDAV ZIP transport.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/common/sync_mode.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/executor/sync_executor.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

const _sourceId = 'fixture-source_a';
const _targetId = 'fixture-target_b';
const _phaseTimeout = Duration(seconds: 10);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Hive.registerAdapters);

  test('上传旧快照期间迁移仍保留墓碑、目标和标签，后续观看与同步不复活源', () async {
    final fixture = await _Fixture.create(
      localTotal: 100,
      localPending: 0,
      remoteTotal: 100,
    );
    addTearDown(fixture.close);
    await fixture.history.start(fixture.database.getHistory(_sourceId)!);

    final startedAt = DateTime.now().millisecondsSinceEpoch;
    final firstSync = fixture.executor.sync(SyncMode.bidirectional);
    try {
      await fixture.waitUntilUpload(firstSync);
      final firstUpload = fixture.transport.uploadedArchive(0);
      expect(
        HistorySyncResource().loadRemote(firstUpload)!.map((item) => item.id),
        [_sourceId],
      );

      // The production entry used by both late controller detail replies and
      // live-room canonical-ID migration runs after the upload snapshot exists.
      await fixture.follows.updateFollowInfo(
        _sourceId,
        'fixture-target',
        'b',
        _detail('b'),
      );
      fixture.expectMigrated();
      fixture.expectLocalCounter(_targetId, total: 100, pending: 100);

      fixture.transport.releaseFirstUpload();
      await firstSync;
      await fixture.settleWrites();
      fixture.expectMigrated();
      fixture.expectLocalCounter(_targetId, total: 100, pending: 100);
      expect(fixture.history.curLiveRoomHistory!.id, _targetId);
      expect(fixture.clock.running, isTrue);

      // Same boundary as the WebDAV controller: completion stores the time at
      // which this sync began, so a target created during upload is still new.
      await fixture.storage.setValue(
        LocalStorageService.kWebDAVLastRecoverTime,
        startedAt,
      );
      fixture.clock.advance(3);
      await fixture.waitForCounters(_targetId, total: 103, pending: 103);
      // The original player's owner ID must still stop its migrated session.
      await fixture.history.stop(expectedRoomId: _sourceId);
      await fixture.settleWrites();
      expect(fixture.clock.running, isFalse);

      await fixture.executor.sync(SyncMode.bidirectional);
      await fixture.settleWrites();
      fixture.expectMigrated();
      fixture.expectLocalCounter(_targetId, total: 103, pending: 0);
      fixture.expectRemoteCounter(_targetId, total: 103);
      final remote = fixture.transport.remoteArchive;
      expect(
        HistorySyncResource()
            .loadRemote(remote)!
            .singleWhere((item) => item.id == _sourceId)
            .deleted,
        isTrue,
      );
      expect(
        FollowSyncResource()
            .loadRemote(remote)!
            .follows
            .singleWhere((item) => item.id == _sourceId)
            .deleted,
        isTrue,
      );
      expect(fixture.transport.uploads, hasLength(2));
    } finally {
      fixture.transport.releaseFirstUpload();
      await firstSync;
    }
  });

  test('真实计时事件在上传确认前后各增加时长，第二次同步只得到105秒', () async {
    final fixture = await _Fixture.create(
      localTotal: 100,
      localPending: 10,
      remoteTotal: 90,
    );
    addTearDown(fixture.close);
    await fixture.history.start(fixture.database.getHistory(_sourceId)!);

    final firstSync = fixture.executor.sync(SyncMode.bidirectional);
    try {
      await fixture.waitUntilUpload(firstSync);
      fixture.clock.advance(3);
      // Real HistoryService timer -> EventBus -> real updateFollowHistory.
      // No manual call or override substitutes for the listener under test.
      await fixture.waitForCounters(_sourceId, total: 103, pending: 13);

      fixture.transport.releaseFirstUpload();
      await firstSync;
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 103, pending: 3);
      expect(fixture.history.curLiveRoomHistory!.duration.inSeconds, 103);
      expect(fixture.history.curLiveRoomHistory!.syncDuration, 3);
      fixture.expectRemoteCounter(_sourceId, total: 100);

      fixture.clock.advance(2);
      await fixture.history.stop(expectedRoomId: _sourceId);
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 105, pending: 5);

      await fixture.executor.sync(SyncMode.bidirectional);
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 105, pending: 0);
      fixture.expectRemoteCounter(_sourceId, total: 105);
      expect(fixture.database.getHistory(_sourceId)!.deleted, isFalse);
      expect(fixture.transport.uploads, hasLength(2));
    } finally {
      fixture.transport.releaseFirstUpload();
      await firstSync;
    }
  });

  test('同一批 Follow/History 快照之间的 Timer 不拆分两个模型的增量边界', () async {
    final fixture = await _Fixture.create(
      localTotal: 100,
      localPending: 10,
      remoteTotal: 90,
    );
    addTearDown(fixture.close);
    await fixture.history.start(fixture.database.getHistory(_sourceId)!);
    final gated = _GatedFollowResource();
    fixture.executor.setResourcesForTesting([gated, HistorySyncResource()]);
    final firstSync = fixture.executor.sync(SyncMode.bidirectional);
    try {
      await Future.any<void>([gated.loaded.future, firstSync])
          .timeout(_phaseTimeout);
      expect(gated.loaded.isCompleted, isTrue);
      fixture.clock.advance(3);
      // HistoryService 的真实周期为 10 ms；让至少一个 Timer 回调在两次
      // loadLocal 之间到期。会话锁应把它排在整批快照之后。
      await Future<void>.delayed(const Duration(milliseconds: 40));
      fixture.expectLocalCounter(_sourceId, total: 100, pending: 10);
      gated.release.complete();
      await fixture.waitUntilUpload(firstSync);
      final uploaded = fixture.transport.uploadedArchive(0);
      expect(
        FollowSyncResource()
            .loadRemote(uploaded)!
            .follows
            .single
            .watchDurationSec,
        100,
      );
      expect(
        HistorySyncResource().loadRemote(uploaded)!.single.duration.inSeconds,
        100,
      );

      fixture.transport.releaseFirstUpload();
      await firstSync;
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 103, pending: 3);
      fixture.clock.advance(2);
      await fixture.history.stop(expectedRoomId: _sourceId);
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 105, pending: 5);
      await fixture.executor.sync(SyncMode.bidirectional);
      await fixture.settleWrites();
      fixture.expectLocalCounter(_sourceId, total: 105, pending: 0);
      fixture.expectRemoteCounter(_sourceId, total: 105);
    } finally {
      if (!gated.release.isCompleted) gated.release.complete();
      fixture.transport.releaseFirstUpload();
      await firstSync;
    }
  });
}

class _Fixture {
  _Fixture({
    required this.directory,
    required this.database,
    required this.history,
    required this.follows,
    required this.storage,
    required this.clock,
    required this.transport,
    required this.executor,
  });

  final Directory directory;
  final DBService database;
  final HistoryService history;
  final FollowService follows;
  final _MemoryStorage storage;
  final _Clock clock;
  final _MemoryWebDAV transport;
  final SyncExecutor executor;

  static Future<_Fixture> create({
    required int localTotal,
    required int localPending,
    required int remoteTotal,
  }) async {
    Get.testMode = true;
    final directory = await Directory.systemTemp.createTemp('webdav_session_');
    Hive.init(directory.path);
    final database = Get.put(DBService());
    await database.init();
    final storage = _MemoryStorage();
    Get.put<LocalStorageService>(storage);
    Get.put<AppSettingsController>(_MemorySettings());
    final source = _follow(total: localTotal, pending: localPending);
    final sourceHistory = _history(total: localTotal, pending: localPending);
    final tag = FollowUserTag(id: 'a', tag: '常看', userId: [_sourceId]);
    await database.followBox.put(_sourceId, source);
    await database.historyBox.put(_sourceId, sourceHistory);
    await database.tagBox.put(tag.id, tag);

    final clock = _Clock();
    final history = Get.put(
      HistoryService(
        clock: clock,
        saveInterval: const Duration(milliseconds: 10),
      ),
    );
    // Do not subclass FollowService: onInit and updateFollowHistory are real.
    final follows = Get.put(FollowService());
    await Future<void>.delayed(Duration.zero);
    expect(follows.subscription, isNotNull);
    expect(follows.updateTimer, isNull);
    final listController = Get.put(FollowUserController());
    listController.updateTagList();
    listController.setFilterMode(follows.followTagList.single);

    final archive = Archive();
    FollowSyncResource().saveRemote(
      archive,
      FollowBundle(
        follows: [_follow(total: remoteTotal, pending: 0)],
        tags: [
          tag.copyWith(userId: [_sourceId]),
        ],
      ),
    );
    HistorySyncResource().saveRemote(
      archive,
      [_history(total: remoteTotal, pending: 0)],
    );
    final transport = _MemoryWebDAV(ZipEncoder().encode(archive));
    final executor =
        SyncExecutor.forTesting(
          recovery: transport.recovery,
          backup: transport.backup,
        )..replaceResourcesForTesting(
          isSyncBlockWord: false,
          isSyncAccount: false,
          isSyncSetting: false,
        );
    return _Fixture(
      directory: directory,
      database: database,
      history: history,
      follows: follows,
      storage: storage,
      clock: clock,
      transport: transport,
      executor: executor,
    );
  }

  Future<void> waitUntilUpload(Future<void> sync) async {
    // Observe an early executor failure instead of waiting only on a never
    // reached transport callback. Also attaches an error observer immediately.
    await Future.any<void>([transport.firstUploadStarted.future, sync])
        .timeout(_phaseTimeout);
    expect(transport.firstUploadStarted.isCompleted, isTrue);
  }

  Future<void> waitForCounters(
    String id, {
    required int total,
    required int pending,
  }) async {
    bool matches() {
      final savedHistory = database.historyBox.get(id);
      final follow = database.followBox.get(id);
      return savedHistory?.duration.inSeconds == total &&
          savedHistory?.syncDuration == pending &&
          follow?.watchDurationSec == total &&
          follow?.syncDuration == pending;
    }

    final completed = Completer<void>();
    void check(BoxEvent _) {
      if (!completed.isCompleted && matches()) completed.complete();
    }

    final subscriptions = [
      database.historyBox.watch(key: id).listen(check),
      database.followBox.watch(key: id).listen(check),
    ];
    try {
      if (matches()) completed.complete();
      await completed.future.timeout(_phaseTimeout);
      await settleWrites();
    } finally {
      await Future.wait(subscriptions.map((item) => item.cancel()));
    }
  }

  Future<void> settleWrites() async {
    await history.flushPending();
    // StreamController.broadcast delivers the real History event in a later
    // microtask; then the DB barrier drains the listener's serialized write.
    await Future<void>.delayed(Duration.zero);
    await database.synchronizedWrite(() async {});
  }

  void expectLocalCounter(
    String id, {
    required int total,
    required int pending,
  }) {
    final savedHistory = database.getHistory(id)!;
    final follow = database.followBox.get(id)!;
    expect(savedHistory.duration.inSeconds, total);
    expect(savedHistory.syncDuration, pending);
    expect(follow.watchDurationSec, total);
    expect(follow.syncDuration, pending);
    expect(follow.deleted, isFalse);
    final list = Get.find<FollowUserController>();
    final visible = list.list.singleWhere((item) => item.id == id);
    expect(visible.watchDurationSec, total);
    expect(visible.syncDuration, pending);
    expect(list.filterMode.value.tag, '常看');
    expect(list.filterMode.value.userId, [id]);
  }

  void expectRemoteCounter(String id, {required int total}) {
    final archive = transport.remoteArchive;
    final savedHistory = HistorySyncResource()
        .loadRemote(archive)!
        .singleWhere((item) => item.id == id);
    final follow = FollowSyncResource()
        .loadRemote(archive)!
        .follows
        .singleWhere((item) => item.id == id);
    expect(savedHistory.duration.inSeconds, total);
    expect(savedHistory.syncDuration, 0);
    expect(follow.watchDurationSec, total);
    expect(follow.syncDuration, 0);
    expect(savedHistory.deleted, isFalse);
    expect(follow.deleted, isFalse);
  }

  void expectMigrated() {
    expect(database.followBox.get(_sourceId)!.deleted, isTrue);
    expect(database.historyBox.get(_sourceId)!.deleted, isTrue);
    expect(database.getHistory(_sourceId), isNull);
    expect(database.getFollowList().map((item) => item.id), [_targetId]);
    expect(database.getFollowTag('常看')!.userId, [_targetId]);
    expect(database.followBox.get(_targetId)!.userName, '更新后的主播');
    expect(database.followBox.get(_targetId)!.remark, '保留备注');
    expect(database.getHistory(_targetId)!.userName, '更新后的主播');
  }

  Future<void> close() async {
    transport.releaseFirstUpload();
    await history.stop();
    await settleWrites();
    Get.find<FollowUserController>().onDelete();
    await follows.subscription?.cancel();
    follows.onDelete();
    history.onDelete();
    // Get.reset only clears registrations in Get 4.7.3. Explicit lifecycle
    // disposal removes the real observer; drain onClose's stop before Hive.
    await history.flushPending();
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  }
}

class _MemoryWebDAV {
  _MemoryWebDAV(List<int> initial) : _remote = Uint8List.fromList(initial);
  Uint8List _remote;
  final uploads = <Uint8List>[];
  final firstUploadStarted = Completer<void>();
  final _releaseFirstUpload = Completer<void>();

  Future<List<int>> recovery() async => Uint8List.fromList(_remote);

  Future<bool> backup(Uint8List bytes) async {
    final snapshot = Uint8List.fromList(bytes);
    uploads.add(snapshot);
    if (uploads.length == 1) {
      firstUploadStarted.complete();
      await _releaseFirstUpload.future;
    }
    _remote = snapshot;
    return true;
  }

  void releaseFirstUpload() {
    if (!_releaseFirstUpload.isCompleted) _releaseFirstUpload.complete();
  }

  Archive get remoteArchive => ZipDecoder().decodeBytes(_remote);
  Archive uploadedArchive(int index) =>
      ZipDecoder().decodeBytes(uploads[index]);
}

class _MemoryStorage extends LocalStorageService {
  final _values = <dynamic, dynamic>{};
  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      _values.containsKey(key) ? _values[key] as T : defaultValue;
  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    _values[key] = value;
  }
}

class _MemorySettings extends AppSettingsController {
  _MemorySettings() {
    autoUpdateFollowEnable.value = false;
    followSnapshotEnable.value = false;
    hideOfflineFollow.value = false;
    siteSort.assignAll(['fixture-source', 'fixture-target']);
  }
  @override
  void onInit() {}
}

class _Clock implements HistorySessionClock {
  Duration value = Duration.zero;
  bool running = false;
  void advance(int seconds) {
    if (running) value += Duration(seconds: seconds);
  }

  @override
  Duration get elapsed => value;
  @override
  void start() => running = true;
  @override
  void stop() => running = false;
  @override
  void reset() => value = Duration.zero;
}

FollowUser _follow({required int total, required int pending}) => FollowUser(
  id: _sourceId,
  roomId: 'a',
  siteId: 'fixture-source',
  userName: '原主播',
  face: 'old-avatar',
  addTime: DateTime.utc(2025, 1, 1),
  watchDuration: Duration(seconds: total).toHMSString(),
  watchDurationSec: total,
  syncDuration: pending,
  tag: '常看',
  remark: '保留备注',
);

History _history({required int total, required int pending}) => History(
  id: _sourceId,
  roomId: 'a',
  siteId: 'fixture-source',
  userName: '原主播',
  face: 'old-avatar',
  updateTime: DateTime.utc(2025, 1, 1),
  watchDuration: Duration(seconds: total).toHMSString(),
  syncDuration: pending,
);

LiveRoomDetail _detail(String roomId) => LiveRoomDetail(
  roomId: roomId,
  userName: '更新后的主播',
  userAvatar: 'new-avatar',
  title: '测试直播',
  cover: '',
  online: 1,
  status: true,
  url: 'https://example.invalid/$roomId',
);

// Only pause the result of the production reader; no substitute merge, data,
// timer or event handler is used in this regression.
class _GatedFollowResource extends FollowSyncResource {
  final loaded = Completer<void>();
  final release = Completer<void>();

  @override
  Future<FollowBundle> loadLocal() async {
    final snapshot = await super.loadLocal();
    if (!loaded.isCompleted) {
      loaded.complete();
      await release.future;
    }
    return snapshot;
  }
}
