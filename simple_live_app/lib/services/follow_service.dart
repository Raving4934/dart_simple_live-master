import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:fractional_indexing_dart/fractional_indexing_dart.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart' show Box;
import 'package:pinyin/pinyin.dart';
import 'package:pool/pool.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils/async_single_flight.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/app/utils/dynamic_sort.dart';
import 'package:simple_live_app/app/utils/string_normalizer.dart';
import 'package:simple_live_app/models/db/follow_snapshot.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:synchronized/synchronized.dart';

Future<bool> saveFollowJsonExport({
  required FilePickerPlatform filePicker,
  required String jsonText,
  required DateTime now,
}) async {
  final fileName = 'SimpleLive_${now.millisecondsSinceEpoch ~/ 1000}.json';
  final bytes = Uint8List.fromList(utf8.encode(jsonText));
  final savedUri = await filePicker.saveFile(
    dialogTitle: '导出关注列表',
    fileName: fileName,
    bytes: bytes,
    mimeType: 'application/json',
    darwinOptions: const DarwinOptions(saveExtensions: ['json']),
    windowsOptions: const WindowsOptions(saveExtensions: ['json']),
    linuxOptions: const LinuxOptions(saveExtensions: ['json']),
  );
  return savedUri != null;
}

Future<String> readFollowJsonImport(PlatformFile file) async {
  return utf8.decode(await file.readAsBytes());
}

class FollowService extends GetxService with WidgetsBindingObserver {
  StreamSubscription<dynamic>? subscription;

  static FollowService get instance => Get.find<FollowService>();

  final StreamController _updatedListController = StreamController.broadcast();

  Stream get updatedListStream => _updatedListController.stream;

  /// 关注用户列表
  RxList<FollowUser> followList = RxList<FollowUser>();

  /// 直播中的用户列表
  RxList<FollowUser> liveList = RxList<FollowUser>();

  /// 未直播的用户列表
  RxList<FollowUser> notLiveList = RxList<FollowUser>();

  /// 用户自定义的tag
  RxList<FollowUserTag> followTagList = RxList<FollowUserTag>();

  /// 当前tag的用户列表
  RxList<FollowUser> curTagFollowList = RxList<FollowUser>();

  /// 线程安全
  final _lock = Lock();

  /// 已经更新状态的数量
  var updatedCount = 0;

  /// 是否正在更新
  var updating = false.obs;

  Timer? updateTimer;
  final AsyncSingleFlight<void> _statusUpdateFlight = AsyncSingleFlight<void>();
  bool _isForeground = true;
  DateTime? _lastStatusUpdate;

  int _totalToUpdate = 0;

  int _refreshCycle = 0;

  bool _snap = false;

  @override
  Future<void> onInit() async {
    WidgetsBinding.instance.addObserver(this);
    subscription = EventBus.instance.listen(Constant.kUpdateFollow, (data) {
      if (data is History) {
        updateFollowHistory(data);
      } else {
        loadData(updateStatus: false);
      }
    });
    await initFollowList();
    initTimer();
    super.onInit();
  }

