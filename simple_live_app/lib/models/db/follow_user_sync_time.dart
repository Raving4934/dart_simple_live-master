import 'dart:math';

import 'package:simple_live_app/models/db/follow_user.dart';

extension FollowUserSyncTime on FollowUser {
  int get followTimeMillis =>
      max(addTime.millisecondsSinceEpoch, normalizeFollowTimestamp(updateTime));

  int get deletionTimeMillis => normalizeFollowTimestamp(updateTime);

  int get stateTimeMillis => deleted ? deletionTimeMillis : followTimeMillis;
}

/// 两条正常记录由调用方合并数据；涉及墓碑时只保留更新的关系状态。
FollowUser? resolveFollowState(FollowUser current, FollowUser incoming) {
  if (!current.deleted && !incoming.deleted) return null;
  final difference = incoming.stateTimeMillis - current.stateTimeMillis;
  return difference > 0 || (difference == 0 && incoming.deleted)
      ? incoming
      : current;
}

/// 兼容旧版秒级时间戳，新写入统一使用毫秒。
int normalizeFollowTimestamp(int value) {
  if (value <= 0) return 0;
  return value < 1000000000000 ? value * 1000 : value;
}
