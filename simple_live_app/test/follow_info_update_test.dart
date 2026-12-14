// Test services skip application lifecycle timers.
// ignore_for_file: must_call_super
import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_snapshot.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'support/smart_dialog_host.dart';

const sourceId = 'profile-source_a';
const targetId = 'profile-target_b';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DBService database;
  late _FollowService service;

  setUpAll(Hive.registerAdapters);
  setUp(() async {
    Get.testMode = true;
    directory = await Directory.systemTemp.createTemp('follow_profile_test_');
    Hive.init(directory.path);
    database = Get.put(DBService());
    await database.init();
    service = Get.put<FollowService>(_FollowService()) as _FollowService;
    Get.put(HistoryService());
    Get.put<LocalStorageService>(_Storage());
    Get.put<AppSettingsController>(_Settings());
  });
  tearDown(() async {
    await HistoryService.instance.stop();
    if (Get.isRegistered<FollowUserController>()) {
      Get.find<FollowUserController>().onDelete();
    }
    if (Get.isRegistered<FollowInfoController>()) {
      Get.find<FollowInfoController>().onDelete();
    }
    service.onDelete();
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<FollowUser> seed({bool sourceHistory = true}) async {
    final source = _follow();
    await database.followBox.put(source.id, source);
    service.followList.assignAll([source]);
    final first = FollowUserTag(id: 'a', tag: '前面', userId: ['unrelated-a']);
    final tag = FollowUserTag(
      id: 'm',
      tag: '常看',
      userId: ['before', sourceId, 'after'],
    );
    final last = FollowUserTag(id: 'z', tag: '后面', userId: ['unrelated-z']);
    await database.tagBox.putAll({first.id: first, tag.id: tag, last.id: last});
    service.followTagList.assignAll([first, tag, last]);
    if (sourceHistory) {
      await database.historyBox.put(sourceId, _history(sourceId));
    }
    return source;
  }

  test('同 ID 刷新保留全部持久字段和四个 Rx，实际重开 Box 后仍完整', () async {
    final source = await seed();
    final before = source.toJson();
    final oldHistory = database.historyBox.get(sourceId)!.toJson();
    final writes = <_Write>[];
    _traceBoxes(database, (write) async => writes.add(write));

    final updated = await service.updateFollowInfo(
      sourceId,
      'profile-source',
      'a',
      _detail('a'),
    );
    expect(updated.toJson(), {
      ...before,
      'userName': '新主播',
      'face': 'new-avatar',
      'romanName': 'bz',
    });
    expect(source.userName, '原主播');
    expect(source.remark, '备注');
    expect(_snapshot(updated), _snapshot(source));
    expect(writes.where((write) => write.box == 'tag'), isEmpty);
    expect(writes.where((write) => write.operation == 'delete'), isEmpty);
    expect(service.notifications, 1);
    expect(database.historyBox.get(sourceId)!.toJson(), {
      ...oldHistory,
      'userName': '新主播',
      'face': 'new-avatar',
    });

    await database.flush();
    await Hive.close();
    await database.init();
    expect(database.followBox.get(sourceId)!.toJson(), updated.toJson());
    expect(database.historyBox.get(sourceId)!.toJson(), {
      ...oldHistory,
      'userName': '新主播',
      'face': 'new-avatar',
    });
    expect(database.tagBox.get('m')!.userId, ['before', sourceId, 'after']);
  });

  test('可空旧字段不因复制而被默认值吞掉', () async {
    final source = await seed();
    source.watchDuration = null;
    source.remark = null;
    source.romanName = null;
    await database.addFollow(source);
    final next = await service.updateFollowInfo(
      sourceId,
      'profile-source',
      'a',
      _detail('a'),
    );
    expect(next.watchDuration, isNull);
    expect(next.remark, isNull);
    expect(source.romanName, isNull);
    expect(next.romanName, 'xzb');
  });

  test('换 ID 先写目标后退役源，标签原位替换一次且不改变标签排序', () async {
    final source = await seed();
    final before = source.toJson();
    final oldHistory = database.historyBox.get(sourceId)!.toJson();
    final trace = <_Write>[];
    _traceBoxes(database, (write) async => trace.add(write));
    final next = await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );

    expect(next.toJson(), {
      ...before,
      'id': targetId,
      'siteId': 'profile-target',
      'roomId': 'b',
      'userName': '新主播',
      'face': 'new-avatar',
      'romanName': 'bz',
      'watchDuration': '0:03:00',
      'watchDurationSec': 180,
      'syncDuration': 180,
      'updateTime': next.updateTime,
    });
    expect(_snapshot(next), _snapshot(source));
    expect(database.followBox.get(sourceId)!.deleted, isTrue);
    expect(database.followBox.get(sourceId)!.updateTime, greaterThan(0));
    expect(database.followBox.get(sourceId)!.remark, '备注');
    expect(database.historyBox.get(sourceId)!.deleted, isTrue);
    expect(database.historyBox.get(sourceId)!.syncDuration, 0);
    expect(database.historyBox.get(targetId)!.toJson(), {
      ...oldHistory,
      'id': targetId,
      'siteId': 'profile-target',
      'roomId': 'b',
      'userName': '新主播',
      'face': 'new-avatar',
      'watchDuration': '0:03:00',
      'syncDuration': 180,
      'updateTime': database.historyBox.get(targetId)!.updateTime.toString(),
    });
    expect(database.tagBox.get('m')!.userId, ['before', targetId, 'after']);
    expect(service.followTagList.map((tag) => tag.id), ['a', 'm', 'z']);
    expect(service.followList.map((follow) => follow.id), [targetId]);
    expect(
      trace.map((write) => '${write.box}:${write.operation}:${write.key}'),
      [
        'follow:put:$targetId',
        'history:put:$targetId',
        'tag:put:m',
        'follow:put:$sourceId',
        'history:put:$sourceId',
      ],
    );
    expect(service.notifications, 1);
  });

  test('目标仅有独立 History 时相加一次，不再把 source Follow 与 History 相加', () async {
    await seed();
    await database.historyBox.put(
      targetId,
      _history(targetId, seconds: 30, pending: 4),
    );
    final next = await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );
    expect(
      next.watchDuration,
      '0:03:30',
    ); // source History 180 + target 30; not + Follow 120.
    expect(next.watchDurationSec, 210);
    expect(next.syncDuration, 184); // source全部180 + target待同步4。
    expect(database.historyBox.get(targetId)!.watchDuration, '0:03:30');
    expect(database.historyBox.get(targetId)!.syncDuration, 184);
    final after = _state(database);
    await expectLater(
      service.updateFollowInfo(sourceId, 'profile-target', 'b', _detail('b')),
      throwsA(isA<StateError>()),
    );
    expect(_state(database), after);
    await service.updateFollowInfo(
      targetId,
      'profile-target',
      'b',
      _detail('b'),
    );
    expect(database.historyBox.get(targetId)!.watchDuration, '0:03:30');
    expect(database.historyBox.get(targetId)!.syncDuration, 184);
  });

  test('源没有 History 时只用该 Follow 的观看量兜底', () async {
    await seed(sourceHistory: false);
    await database.historyBox.put(
      targetId,
      _history(targetId, seconds: 30, pending: 4),
    );
    final next = await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );
    expect(next.watchDuration, '0:02:30');
    expect(next.syncDuration, 124);
  });

  for (final conflict in [
    'cancelled-source',
    'missing-source',
    'active-target',
  ]) {
    test('锁内拒绝 $conflict，三 Box 与内存保持原样', () async {
      final source = await seed();
      if (conflict == 'cancelled-source') {
        source.deleted = true;
        await database.addFollow(source);
      } else if (conflict == 'missing-source') {
        await database.followBox.delete(sourceId);
      } else {
        await database.followBox.put(targetId, _follow(id: targetId));
      }
      final before = _state(database);
      await expectLater(
        service.updateFollowInfo(sourceId, 'profile-target', 'b', _detail('b')),
        throwsA(isA<StateError>()),
      );
      expect(_state(database), before);
      expect(service.notifications, 0);
    });
  }

  for (var failedWrite = 1; failedWrite <= 5; failedWrite++) {
    test('第 $failedWrite 个写点失败，恢复各 Box 原对象且保留原错误', () async {
      final source = await seed();
      final target = _follow(id: targetId)
        ..deleted = true
        ..updateTime = 999;
      await database.followBox.put(targetId, target);
      await database.historyBox.put(
        targetId,
        _history(targetId, seconds: 30, pending: 4),
      );
      final before = _state(database);
      final failure = StateError('write-$failedWrite');
      var attempt = 0;
      _traceBoxes(database, (write) async {
        if (++attempt == failedWrite) throw failure;
      });
      await expectLater(
        service.updateFollowInfo(sourceId, 'profile-target', 'b', _detail('b')),
        throwsA(same(failure)),
      );
      expect(_state(database), before);
      expect(service.followList.single, same(source));
      expect(source.deleted, isFalse);
      expect(service.followTagList.map((tag) => tag.id), ['a', 'm', 'z']);
      expect(service.followTagList[1].userId, ['before', sourceId, 'after']);
      expect(service.notifications, 0);
    });
  }

  test('一个补偿也失败时，后续补偿仍尝试且调用方仍收到第一次写错误', () async {
    await seed();
    final failure = StateError('original-write');
    final compensationFailure = StateError('compensation-write');
    final writes = <_Write>[];
    _traceBoxes(database, (write) async {
      writes.add(write);
      if (writes.length == 5) throw failure;
      if (writes.length == 7) throw compensationFailure;
    });
    await expectLater(
      service.updateFollowInfo(sourceId, 'profile-target', 'b', _detail('b')),
      throwsA(same(failure)),
    );
    expect(writes, hasLength(10));
    expect(writes.skip(5).map((write) => '${write.box}:${write.key}'), [
      'follow:$sourceId',
      'history:$sourceId',
      'follow:$targetId',
      'history:$targetId',
      'tag:m',
    ]);
    expect(service.notifications, 0);
  });

  test('addFollow 与导入校对都从备注派生拼音，不能再使用旧 romanName', () async {
    final follow = _follow()
      ..remark = '上海'
      ..romanName = 'old-stale-value';
    await service.addFollow(follow);
    expect(database.followBox.get(sourceId)!.romanName, 'sh');
    follow.remark = '北京';
    await database.addFollow(follow);
    await service.followUserAllDataCheck();
    expect(database.followBox.get(sourceId)!.romanName, 'bj');
  });

  testWidgets('详情延迟返回前的备注、计时和 Rx 编辑在刷新时保留', (tester) async {
    await pumpSmartDialogHost(tester);
    await tester.runAsync(() async {
      final source = await seed();
      final site = _PendingSite();
      Sites.allSites['profile-source'] = Site(
        id: 'profile-source',
        name: '测试平台',
        logo: '',
        iconData: Icons.live_tv,
        liveSite: site,
      );
      final controller = Get.put(
        FollowInfoController()..followUser.value = source,
      );
      final loading = controller.refreshData();
      source.remark = '北京';
      source.syncDuration = 77;
      source.watchDurationSec = 540;
      source.watchDuration = '00:09:00';
      source.title.value = '期间更新的标题';
      await database.addFollow(source);
      site.detail.complete(_detail('a'));
      await loading;
      expect(controller.followUser.value!.remark, '北京');
      expect(controller.followUser.value!.syncDuration, 77);
      expect(controller.followUser.value!.watchDurationSec, 540);
      expect(controller.followUser.value!.title.value, '期间更新的标题');
      expect(controller.pageLoadding.value, isFalse);
      Sites.allSites.remove('profile-source');
    });
    await dismissSmartDialogToasts(tester);
  });

  for (final edit in ['remark', 'tag', 'history', 'unfollow']) {
    test('迁移持锁期间排队的 $edit 编辑不能提前改 alias 或复活源', () async {
      final source = await seed();
      final controller = FollowInfoController()..followUser.value = source;
      addTearDown(controller.onDelete.call);
      final entered = Completer<void>();
      final release = Completer<void>();
      var held = false;
      _traceBoxes(database, (write) async {
        if (!held && write.box == 'follow' && write.key == targetId) {
          held = true;
          entered.complete();
          await release.future;
        }
      });
      final migrating = service.updateFollowInfo(
        sourceId,
        'profile-target',
        'b',
        _detail('b'),
      );
      await entered.future;
      final Future<void> editing;
      if (edit == 'remark') {
        editing = controller.updateRemark('北京');
      } else if (edit == 'tag') {
        editing = service
            .setFollowTag(source, service.followTagList.last)
            .then<void>((_) {});
      } else if (edit == 'history') {
        editing = service.updateFollowHistory(
          _history(sourceId, seconds: 300, pending: 88),
        );
      } else {
        editing = service.removeFollowUser(sourceId);
      }
      final outcome = editing.then<Object?>(
        (_) => null,
        onError: (Object error) => error,
      );
      final alias = source.toJson();
      release.complete();
      await migrating;
      await outcome; // Rejection or safe no-op is acceptable for a retired source.
      expect(alias['remark'], '备注');
      expect(alias['tag'], '常看');
      expect(alias['watchDuration'], '00:02:00');
      expect(database.followBox.get(sourceId)!.deleted, isTrue);
      expect(service.followList.any((item) => item.id == sourceId), isFalse);
    });
  }
  test('真实关注列表持旧标签引用时，更新事件不能回写并覆盖迁入成员', () async {
    await seed();
    service.emitUpdates = true;
    final controller = Get.put(FollowUserController());
    controller.updateTagList();
    final oldTag = service.followTagList[1];
    controller.setFilterMode(oldTag);
    await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );
    await Future<void>.delayed(Duration.zero);
    await database.synchronizedWrite(() async {});
    expect(controller.filterMode.value, same(service.followTagList[1]));
    expect(controller.list.map((follow) => follow.id), [targetId]);
    expect(oldTag.userId, ['before', sourceId, 'after']);
    await database.flush();
    await Hive.close();
    await database.init();
    expect(database.tagBox.get('m')!.userId, ['before', targetId, 'after']);
  });

  test('24 条混合更新经过两资源同步、重开 Box 和重复调用后计数与标签顺序完整', () async {
    final sources = <FollowUser>[];
    final remoteFollows = <FollowUser>[];
    final remoteHistories = <History>[];
    final expectedTotals = <String, int>{};
    final expectedPending = <String, int>{};
    final targetFor = <String, String>{};
    for (var index = 0; index < 24; index++) {
      final id = 'batch_s$index';
      final total = 100 + index;
      final pending = index + 1;
      final source = _follow(id: id)
        ..siteId = 'batch'
        ..roomId = 's$index'
        ..tag = '组${index % 3}'
        ..watchDuration = Duration(seconds: total).toHMSString()
        ..watchDurationSec = total
        ..syncDuration = pending;
      final history = History(
        id: id,
        roomId: source.roomId,
        siteId: 'batch',
        userName: source.userName,
        face: source.face,
        updateTime: DateTime.utc(2025, 1, 1),
        watchDuration: source.watchDuration,
        syncDuration: pending,
      );
      await database.followBox.put(id, source);
      await database.historyBox.put(id, history);
      sources.add(source);
      remoteFollows.add(
        source.copy()
          ..watchDuration = Duration(seconds: total - pending).toHMSString()
          ..watchDurationSec = total - pending
          ..syncDuration = 0,
      );
      remoteHistories.add(
        history.copyWith(
          watchDuration: Duration(seconds: total - pending).toHMSString(),
          syncDuration: 0,
        ),
      );
      final target = index.isOdd ? 'batch_t$index' : id;
      targetFor[id] = target;
      final collision = index % 4 == 1;
      expectedTotals[target] = total + (collision ? 30 : 0);
      expectedPending[target] = index.isEven
          ? pending
          : total + (collision ? 4 : 0);
      if (collision) {
        final existing = history.copyWith(
          id: target,
          roomId: 't$index',
          watchDuration: '0:00:30',
          syncDuration: 4,
        );
        await database.historyBox.put(target, existing);
        remoteHistories.add(
          existing.copyWith(watchDuration: '0:00:26', syncDuration: 0),
        );
        remoteFollows.add(
          source.copy()
            ..id = target
            ..roomId = 't$index'
            ..watchDuration = '0:00:26'
            ..watchDurationSec = 26
            ..syncDuration = 0,
        );
      }
    }
    final tags = [
      for (var group = 0; group < 3; group++)
        FollowUserTag(
          id: 'tag-$group',
          tag: '组$group',
          userId: [
            for (final source in sources)
              if (source.tag == '组$group') source.id,
          ],
        ),
    ];
    await database.tagBox.putAll({for (final tag in tags) tag.id: tag});
    service.followList.assignAll(sources);
    service.followTagList.assignAll(tags);
    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      final target = targetFor[source.id]!;
      final room = index.isOdd ? 't$index' : 's$index';
      await service.updateFollowInfo(source.id, 'batch', room, _detail(room));
      if (index.isOdd) {
        await expectLater(
          service.updateFollowInfo(source.id, 'batch', room, _detail(room)),
          throwsA(isA<StateError>()),
        );
      }
      await service.updateFollowInfo(target, 'batch', room, _detail(room));
      final updated = database.followBox.get(target)!;
      expect(updated.watchDurationSec, expectedTotals[target]);
      expect(updated.syncDuration, expectedPending[target]);
      expect(updated.remark, source.remark);
      expect(updated.addTime, source.addTime);
    }
    final expectedMembers = [
      for (final tag in tags) [for (final id in tag.userId) targetFor[id]!],
    ];
    await database.flush();
    await Hive.close();
    await database.init();
    expect(database.getFollowList(), hasLength(24));
    expect(database.getAllFollowList(), hasLength(36));
    expect(database.getHistories(), hasLength(24));
    expect(database.getAllHistories(), hasLength(36));
    expect(
      database.getFollowTagList().map((tag) => tag.userId),
      expectedMembers,
    );

    final follows = FollowSyncResource();
    final histories = HistorySyncResource();
    final archive = Archive();
    follows.saveRemote(
      archive,
      follows.merge(
        await follows.loadLocal(),
        FollowBundle(follows: remoteFollows, tags: tags),
      ),
    );
    histories.saveRemote(
      archive,
      histories.merge(await histories.loadLocal(), remoteHistories),
    );
    final uploadedFollows = follows.loadRemote(archive)!;
    final uploadedHistories = histories.loadRemote(archive)!;
    await follows.saveLocal(uploadedFollows);
    await histories.saveLocal(uploadedHistories);
    // 相同已上传快照再次合并，不能再次累计迁入的全部源时长。
    await follows.saveLocal(
      follows.merge(await follows.loadLocal(), uploadedFollows),
    );
    await histories.saveLocal(
      histories.merge(await histories.loadLocal(), uploadedHistories),
    );
    await database.flush();
    await Hive.close();
    await database.init();
    expect(database.getFollowList(), hasLength(24));
    expect(database.getAllFollowList(), hasLength(36));
    expect(database.getHistories(), hasLength(24));
    expect(database.getAllHistories(), hasLength(36));
    expect(database.getFollowTagList().map((tag) => tag.tag), [
      '组0',
      '组1',
      '组2',
    ]);
    expect(
      database.getFollowTagList().map((tag) => tag.userId),
      expectedMembers,
    );
    for (final entry in expectedTotals.entries) {
      expect(database.followBox.get(entry.key)!.watchDurationSec, entry.value);
      expect(database.followBox.get(entry.key)!.syncDuration, 0);
      expect(
        database.historyBox.get(entry.key)!.duration.inSeconds,
        entry.value,
      );
      expect(database.historyBox.get(entry.key)!.syncDuration, 0);
    }
    for (var index = 1; index < 24; index += 2) {
      expect(database.followBox.get('batch_s$index')!.deleted, isTrue);
      expect(database.historyBox.get('batch_s$index')!.deleted, isTrue);
    }
  });

  test('迁入新身份的全部增量上传后，再观看三秒并二次同步只能得到 103 秒', () async {
    final source = await seed();
    source.watchDuration = '0:01:40';
    source.watchDurationSec = 100;
    source.syncDuration = 10;
    await database.followBox.put(sourceId, source);
    final oldHistory = _history(sourceId, seconds: 100, pending: 10);
    await database.historyBox.put(sourceId, oldHistory);
    final oldRemoteFollow = source.copy()..syncDuration = 0;
    await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );
    expect(database.followBox.get(targetId)!.syncDuration, 100);
    expect(database.historyBox.get(targetId)!.syncDuration, 100);
    final follows = FollowSyncResource();
    final histories = HistorySyncResource();
    final uploaded = Archive();
    follows.saveRemote(
      uploaded,
      follows.merge(
        await follows.loadLocal(),
        FollowBundle(follows: [oldRemoteFollow]),
      ),
    );
    histories.saveRemote(
      uploaded,
      histories.merge(await histories.loadLocal(), [oldHistory]),
    );
    await follows.saveLocal(follows.loadRemote(uploaded)!);
    await histories.saveLocal(histories.loadRemote(uploaded)!);
    expect(database.followBox.get(targetId)!.syncDuration, 0);
    expect(database.historyBox.get(targetId)!.syncDuration, 0);

    final clock = _Clock();
    final historyService = HistoryService(clock: clock);
    await historyService.start(database.getHistory(targetId)!);
    clock.advance(3);
    await historyService.stop(expectedRoomId: targetId);
    await service.updateFollowHistory(database.getHistory(targetId)!);
    final secondUpload = Archive();
    follows.saveRemote(
      secondUpload,
      follows.merge(await follows.loadLocal(), follows.loadRemote(uploaded)!),
    );
    histories.saveRemote(
      secondUpload,
      histories.merge(
        await histories.loadLocal(),
        histories.loadRemote(uploaded)!,
      ),
    );
    await follows.saveLocal(follows.loadRemote(secondUpload)!);
    await histories.saveLocal(histories.loadRemote(secondUpload)!);
    await database.flush();
    await Hive.close();
    await database.init();
    expect(database.followBox.get(targetId)!.watchDurationSec, 103);
    expect(database.followBox.get(targetId)!.syncDuration, 0);
    expect(database.getHistory(targetId)!.duration.inSeconds, 103);
    expect(database.getHistory(targetId)!.syncDuration, 0);
    expect(database.followBox.get(sourceId)!.deleted, isTrue);
    expect(database.historyBox.get(sourceId)!.deleted, isTrue);
  });

  testWidgets('重复刷新不抢 loading 归属，失败 finally 恢复后可再次刷新', (tester) async {
    await pumpSmartDialogHost(tester);
    await tester.runAsync(() async {
      final source = await seed();
      var site = _PendingSite();
      void install() => Sites.allSites['profile-source'] = Site(
        id: 'profile-source',
        name: '测试平台',
        logo: '',
        iconData: Icons.live_tv,
        liveSite: site,
      );
      install();
      final controller = Get.put(
        FollowInfoController()..followUser.value = source,
      );
      final first = controller.refreshData();
      await controller.refreshData();
      expect(site.requests, 1);
      expect(controller.pageLoadding.value, isTrue);
      site.detail.completeError(StateError('offline fixture'));
      await first;
      expect(controller.pageLoadding.value, isFalse);
      expect(database.followBox.get(sourceId)!.remark, '备注');
      site = _PendingSite();
      install();
      final retry = controller.refreshData();
      expect(controller.pageLoadding.value, isTrue);
      site.detail.complete(_detail('a'));
      await retry;
      expect(controller.pageLoadding.value, isFalse);
      expect(controller.followUser.value!.userName, '新主播');
      Sites.allSites.remove('profile-source');
    });
    await dismissSmartDialogToasts(tester);
  });
  for (final operation in ['rename', 'remove', 'reorder']) {
    test('持旧标签引用迁移后 $operation 只修改当前组成员，不带回源 ID', () async {
      await seed();
      final tags = [
        for (var index = 0; index < service.followTagList.length; index++)
          service.followTagList[index].copyWith(id: 'a$index'),
      ];
      await database.tagBox.clear();
      await database.tagBox.putAll({for (final tag in tags) tag.id: tag});
      service.followTagList.assignAll(tags);
      final oldTag = tags[1];
      await service.updateFollowInfo(
        sourceId,
        'profile-target',
        'b',
        _detail('b'),
      );
      final history = database.getHistory(targetId)!.toJson();
      final notifications = service.notifications;
      if (operation == 'rename') {
        await service.editFollowTag(oldTag.id, name: '改名后的组');
        expect(database.followBox.get(targetId)!.tag, '改名后的组');
        expect(database.tagBox.get(oldTag.id)!.userId, [
          'before',
          targetId,
          'after',
        ]);
      } else if (operation == 'remove') {
        await service.editFollowTag(oldTag.id, remove: true);
        expect(database.tagBox.get(oldTag.id), isNull);
        expect(database.followBox.get(targetId)!.tag, '全部');
      } else {
        await service.editFollowTag(oldTag.id, position: 0);
        expect(database.tagBox.get(oldTag.id), isNull);
        expect(service.followTagList.map((tag) => tag.tag), ['常看', '前面', '后面']);
        expect(service.followTagList.first.userId, [
          'before',
          targetId,
          'after',
        ]);
      }
      expect(service.notifications, notifications + 1);
      expect(database.followBox.get(sourceId)!.deleted, isTrue);
      expect(database.followBox.get(targetId)!.deleted, isFalse);
      expect(database.getHistory(targetId)!.toJson(), history);
      expect(oldTag.userId, ['before', sourceId, 'after']);
      await database.flush();
      await Hive.close();
      await database.init();
      expect(
        database.getFollowTagList().expand((tag) => tag.userId),
        isNot(contains(sourceId)),
      );
    });
  }

  test('标签改名中途写失败，原关注字段与当前成员一并恢复', () async {
    await seed();
    await service.updateFollowInfo(
      sourceId,
      'profile-target',
      'b',
      _detail('b'),
    );
    final before = _state(database);
    final failure = StateError('tag write failed');
    var writes = 0;
    _traceBoxes(database, (_) async {
      if (++writes == 2) throw failure;
    });
    await expectLater(
      service.editFollowTag('m', name: '新名称'),
      throwsA(same(failure)),
    );
    expect(_state(database), before);
    expect(service.followList.single.tag, '常看');
    expect(service.followTagList[1].userId, ['before', targetId, 'after']);
  });

  test('正常取消关注只写关注墓碑和标签，保留全部历史及待同步时长', () async {
    final source = await seed();
    final history = database.getHistory(sourceId)!.toJson();
    await service.removeFollowUser(sourceId);
    expect(source.deleted, isFalse);
    expect(database.followBox.get(sourceId)!.deleted, isTrue);
    expect(database.tagBox.get('m')!.userId, ['before', 'after']);
    expect(service.followList, isEmpty);
    expect(database.getHistory(sourceId)!.toJson(), history);
    await service.removeFollowUser(sourceId);
    expect(database.getHistory(sourceId)!.toJson(), history);
  });

  test('标签重建后同 ID 已属于别组，真实列表仍优先保持当前组名', () async {
    await seed();
    service.emitUpdates = true;
    final selected = FollowUserTag(id: 'a1', tag: '常看', userId: [sourceId]);
    await database.tagBox.clear();
    await database.tagBox.putAll({
      'a0': FollowUserTag(id: 'a0', tag: '前面', userId: []),
      selected.id: selected,
    });
    await service.loadData(updateStatus: false);
    final controller = Get.put(FollowUserController());
    controller.updateTagList();
    controller.setFilterMode(selected);
    final replaced = [
      FollowUserTag(id: 'a0', tag: '常看', userId: [sourceId]),
      FollowUserTag(id: 'a1', tag: '前面', userId: []),
    ];
    await database.tagBox.clear();
    await database.tagBox.putAll({for (final tag in replaced) tag.id: tag});
    await service.loadData(updateStatus: false);
    await Future<void>.delayed(Duration.zero);
    expect(controller.filterMode.value.tag, '常看');
    expect(controller.filterMode.value.id, 'a0');
    expect(controller.list.map((follow) => follow.id), [sourceId]);
  });
  test('恢复状态快照后，第一次数据库资料提交仍立即发布新对象', () async {
    final source = await seed();
    final settings = AppSettingsController.instance;
    settings.followSnapshotEnable.value = true;
    settings.followSnapshot = FollowSnapshot(
      expireAt: DateTime.now()
          .add(const Duration(days: 1))
          .microsecondsSinceEpoch,
      followSnapshotItems: [source.toSnapshot()],
    );
    await service.initFollowList();
    await service.updateFollowInfo(
      sourceId,
      'profile-source',
      'a',
      _detail('a'),
    );
    expect(service.followList.single.userName, '新主播');
    expect(service.followList.single.face, 'new-avatar');
    expect(service.followList.single.remark, '备注');
    expect(_snapshot(service.followList.single), _snapshot(source));
    expect(service.notifications, 1);
  });
  testWidgets('实际标签管理入口拒绝重名并显示错误，不逃逸异常或误报成功', (tester) async {
    await pumpSmartDialogHost(tester);
    await tester.runAsync(() async {
      await seed();
      final controller = Get.put(FollowAppSettingsController());
      final before = _state(database);
      await controller.updateTagName(service.followTagList[1], '后面');
      expect(_state(database), before);
      expect(service.notifications, 0);
      controller.onDelete();
    });
    await tester.pump();
    expect(find.textContaining('标签名重复'), findsOneWidget);
    expect(find.text('标签名修改成功'), findsNothing);
    expect(tester.takeException(), isNull);
    await dismissSmartDialogToasts(tester);
  });
}