  /// 标签结构修改只使用锁内当前成员，界面的旧引用不能带回迁出 ID。
  Future<void> editFollowTag(
    String id, {
    String? name,
    int? position,
    bool remove = false,
  }) {
    final db = DBService.instance;
    return db.synchronizedWrite(() async {
      final current = db.tagBox.get(id);
      if (current == null || current.tag == '全部') return;
      final others = db.tagBox.values.where((tag) => tag.id != id).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      if (name != null &&
          name != current.tag &&
          others.any((tag) => tag.tag == name)) {
        throw StateError('标签名重复，修改失败');
      }
      var nextId = id;
      if (position != null) {
        final index = position.clamp(0, others.length);
        nextId = FractionalIndexing.generateKeyBetween(
          index > 0 ? others[index - 1].id : null,
          index < others.length ? others[index].id : null,
        );
      }
      final next = remove
          ? null
          : current.copyWith(
              id: nextId,
              tag: name,
              userId: [...current.userId],
            );
      final follows = name == null && !remove
          ? <FollowUser>[]
          : db
                .getFollowList()
                .where((follow) => follow.tag == current.tag)
                .toList();
      final changed = follows
          .map((follow) => follow.copy()..tag = next?.tag ?? '全部')
          .toList();
      try {
        await db.followBox.putAll({
          for (final follow in changed) follow.id: follow,
        });
        if (next != null) await db.tagBox.put(next.id, next);
        if (next?.id != id) await db.tagBox.delete(id);
      } catch (error, stack) {
        await _rollback(error, stack, [
          _restore(db.tagBox, id, current),
          if (next != null && next.id != id) _restore(db.tagBox, next.id, null),
          for (final follow in follows)
            _restore(db.followBox, follow.id, follow),
        ]);
      }
      await loadData(updateStatus: false);
    });
  }

  Future<void> addFollowUserTag(String tag) async {
    // 判断待添加tag是否已存在，存在则return
    if (followTagList.any((item) => item.tag == tag)) {
      SmartDialog.showToast("标签名重复，修改失败");
      return;
    }
    await DBService.instance.addFollowTag(tag);
    await loadData(updateStatus: false);
  }

  /// 获取包含“全部”的标签选项列表
  List<FollowUserTag> getTagOptionsWithAll() {
    return [FollowUserTag(id: '0', tag: '全部', userId: []), ...followTagList];
  }

  Future<FollowUser?> setFollowTag(FollowUser item, FollowUserTag targetTag) =>
      _editFollow(item.id, (follow) {
        final current = DBService.instance.tagBox.get(targetTag.id);
        if (current == null && targetTag.tag != '全部') {
          throw StateError('标签已变更，请重新选择');
        }
        follow.tag = current?.tag ?? '全部';
      });

  Future<FollowUser?> updateRemark(String id, String remark) =>
      _editFollow(id, (follow) => follow.remark = remark);

  void filterDataByTag(FollowUserTag tag) {
    final current = followTagList.firstWhereOrNull((item) => item.id == tag.id);
    final follows = {for (final follow in followList) follow.id: follow};
    curTagFollowList.assignAll(
      (current?.userId ?? const <String>[])
          .map((id) => follows[id])
          .whereType<FollowUser>(),
    );
    listSortByMethod(
      curTagFollowList,
      AppSettingsController.instance.followSortMethod.value,
    );
  }

  String _romanName(FollowUser follow) => PinyinHelper.getShortPinyin(
    (follow.remark?.isNotEmpty ?? false) ? follow.remark! : follow.userName,
  ).normalize();

  Future<void> _restore<E>(Box<E> box, String key, E? value) =>
      Future<void>.sync(
        () => value == null ? box.delete(key) : box.put(key, value),
      );

  Future<Never> _rollback(
    Object error,
    StackTrace stack,
    List<Future<void>> restores,
  ) async {
    try {
      await Future.wait(restores);
    } catch (restoreError, restoreStack) {
      Log.e('恢复关注写入失败: $restoreError', restoreStack);
    }
    Error.throwWithStackTrace(error, stack);
  }

  /// 资料页编辑和计时增量只修补锁内最新记录，不能把旧快照当成重新关注。
  Future<FollowUser?> _editFollow(String id, void Function(FollowUser) edit) {
    final db = DBService.instance;
    return db.synchronizedWrite(() async {
      final source = db.followBox.get(id);
      if (source == null || source.deleted) return null;
      final next = source.copy();
      edit(next);
      next.romanName = _romanName(next);
      final tags = source.tag == next.tag && !next.deleted
          ? <FollowUserTag>[]
          : db.tagBox.values
                .where((tag) => tag.tag == source.tag || tag.tag == next.tag)
                .toList();
      try {
        await db.followBox.put(id, next);
        if (tags.isNotEmpty) {
          await db.tagBox.putAll({
            for (final tag in tags)
              tag.id: tag.copyWith(
                userId: [
                  ...tag.userId.where((member) => member != id),
                  if (!next.deleted && tag.tag == next.tag) id,
                ],
              ),
          });
        }
      } catch (error, stack) {
        await _rollback(error, stack, [
          _restore(db.followBox, id, source),
          for (final tag in tags) _restore(db.tagBox, tag.id, tag),
        ]);
      }
      await loadData(updateStatus: false);
      return next;
    });
  }

