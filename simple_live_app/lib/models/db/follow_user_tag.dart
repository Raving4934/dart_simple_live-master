import 'package:hive_ce/hive_ce.dart';
import 'package:fractional_indexing_dart/fractional_indexing_dart.dart';

import 'follow_user.dart';

part 'follow_user_tag.g.dart';

@HiveType(typeId: 3)
class FollowUserTag {
  @HiveField(1)
  String id;

  // 用户自定义tag
  @HiveField(2)
  String tag;

  // followUserId
  @HiveField(3)
  List<String> userId;

  FollowUserTag({required this.id, required this.tag, required this.userId});

  factory FollowUserTag.fromJson(Map<String, dynamic> json) {
    return FollowUserTag(
      id: json['id'],
      tag: json['tag'],
      userId: List<String>.from(json['userId']),
    );
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'tag': tag, 'userId': userId};
  }

  /// 同步和资料校对共用重建规则，保留标签顺序并排除迁出墓碑。
  static List<FollowUserTag> rebuild(
    Iterable<FollowUser> follows,
    Iterable<FollowUserTag> previous,
  ) {
    final previousMembers = {for (final tag in previous) tag.tag: tag.userId};
    final members = {for (final name in previousMembers.keys) name: <String>[]};
    for (final follow in follows) {
      if (!follow.deleted && follow.tag != '全部') {
        members.putIfAbsent(follow.tag, () => []).add(follow.id);
      }
    }
    String? lastKey;
    return members.entries.map((entry) {
      lastKey = FractionalIndexing.generateKeyBetween(lastKey, null);
      final remaining = entry.value.toSet();
      return FollowUserTag(
        id: lastKey!,
        tag: entry.key,
        userId: [
          ...(previousMembers[entry.key] ?? const <String>[]).where(
            remaining.remove,
          ),
          ...remaining,
        ],
      );
    }).toList();
  }

  FollowUserTag copyWith({String? id, String? tag, List<String>? userId}) {
    return FollowUserTag(
      id: id ?? this.id,
      tag: tag ?? this.tag,
      userId: userId ?? this.userId,
    );
  }
}