class _FollowService extends FollowService {
  int notifications = 0;
  bool emitUpdates = false;
  @override
  Future<void> onInit() async {}
  @override
  void liveListSort() {}
  @override
  void filterData() {
    notifications++;
    if (emitUpdates) super.filterData();
  }
}

class _PendingSite extends LiveSite {
  final detail = Completer<LiveRoomDetail>();
  int requests = 0;
  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) {
    requests++;
    return detail.future;
  }
}

FollowUser _follow({String id = sourceId}) =>
    FollowUser(
        id: id,
        roomId: id == sourceId ? 'a' : 'b',
        siteId: id == sourceId ? 'profile-source' : 'profile-target',
        userName: '原主播',
        face: 'old-avatar',
        addTime: DateTime.utc(2025, 2, 3),
        watchDuration: '00:02:00',
        tag: '常看',
        remark: '备注',
        romanName: 'stale',
        syncDuration: 7,
        watchDurationSec: 120,
        deleted: false,
        updateTime: 12,
      )
      ..liveStatus.value = 2
      ..cover.value = 'cover'
      ..title.value = 'title'
      ..online.value = 123;

History _history(String id, {int seconds = 180, int pending = 9}) => History(
  id: id,
  roomId: id == sourceId ? 'a' : 'b',
  siteId: id == sourceId ? 'profile-source' : 'profile-target',
  userName: '原主播',
  face: 'old-avatar',
  updateTime: DateTime.utc(2025, 6, 7),
  watchDuration:
      '00:${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
  syncDuration: pending,
);

