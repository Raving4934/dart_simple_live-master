import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_sync_time.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class FollowBundle {
  final List<FollowUser> follows;
  final List<FollowUserTag> tags;

  FollowBundle({List<FollowUser>? follows, List<FollowUserTag>? tags})
    : follows = follows ?? [],
      tags = tags ?? [];
}

class FollowSyncResource implements IncrementalSyncResource<FollowBundle> {
  @override
  String get fileName => "SimpleLive_follows.json";

  String get tagFileName => "SimpleLive_Tags.json";

  @override
  Future<FollowBundle> loadLocal() {
    final db = DBService.instance;
    return db.synchronizedWrite(
      () => FollowBundle(
        follows: db.getAllFollowList().map((item) => item.copy()).toList(),
        tags: db
            .getFollowTagList()
            .map((tag) => tag.copyWith(userId: List<String>.of(tag.userId)))
            .toList(),
      ),
    );
  }

  @override
  FollowBundle? loadRemote(Archive archive) {
    final followFile = archive.findFile(fileName);
    final tagFile = archive.findFile(tagFileName);
    if (followFile == null || tagFile == null) return null;

    final followJsonData = jsonDecode(utf8.decode(followFile.content));
    var followRemoteList = (followJsonData['data'] as List)
        .map((e) => FollowUser.fromJson(e))
        .toList();
    final tagJsonData = jsonDecode(utf8.decode(tagFile.content));
    var tagRemoteList = (tagJsonData['data'] as List)
        .map((e) => FollowUserTag.fromJson(e))
        .toList();
    return FollowBundle(follows: followRemoteList, tags: tagRemoteList);
  }

  @override
  Future<void> saveLocal(FollowBundle data) async {
    await DBService.instance.replaceFollowBundle(
      follows: {for (final item in data.follows) item.id: item},
      tags: {for (final tag in data.tags) tag.id: tag},
    );
    EventBus.instance.emit(Constant.kUpdateFollow, 0);
  }

  @override
  Future<void> acknowledgeUpload(
    FollowBundle original,
    FollowBundle uploaded,
  ) async {
    final db = DBService.instance;
    final base = {for (final item in original.follows) item.id: item};
    final sent = {for (final item in uploaded.follows) item.id: item};
    await db.synchronizedWrite(() async {
      final writes = <String, FollowUser>{};
      final removals = <String>[];
      for (final id in {...base.keys, ...sent.keys}) {
        final before = base[id];
        final item = sent[id];
        final current = db.followBox.get(id);
        if (before == null) {
          if (current == null && item != null) writes[id] = item.copy();
          continue;
        }
        if (current == null ||
            current.deleted != before.deleted ||
            current.stateTimeMillis != before.stateTimeMillis) {
          continue;
        }
        if (item == null) {
          // 远端缺失推导的删除仅适用于仍与读取时一致的本地记录。
          if (mapEquals(current.toJson(), before.toJson())) removals.add(id);
          continue;
        }
        if (current.deleted || item.deleted) {
          writes[id] = item.copy();
          continue;
        }
        final next = current.copy();
        final delta =
            (current.watchDuration ?? '00:00:00').toDuration().inSeconds -
            (before.watchDuration ?? '00:00:00').toDuration().inSeconds;
        next.watchDurationSec =
            (item.watchDuration ?? '00:00:00').toDuration().inSeconds + delta;
        next.watchDuration = delta == 0
            ? item.watchDuration
            : Duration(seconds: next.watchDurationSec).toHMSString();
        next.syncDuration = max(0, current.syncDuration - before.syncDuration);
        writes[id] = next;
      }
      if (writes.isNotEmpty) await db.followBox.putAll(writes);
      if (removals.isNotEmpty) await db.followBox.deleteAll(removals);
      final tags = FollowUserTag.rebuild(
        db.getAllFollowList(),
        db.getFollowTagList(),
      );
      final tagIds = tags.map((tag) => tag.id).toSet();
      await db.tagBox.putAll({for (final tag in tags) tag.id: tag});
      await db.tagBox.deleteAll(
        db.tagBox.keys.where((key) => !tagIds.contains(key)).toList(),
      );
    });
    EventBus.instance.emit(Constant.kUpdateFollow, 0);
  }

  @override
  void saveRemote(Archive archive, FollowBundle data) {
    final followBytes = utf8.encode(
      jsonEncode({'data': data.follows.map((e) => e.toJson()).toList()}),
    );

    archive.addFile(ArchiveFile(fileName, followBytes.length, followBytes));

    final tagBytes = utf8.encode(
      jsonEncode({'data': data.tags.map((e) => e.toJson()).toList()}),
    );

    archive.addFile(ArchiveFile(tagFileName, tagBytes.length, tagBytes));
  }

  @override
  FollowBundle prepareInitialUpload(FollowBundle local) {
    return FollowBundle(
      follows: local.follows
          .map((item) => item.copy()..syncDuration = 0)
          .toList(growable: false),
      tags: List<FollowUserTag>.of(local.tags),
    );
  }

  @override
  FollowBundle merge(FollowBundle local, FollowBundle remote) {
    final lastRecovery = LocalStorageService.instance.getValue(
      LocalStorageService.kWebDAVLastRecoverTime,
      0,
    );
    final result = <FollowUser>[];
    final localMap = {for (final item in local.follows) item.id: item};
    final remoteMap = {for (final item in remote.follows) item.id: item};
    for (final id in {...localMap.keys, ...remoteMap.keys}) {
      final local = localMap[id];
      final remote = remoteMap[id];
      if (local == null || remote == null) {
        final item = local ?? remote!;
        if (item.deleted || item.followTimeMillis > lastRecovery) {
          result.add(item);
        }
        continue;
      }
      final state = resolveFollowState(local, remote);
      if (state != null) {
        result.add(state);
        continue;
      }
      final merged = local.copy();
      final remoteSeconds = (remote.watchDuration ?? "00:00:00")
          .toDuration()
          .inSeconds;
      final localSeconds = (local.watchDuration ?? "00:00:00")
          .toDuration()
          .inSeconds;
      // 远端已收到而本地清零失败时，总量相同，不能再次叠加待同步增量。
      merged.watchDurationSec = localSeconds == remoteSeconds
          ? remoteSeconds
          : remoteSeconds + local.syncDuration;
      merged.watchDuration = Duration(seconds: merged.watchDurationSec)
          .toHMSString();
      result.add(merged);
    }
    final follows = result
        .map((item) => item.copy()..syncDuration = 0)
        .toList();
    return FollowBundle(
      follows: follows,
      tags: FollowUserTag.rebuild(follows, local.tags),
    );
  }
}