  /// 唯一的资料刷新/身份迁移入口。会话锁在外，数据库普通锁在内。
  Future<FollowUser> updateFollowInfo(
    String sourceId,
    String siteId,
    String roomId,
    LiveRoomDetail detail,
  ) {
    final db = DBService.instance;
    final targetId = '${siteId}_$roomId';
    return HistoryService.instance.commitHistory(
      () => db.synchronizedWrite(() async {
        final source = db.followBox.get(sourceId);
        if (source == null || source.deleted) throw StateError('源主播已取消关注');
        final moving = targetId != sourceId;
        final target = db.followBox.get(targetId);
        if (moving && target != null && !target.deleted) {
          throw StateError('目标主播已关注，无需迁移');
        }
        final now = DateTime.now();
        final oldHistory = db.historyBox.get(sourceId);
        final targetHistory = moving ? db.historyBox.get(targetId) : null;
        final tag = moving ? db.getFollowTag(source.tag) : null;
        final next = source.copy()
          ..id = targetId
          ..siteId = siteId
          ..roomId = roomId
          ..userName = detail.userName
          ..face = detail.userAvatar;
        next.romanName = _romanName(next);
        final sourceHistory =
            db.getHistory(sourceId) ??
            History(
              id: sourceId,
              roomId: source.roomId,
              siteId: source.siteId,
              userName: source.userName,
              face: source.face,
              updateTime: now,
              watchDuration: source.watchDuration,
              syncDuration: source.syncDuration,
            );
        final history = sourceHistory.copyWith(
          id: targetId,
          roomId: roomId,
          siteId: siteId,
          userName: detail.userName,
          face: detail.userAvatar,
        );
        if (moving) {
          // 两种模型是同一份观看时长的投影，不能相加。迁入新身份的
          // 全部源时长都属于目标新增量，包括曾在旧身份同步过的部分。
          final existing = db.getHistory(targetId);
          history.syncDuration =
              history.duration.inSeconds + (existing?.syncDuration ?? 0);
          history.watchDuration =
              (history.duration + (existing?.duration ?? Duration.zero))
                  .toHMSString();
          history.updateTime = now;
          next.watchDuration = history.watchDuration;
          next.watchDurationSec = history.duration.inSeconds;
          next.syncDuration = history.syncDuration;
          next.updateTime = now.millisecondsSinceEpoch;
        }
        final nextTag = tag?.copyWith(
          userId: tag.userId
              .where((id) => id != targetId)
              .map((id) => id == sourceId ? targetId : id)
              .toSet()
              .toList(),
        );
        try {
          await db.followBox.put(targetId, next);
          await db.historyBox.put(targetId, history);
          if (nextTag != null) await db.tagBox.put(nextTag.id, nextTag);
          if (moving) {
            await db.followBox.put(
              sourceId,
              source.copy()
                ..deleted = true
                ..syncDuration = 0
                ..updateTime = now.millisecondsSinceEpoch,
            );
            await db.historyBox.put(
              sourceId,
              sourceHistory.copyWith(
                deleted: true,
                syncDuration: 0,
                updateTime: now,
              ),
            );
          }
        } catch (error, stack) {
          // 每个恢复都尝试，仍向调用方抛出原始提交错误。
          await _rollback(error, stack, [
            _restore(db.followBox, sourceId, source),
            _restore(db.historyBox, sourceId, oldHistory),
            if (moving) _restore(db.followBox, targetId, target),
            if (moving) _restore(db.historyBox, targetId, targetHistory),
            if (tag != null) _restore(db.tagBox, tag.id, tag),
          ]);
        }
        await loadData(updateStatus: false);
        return next;
      }),
      sourceId: sourceId,
      targetId: targetId,
    );
  }