LiveRoomDetail _detail(String roomId) => LiveRoomDetail(
  roomId: roomId,
  title: '新直播标题',
  cover: '',
  userName: '新主播',
  userAvatar: 'new-avatar',
  online: 999,
  status: true,
  url: 'https://example.invalid/$roomId',
);

List<Object> _snapshot(FollowUser source) => [
  source.liveStatus.value,
  source.cover.value,
  source.title.value,
  source.online.value,
];

Map<String, Object> _state(DBService database) => {
  'follow': {
    for (final item in database.followBox.values) item.id: item.toJson(),
  },
  'history': {
    for (final item in database.historyBox.values) item.id: item.toJson(),
  },
  'tag': {
    for (final item in database.tagBox.values)
      item.id: {
        ...item.toJson(),
        'userId': [...item.userId],
      },
  },
};

class _Write {
  final String box;
  final String operation;
  final dynamic key;
  final Object? value;
  _Write(this.box, this.operation, this.key, [this.value]);
}

void _traceBoxes(
  DBService database,
  Future<void> Function(_Write) beforeWrite,
) {
  database.followBox = _ObservedBox('follow', database.followBox, beforeWrite);
  database.historyBox = _ObservedBox(
    'history',
    database.historyBox,
    beforeWrite,
  );
  database.tagBox = _ObservedBox('tag', database.tagBox, beforeWrite);
}

