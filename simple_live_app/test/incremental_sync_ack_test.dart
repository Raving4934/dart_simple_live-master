// Draft destination: simple_live_app/test/incremental_sync_ack_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DBService db;
  final follows = FollowSyncResource();
  final histories = HistorySyncResource();

  setUpAll(Hive.registerAdapters);
  setUp(() async {
    Get.testMode = true;
    directory = await Directory.systemTemp.createTemp('incremental_ack_');
    Hive.init(directory.path);
    db = Get.put(DBService());
    await db.init();
    await db.followBox.put('a', _follow('a'));
    await db.historyBox.put('a', _history('a'));
    await db.tagBox.put('m', FollowUserTag(id: 'm', tag: '常看', userId: ['a']));
  });
  tearDown(() async {
    Get.reset();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('快照隔离 Hive 别名；确认仅消费已上传增量并保留当前资料和 Rx', () async {
    final originalFollow = await follows.loadLocal();
    final originalHistory = await histories.loadLocal();
    final uploadedFollow = follows.prepareInitialUpload(originalFollow);
    final uploadedHistory = histories.prepareInitialUpload(originalHistory);
    final currentFollow = db.followBox.get('a')!
      ..remark = '上传期间编辑'
      ..userName = '新主播'
      ..watchDuration = '0:01:43'
      ..watchDurationSec = 103
      ..syncDuration = 13;
    currentFollow.title.value = '当前直播标题';
    final currentHistory = db.historyBox.get('a')!
      ..userName = '新主播'
      ..face = '新头像'
      ..watchDuration = '0:01:43'
      ..syncDuration = 13;
    db.tagBox.get('m')!.userId.add('temporary');
    expect(originalFollow.tags.single.userId, ['a']);
    expect(originalFollow.follows.single.remark, '旧备注');
    expect(originalFollow.follows.single.title.value, '');
    expect(originalFollow.follows.single.syncDuration, 10);
    expect(originalHistory.single.userName, '原主播');
    expect(originalHistory.single.duration.inSeconds, 100);
    expect(originalHistory.single.syncDuration, 10);
    await db.addFollow(currentFollow);
    await db.addOrUpdateHistory(currentHistory);

    await follows.acknowledgeUpload(originalFollow, uploadedFollow);
    await histories.acknowledgeUpload(originalHistory, uploadedHistory);

    final follow = db.followBox.get('a')!;
    final history = db.historyBox.get('a')!;
    expect(follow.watchDurationSec, 103);
    expect(follow.syncDuration, 3);
    expect(follow.remark, '上传期间编辑');
    expect(follow.userName, '新主播');
    expect(follow.title.value, '当前直播标题');
    expect(history.duration.inSeconds, 103);
    expect(history.syncDuration, 3);
    expect(history.userName, '新主播');
    expect(history.face, '新头像');
    expect(originalFollow.follows.single.syncDuration, 10);
    expect(originalHistory.single.syncDuration, 10);
  });

  test('上传确认保留当前物理删除和新增身份，显式恢复仍精确替换', () async {
    final originalFollow = await follows.loadLocal();
    final originalHistory = await histories.loadLocal();
    final uploadedFollow = follows.prepareInitialUpload(originalFollow);
    final uploadedHistory = histories.prepareInitialUpload(originalHistory);
    await db.synchronizedWrite(() async {
      await db.followBox.delete('a');
      await db.historyBox.delete('a');
      await db.followBox.put('b', _follow('b', total: 70, pending: 70));
      await db.historyBox.put('b', _history('b', total: 70, pending: 70));
    });

    await follows.acknowledgeUpload(originalFollow, uploadedFollow);
    await histories.acknowledgeUpload(originalHistory, uploadedHistory);
    expect(db.followBox.containsKey('a'), isFalse);
    expect(db.historyBox.containsKey('a'), isFalse);
    expect(db.followBox.get('b')!.syncDuration, 70);
    expect(db.historyBox.get('b')!.syncDuration, 70);
    expect(db.getFollowTagList().single.userId, ['b']);

    await follows.saveLocal(uploadedFollow);
    await histories.saveLocal(uploadedHistory);
    expect(db.followBox.keys.toList(), ['a']);
    expect(db.historyBox.keys.toList(), ['a']);
    expect(db.getFollowTagList().single.userId, ['a']);
  });

  test('本地只增加观看时长时保留合并后的远端新资料，并追加上传期间三秒', () async {
    final original = await histories.loadLocal();
    final remote = _history('a', total: 90, pending: 0)
      ..userName = '远端新资料'
      ..updateTime = DateTime(2026, 12, 14, 1);
    final uploaded = histories.merge(original, [remote]);
    await db.addOrUpdateHistory(
      db.historyBox
          .get('a')!
          .copyWith(
            watchDuration: '0:01:43',
            syncDuration: 13,
            updateTime: DateTime(2026, 12, 14, 2),
          ),
    );
    await histories.acknowledgeUpload(original, uploaded);
    final acknowledged = db.historyBox.get('a')!;
    expect(acknowledged.userName, '远端新资料');
    expect(acknowledged.updateTime, DateTime(2026, 12, 14, 2));
    expect(acknowledged.duration.inSeconds, 103);
    expect(acknowledged.syncDuration, 3);
  });
}

FollowUser _follow(String id, {int total = 100, int pending = 10}) =>
    FollowUser(
      id: id,
      roomId: id,
      siteId: 'test',
      userName: '原主播',
      face: '原头像',
      addTime: DateTime(2026, 12, 14),
      tag: '常看',
      remark: '旧备注',
      watchDuration: Duration(seconds: total).toHMSString(),
      watchDurationSec: total,
      syncDuration: pending,
    );

History _history(String id, {int total = 100, int pending = 10}) => History(
  id: id,
  roomId: id,
  siteId: 'test',
  userName: '原主播',
  face: '原头像',
  updateTime: DateTime(2026, 12, 14),
  watchDuration: Duration(seconds: total).toHMSString(),
  syncDuration: pending,
);