  Future<void> addFollow(FollowUser follow) async {
    final next = follow.copy()
      ..romanName = _romanName(follow)
      ..deleted = false
      ..updateTime = DateTime.now().millisecondsSinceEpoch;
    await DBService.instance.addFollow(next);
    await loadData(updateStatus: false);
  }

  Future<void> removeFollowUser(String id) async {
    await _editFollow(id, (follow) {
      follow.deleted = true;
      follow.updateTime = DateTime.now().millisecondsSinceEpoch;
    });
  }

  Future<void> updateFollowHistory(History history) async {
    await _editFollow(history.id, (follow) {
      follow.syncDuration = history.syncDuration;
      follow.watchDuration = history.watchDuration;
      follow.watchDurationSec = history.duration.inSeconds;
    });
  }

  void initTimer() {
    if (_isForeground &&
        AppSettingsController.instance.autoUpdateFollowEnable.value) {
      updateTimer?.cancel();
      _refreshCycle = 0;
      updateTimer = Timer.periodic(
        Duration(
          minutes:
              AppSettingsController.instance.autoUpdateFollowDuration.value,
        ),
        (timer) async {
          if (_statusUpdateFlight.isRunning) return;
          CoreLog.i("Update Follow Timer - Cycle: $_refreshCycle");
          await loadData(updateStatus: true, cycle: _refreshCycle);
          _refreshCycle = (_refreshCycle + 1) % 2; // 2-cycle rotation
        },
      );
    } else {
      updateTimer?.cancel();
    }
  }

  // 此操作只在初始化时调用一次
  Future<void> initFollowList() async {
    List<FollowUser> list = DBService.instance.getFollowList();

    if (list.isEmpty) {
      updating.value = false;
      followList.assignAll(list);
      liveList.clear();
      notLiveList.clear();
      _updatedListController.add(0);
      return;
    }
    var followSnapshot = AppSettingsController.instance.followSnapshot;
    bool followSnapshotEnable =
        AppSettingsController.instance.followSnapshotEnable.value;
    // whether to recover snapshot depends on expireAt
    if (followSnapshot != null &&
        followSnapshot.expireAt > DateTime.now().microsecondsSinceEpoch &&
        followSnapshotEnable) {
      final snapshotMap = {
        for (var item in followSnapshot.followSnapshotItems) item.id: item,
      };
      for (var item in list) {
        final resItem = snapshotMap[item.id];
        if (resItem != null) {
          item.applySnapshot(resItem);
        }
      }
      _snap = true;
      Log.i(
        "FollowService: follow-snapshot has recovered, expireAt: ${followSnapshot.expireAt}",
      );
    }
    followList.assignAll(list);
    if (_snap) {
      liveListSort();
    }
    followTagList.assignAll(DBService.instance.getFollowTagList());
  }

  Future<void> loadData({bool updateStatus = true, int? cycle}) async {
    if (updateStatus) {
      // snapshot 只跳过第一次网络状态刷新，不能吞掉数据库提交后的发布。
      if (_snap) {
        _snap = false;
        return;
      }
      await startUpdateStatus(cycle: cycle);
    } else {
      followList.assignAll(DBService.instance.getFollowList());
      followTagList.assignAll(DBService.instance.getFollowTagList());
      filterData();
    }
  }