class _ObservedBox<E> implements Box<E> {
  final String label;
  final Box<E> delegate;
  final Future<void> Function(_Write) beforeWrite;
  _ObservedBox(this.label, this.delegate, this.beforeWrite);
  @override
  E? get(dynamic key, {E? defaultValue}) =>
      delegate.get(key, defaultValue: defaultValue);
  @override
  Iterable<E> get values => delegate.values;
  @override
  Iterable<dynamic> get keys => delegate.keys;
  @override
  Future<void> put(dynamic key, E value) async {
    await beforeWrite(_Write(label, 'put', key, value));
    await delegate.put(key, value);
  }

  @override
  Future<void> putAll(Map<dynamic, E> entries) async {
    await beforeWrite(_Write(label, 'putAll', entries.keys.toList(), entries));
    await delegate.putAll(entries);
  }

  @override
  Future<void> delete(dynamic key) async {
    await beforeWrite(_Write(label, 'delete', key));
    await delegate.delete(key);
  }

  @override
  Future<void> flush() => delegate.flush();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Box call: ${invocation.memberName}');
}

class _Storage extends LocalStorageService {
  int lastRecovery = 0;
  @override
  T getValue<T>(dynamic key, T defaultValue) =>
      key == LocalStorageService.kWebDAVLastRecoverTime
      ? lastRecovery as T
      : defaultValue;
}

class _Settings extends AppSettingsController {
  _Settings() {
    hideOfflineFollow.value = false;
    siteSort.assignAll(['profile-source', 'profile-target', 'batch']);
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
  void reset() => value = Duration.zero;
  @override
  void start() => running = true;
  @override
  void stop() => running = false;
}
