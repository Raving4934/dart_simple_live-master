import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';

class HistorySyncResource implements IncrementalSyncResource<List<History>> {
  @override
  String get fileName => "SimpleLive_histories.json";

  @override
  Future<List<History>> loadLocal() {
    final db = DBService.instance;
    return db.synchronizedWrite(
      () => db.getAllHistories().map((item) => item.copyWith()).toList(),
    );
  }

  @override
  List<History>? loadRemote(Archive archive) {
    final file = archive.findFile(fileName);
    if (file == null) return null;
    final jsonData = jsonDecode(utf8.decode(file.content));
    return (jsonData['data'] as List).map((e) => History.fromJson(e)).toList();
  }

  @override
  Future<void> saveLocal(List<History> data) async {
    await DBService.instance.replaceHistories({
      for (final item in data) item.id: item,
    });
  }

  @override
  Future<void> acknowledgeUpload(
    List<History> original,
    List<History> uploaded,
  ) {
    final db = DBService.instance;
    final base = {for (final item in original) item.id: item};
    return db.synchronizedWrite(() async {
      final writes = <String, History>{};
      for (final item in uploaded) {
        final before = base[item.id];
        final current = db.historyBox.get(item.id);
        if (before == null) {
          if (current == null) writes[item.id] = item.copyWith();
          continue;
        }
        // 上传期间的物理删除、迁出或重新观看拥有当前身份，不能被旧快照恢复。
        if (current == null ||
            current.deleted != before.deleted ||
            (current.deleted && current.updateTime != before.updateTime)) {
          continue;
        }
        if (current.deleted || item.deleted) {
          writes[item.id] = current.updateTime.isAfter(item.updateTime)
              ? current.copyWith()
              : item.copyWith();
          continue;
        }
        final changedInfo =
            current.userName != before.userName ||
            current.face != before.face ||
            current.roomId != before.roomId ||
            current.siteId != before.siteId;
        final delta = current.duration.inSeconds - before.duration.inSeconds;
        final next = (changedInfo ? current : item).copyWith(
          syncDuration: max(0, current.syncDuration - before.syncDuration),
          updateTime: current.updateTime.isAfter(item.updateTime)
              ? current.updateTime
              : item.updateTime,
        );
        next.watchDuration = delta == 0
            ? item.watchDuration
            : Duration(seconds: item.duration.inSeconds + delta).toHMSString();
        writes[item.id] = next;
      }
      if (writes.isNotEmpty) await db.historyBox.putAll(writes);
    });
  }

  @override
  void saveRemote(Archive archive, List<History> data) {
    final bytes = utf8.encode(
      jsonEncode({'data': data.map((e) => e.toJson()).toList()}),
    );
    archive.addFile(ArchiveFile(fileName, bytes.length, bytes));
  }

  @override
  List<History> prepareInitialUpload(List<History> local) {
    return local
        .map((item) => item.copyWith(syncDuration: 0))
        .toList(growable: false);
  }

  @override
  List<History> merge(List<History> local, List<History> remote) {
    final map = {for (final item in local) item.id: item};

    for (final remoteItem in remote) {
      final localItem = map[remoteItem.id];

      // 本地没有，直接使用远端
      if (localItem == null) {
        map[remoteItem.id] = remoteItem;
        continue;
      }

      final comparison = localItem.updateTime.compareTo(remoteItem.updateTime);
      final latest =
          comparison > 0 ||
              (comparison == 0 && (!remoteItem.deleted || localItem.deleted))
          ? localItem
          : remoteItem;
      if (localItem.deleted || remoteItem.deleted) {
        // 新观看可替代旧墓碑，但不能把已迁出的旧累计值再相加。
        map[remoteItem.id] = latest.copyWith(syncDuration: 0);
        continue;
      }

      final remoteSeconds =
          remoteItem.watchDuration?.toDuration().inSeconds ?? 0;
      final localSeconds = localItem.watchDuration?.toDuration().inSeconds ?? 0;
      // 总量已一致时不重复叠加残留增量，兼容旧格式 00:03:00 和 0:03:00。
      map[remoteItem.id] = latest.copyWith(
        watchDuration: localSeconds == remoteSeconds
            ? latest.watchDuration
            : Duration(seconds: remoteSeconds + localItem.syncDuration)
                  .toHMSString(),
        syncDuration: 0,
      );
    }

    final result = map.values
        .map((item) => item.copyWith(syncDuration: 0))
        .toList();
    result.sort((a, b) => b.updateTime.compareTo(a.updateTime));
    return result;
  }
}