  void multiRoundPriority() {
    final historyList = DBService.instance.getHistories();
    final Map<String, int> historyRankMap = {
      for (var i = 0; i < historyList.length; i++) historyList[i].id: i,
    };
    final int maxRank = historyList.isNotEmpty ? historyList.length : 1;

    Duration maxDuration = const Duration();
    for (var user in followList) {
      final duration = user.watchDuration!.toDuration();
      if (duration > maxDuration) {
        maxDuration = duration;
      }
    }
    final double maxDurationInSeconds = maxDuration.inSeconds > 0
        ? maxDuration.inSeconds.toDouble()
        : 1.0;
    // 简单线性加权组合算法，目前认定观看时长和最近观看时间权重一致
    // 如果用户历史行为序列非常长：可替换为时间衰减 + 观看时长加权
    followList.sort((a, b) {
      // 静态权重
      const double wDuration = 0.5;
      const double wRecency = 0.5;
      // 在线降权，离线增权
      const double wOnline = 0.3;
      const double wOffline = 1 - wOnline;

      // 动态权重
      double normDurationA =
          a.watchDuration!.toDuration().inSeconds.toDouble() /
          maxDurationInSeconds;
      int rankA = historyRankMap[a.id] ?? maxRank;
      double normRecencyA = (maxRank - rankA).toDouble() / maxRank;
      double scoreA =
          ((wDuration * normDurationA) + (wRecency * normRecencyA)) *
          (a.liveStatus.value == 2 ? wOnline : wOffline);

      double normDurationB =
          b.watchDuration!.toDuration().inSeconds.toDouble() /
          maxDurationInSeconds;
      int rankB = historyRankMap[b.id] ?? maxRank;
      double normRecencyB = (maxRank - rankB).toDouble() / maxRank;
      double scoreB =
          ((wDuration * normDurationB) + (wRecency * normRecencyB)) *
          (b.liveStatus.value == 2 ? wOnline : wOffline);

      return scoreB.compareTo(scoreA);
    });
  }

  Future<void> startUpdateStatus({int? cycle}) {
    return _statusUpdateFlight.run(() => _runUpdateStatus(cycle: cycle));
  }

  Future<void> _runUpdateStatus({int? cycle}) async {
    List<FollowUser> usersToUpdate;
    final totalUsers = followList.length;
    final douyinCount = followList.where((x) => x.siteId == 'douyin').length;

    //tips: 噪音用户画像（高风险平台：90%; 多次手刷; 单高关注数>50; 频繁切直播间; 不登录反复高危操作; 移动宽带用户; 反复关注取消; 多ip切换; 特殊地区风控; 多端在线请求; 黑号）
    if (cycle != null && (totalUsers > 100 || douyinCount > 50)) {
      // 简单28
      final topNCount = (totalUsers * 0.2).round(); // Top 20%
      final bottomNCount = (totalUsers * 0.2).round(); // Bottom 20%
      final middlePartEndIndex = totalUsers - bottomNCount;
      multiRoundPriority();
      final topNUsers = followList.sublist(0, topNCount);
      final middleUsers = followList.sublist(topNCount, middlePartEndIndex);
      if (cycle == 0) {
        usersToUpdate = topNUsers;
        CoreLog.i(
          "Update Follow: Cycle 0, updating top ${usersToUpdate.length}/$totalUsers users.",
        );
      } else {
        usersToUpdate = [...topNUsers, ...middleUsers];
        CoreLog.i(
          "Update Follow: Cycle 1, updating top+middle ${usersToUpdate.length}/$totalUsers users.",
        );
      }
    } else {
      usersToUpdate = List.from(followList);
      if (cycle != null) {
        CoreLog.i(
          "Update Follow: List <= 100, updating all ${usersToUpdate.length} users.",
        );
      }
    }
    _totalToUpdate = usersToUpdate.length;
    updatedCount = 0;
    updating.value = true;

    if (_totalToUpdate == 0) {
      filterData();
      updating.value = false;
      _lastStatusUpdate = DateTime.now();
      return;
    }

    var threadCount =
        AppSettingsController.instance.updateFollowThreadCount.value;

    final pool = Pool(threadCount);
    try {
      final tasks = <Future<void>>[];
      for (var user in usersToUpdate) {
        tasks.add(pool.withResource(() => updateLiveInformation(user)));
      }
      await Future.wait(tasks);

      filterData();
      _lastStatusUpdate = DateTime.now();

      // frequency of snapshot-saving and expireAt calculation depend on user-setting: auto-update
      final minutes =
          AppSettingsController.instance.autoUpdateFollowDuration.value;
      final expireAt = DateTime.now()
          .add(Duration(minutes: minutes))
          .microsecondsSinceEpoch;
      AppSettingsController.instance.setFollowSnapshot(
        FollowSnapshot(
          expireAt: expireAt,
          followSnapshotItems: followList.map((e) => e.toSnapshot()).toList(),
        ),
      );
      Log.i(
        "FollowService: follow-snapshot has saved, time: ${DateTime.now()}",
      );
    } finally {
      await pool.close();
      updating.value = false;
    }
  }

