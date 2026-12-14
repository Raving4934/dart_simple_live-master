import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_sync_time.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';

class LocalSyncDataMerger {
  const LocalSyncDataMerger._();

  static Map<String, FollowUser> follows({
    required Iterable<FollowUser> existing,
    required Iterable<FollowUser> incoming,
    required bool overlay,
  }) {
    if (overlay) {
      return {for (final item in incoming) item.id: item};
    }

    final result = {for (final item in existing) item.id: item};
    for (final item in incoming) {
      final current = result[item.id];
      result[item.id] = current == null
          ? item
          : resolveFollowState(current, item) ?? current;
    }
    return result;
  }

  static Map<String, FollowUserTag> tags({
    required Iterable<FollowUserTag> existing,
    required Iterable<FollowUserTag> incoming,
    required bool overlay,
  }) {
    final result = overlay
        ? <String, FollowUserTag>{}
        : {for (final item in existing) item.id: item};
    for (final item in incoming) {
      result.putIfAbsent(item.id, () => item);
    }
    return result;
  }

  static Map<String, History> histories({
    required Iterable<History> existing,
    required Iterable<History> incoming,
    required bool overlay,
  }) {
    final result = overlay
        ? <String, History>{}
        : {for (final item in existing) item.id: item};
    for (final item in incoming) {
      final current = result[item.id];
      final comparison = current?.updateTime.compareTo(item.updateTime) ?? -1;
      if (comparison < 0 ||
          (comparison == 0 && (!current!.deleted || item.deleted))) {
        result[item.id] = item;
      }
    }
    return result;
  }
}
