import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class MigrationService {
  /// 逐文件迁往 Application Support；失败交由启动页处理，避免打开空盒子。
  static Future<void> migrateData() async {
    if (Platform.isAndroid || Platform.isIOS) return;
    final oldDir = await getApplicationDocumentsDirectory();
    final newDir = await getApplicationSupportDirectory();
    await newDir.create(recursive: true);
    const boxes = {
      'followuser': 'followuser',
      'history': 'history',
      'hostiry': 'history', // 兼容旧版本的拼写错误。
      'followusertag': 'followusertag',
      'localstorage': 'localstorage',
      'danmushield': 'danmushield',
    };
    for (final box in boxes.entries) {
      final source = File(p.join(oldDir.path, '${box.key}.hive'));
      final target = File(p.join(newDir.path, '${box.value}.hive'));
      // 已有目标优先；目录相同时也不删除同路径的文件及锁。
      if (!await source.exists() || await target.exists()) continue;
      final staging = File('${target.path}.migrating');
      try {
        await source.copy(staging.path);
        await staging.rename(target.path);
        await source.delete();
        final lock = File(p.join(oldDir.path, '${box.key}.lock'));
        if (await lock.exists()) {
          await lock.delete();
        }
      } finally {
        if (await staging.exists()) {
          await staging.delete();
        }
      }
    }
  }

  /// 数据迁移根据版本：from 1.7.8
  static Future<void> migrateDataByVersion() async {
    int curAppVer = Utils.parseVersion(Utils.packageInfo.version);
    int curDBVer = LocalStorageService.instance
        .getValue(LocalStorageService.kHiveDbVer, 10708);
    Log.i("curDBVer: $curDBVer, curAppVer: $curAppVer");
    if (curDBVer <= 10708) {
      await Future.wait<void>([
        LocalStorageService.instance.settingsBox
            .delete(LocalStorageService.kWebDAVLastUploadTime),
        LocalStorageService.instance.settingsBox
            .delete(LocalStorageService.kWebDAVLastRecoverTime),
      ]);
    }
    // follow_user 添加 tag属性
    // 从followUserTag 读取 标签
    if (curDBVer <= 10709) {
      List tagList = DBService.instance.tagBox.values.toList();
      List<FollowUser> followList =
          DBService.instance.followBox.values.toList();
      for (int i = 0; i < followList.length; i++) {
        for (FollowUserTag tag in tagList) {
          if (tag.userId.contains(followList[i].id)) {
            followList[i].tag = tag.tag;
            await DBService.instance.addFollow(followList[i]);
            break;
          }
        }
      }
    }
    // sortkey-romanName
    if (curDBVer <= 10805) {
      await FollowService.instance.followUserAllDataCheck();
    }

    // migrate follow.watchDuration -> follow.watchDurationSec
    // easy to calculate
    // delete this attribute after v10810, I think
    if (curDBVer <= 10807) {
      var followList = DBService.instance.followBox.values.toList();
      for (FollowUser follow in followList) {
        follow.watchDurationSec =
            (follow.watchDuration ?? '00:00:00').toDuration().inSeconds;
        await DBService.instance.addFollow(follow);
      }
    }
    await LocalStorageService.instance.settingsBox
        .put(LocalStorageService.kHiveDbVer, curAppVer);
  }
}