  Future updateLiveInformation(FollowUser item) async {
    try {
      var site = Sites.allSites[item.siteId]!;
      LiveRoomDetail detail = await site.liveSite.getRoomDetail(
        roomId: item.roomId,
      );
      item.liveStatus.value = detail.status ? 2 : 1;
      item.cover.value = detail.status ? detail.cover : "";
      item.title.value = detail.title;
      item.online.value = detail.online;
    } catch (e) {
      Log.logPrint(e);
    } finally {
      await _lock.synchronized(() {
        updatedCount++;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isForeground == foreground) return;

    _isForeground = foreground;
    if (!foreground) {
      updateTimer?.cancel();
      updateTimer = null;
      return;
    }

    initTimer();
    if (!AppSettingsController.instance.autoUpdateFollowEnable.value) return;
    final interval = Duration(
      minutes: AppSettingsController.instance.autoUpdateFollowDuration.value,
    );
    final stale =
        _lastStatusUpdate == null ||
        DateTime.now().difference(_lastStatusUpdate!) >= interval;
    if (stale) {
      unawaited(loadData(updateStatus: true, cycle: _refreshCycle));
    }
  }

  void filterData() {
    liveListSort();
    _updatedListController.add(0);
  }

  void liveListSort() {
    listSortByMethod(
      followList,
      AppSettingsController.instance.followSortMethod.value,
    );
    liveList.assignAll(followList.where((x) => x.liveStatus.value == 2));
    notLiveList.assignAll(followList.where((x) => x.liveStatus.value == 1));
  }

  void listSortByMethod(List<FollowUser> list, SortMethod sortMethod) {
    var liveCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.liveStatus.value, // Rx<int>
      ascending: false,
    );
    var watchDurationCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.watchDuration?.toDuration() ?? Duration.zero,
      ascending: false,
    );
    var siteIdCondition = SortCondition<FollowUser>(
      valueGetter: (item) {
        final order = AppSettingsController.instance.siteSort;
        // 返回索引作为 Comparable
        return order.indexOf(item.siteId);
      },
    );
    var recentlyCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.addTime,
      ascending: false,
    );
    var userNameASCCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.romanName ?? "",
      ascending: true,
    );
    var userNameDESCCondition = SortCondition<FollowUser>(
      valueGetter: (item) => item.romanName ?? "",
      ascending: false,
    );
    switch (sortMethod) {
      case SortMethod.watchDuration:
        list.dynamicSort([liveCondition, watchDurationCondition]);
      case SortMethod.siteId:
        list.dynamicSort([liveCondition, siteIdCondition]);
      case SortMethod.recently:
        list.dynamicSort([liveCondition, recentlyCondition]);
      case SortMethod.userNameASC:
        list.dynamicSort([liveCondition, userNameASCCondition]);
      case SortMethod.userNameDESC:
        list.dynamicSort([liveCondition, userNameDESCCondition]);
    }
  }

  Future<void> exportFile() async {
    if (followList.isEmpty) {
      SmartDialog.showToast("列表为空");
      return;
    }

    try {
      final saved = await saveFollowJsonExport(
        filePicker: FilePickerPlatform.instance,
        jsonText: generateJson(),
        now: DateTime.now(),
      );
      if (!saved) {
        return;
      }
      SmartDialog.showToast("已导出关注列表");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("导出失败：$e");
    }
  }

  Future<void> inputFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) {
        return;
      }
      await inputJson(await readFollowJsonImport(file));
      SmartDialog.showToast("导入成功");
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("导入失败:$e");
    } finally {
      loadData();
    }
  }

  void exportText() {
    if (followList.isEmpty) {
      SmartDialog.showToast("列表为空");
      return;
    }
    var content = generateJson();
    showDialog(
      context: Get.context!,
      barrierColor: Colors.black54,
      animationStyle: AppStyle.dialogAnimationStyle,
      builder: (context) => AlertDialog(
        title: const Text("导出为文本"),
        content: TextField(
          controller: TextEditingController(text: content),
          decoration: const InputDecoration(border: OutlineInputBorder()),
          minLines: 5,
          maxLines: 8,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
            },
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () {
              Utils.copyToClipboard(content);
              Get.back();
            },
            child: const Text("复制"),
          ),
        ],
      ),
    );
  }

  void inputText() async {
    final TextEditingController textController = TextEditingController();
    await showDialog(
      context: Get.context!,
      barrierColor: Colors.black54,
      animationStyle: AppStyle.dialogAnimationStyle,
      builder: (context) => AlertDialog(
        title: const Text("从文本导入"),
        content: TextField(
          controller: textController,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: "请输入内容",
          ),
          minLines: 5,
          maxLines: 8,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
            },
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () async {
              var content = await Utils.getClipboard();
              if (content != null) {
                textController.text = content;
              }
            },
            child: const Text("粘贴"),
          ),
          TextButton(
            onPressed: () async {
              if (textController.text.isEmpty) {
                SmartDialog.showToast("内容为空");
                return;
              }
              try {
                await inputJson(textController.text);
                SmartDialog.showToast("导入成功");
                Get.back();
                loadData();
              } catch (e) {
                SmartDialog.showToast("导入失败，请检查内容是否正确");
              }
            },
            child: const Text("导入"),
          ),
        ],
      ),
    );
  }

  String generateJson() {
    var data = followList
        .map(
          (item) => {
            "siteId": item.siteId,
            "id": item.id,
            "roomId": item.roomId,
            "userName": item.userName,
            "face": item.face,
            "watchDuration": item.watchDuration,
            "addTime": item.addTime.toString(),
            "remark": item.remark,
            "romanName": item.romanName,
            "tag": item.tag,
          },
        )
        .toList();
    return jsonEncode(data);
  }

  Future inputJson(String content) async {
    var data = jsonDecode(content);

    for (var item in data) {
      var follow = FollowUser.fromJson(item);
      await DBService.instance.addFollow(follow);
    }

    await followUserAllDataCheck();
  }

  /// 依据当前关注资料校对派生拼音及标签索引，避免校对旧快照复活已迁出的 ID。
  Future<void> followUserAllDataCheck() {
    final db = DBService.instance;
    return db.synchronizedWrite(() async {
      final follows = db
          .getFollowList()
          .map((follow) => follow.copy())
          .toList();
      for (final follow in follows) {
        follow.romanName = _romanName(follow);
        await db.followBox.put(follow.id, follow);
      }
      final tags = FollowUserTag.rebuild(follows, db.getFollowTagList());
      await db.tagBox.clear();
      await db.tagBox.putAll({for (final tag in tags) tag.id: tag});
      await loadData(updateStatus: false);
    });
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    updateTimer?.cancel();
    subscription?.cancel();
    _updatedListController.close();
    super.onClose();
  }
}
