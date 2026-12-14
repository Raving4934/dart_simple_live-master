import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/utils/duration_2_str_utils.dart';
import 'package:simple_live_app/app/utils/dynamic_filter.dart';

part 'history.g.dart';

@HiveType(typeId: 2)
class History implements Mappable {
  History({
    required this.id,
    required this.roomId,
    required this.siteId,
    required this.userName,
    required this.face,
    required this.updateTime,
    this.watchDuration = "00:00:00",
    this.syncDuration = 0,
    this.deleted = false,
  });

  ///id=siteId_roomId
  @HiveField(0)
  String id;

  @HiveField(1)
  String roomId;

  @HiveField(2)
  String siteId;

  @HiveField(3)
  String userName;

  @HiveField(4)
  String face;

  @HiveField(5)
  DateTime updateTime;

  @HiveField(6)
  String? watchDuration; // "00:00:00"

  @HiveField(7)
  int syncDuration;

  /// 删除记录也参与同步，防止旧设备重新带回已迁出的观看历史。
  @HiveField(8, defaultValue: false)
  bool deleted;

  Duration get duration => watchDuration?.toDuration() ?? Duration.zero;

  factory History.fromJson(Map<String, dynamic> json) => History(
    id: json["id"],
    roomId: json["roomId"],
    siteId: json["siteId"],
    userName: json["userName"],
    face: json["face"],
    updateTime: DateTime.parse(json["updateTime"]),
    watchDuration: json["watchDuration"] ?? "00:00:00",
    syncDuration: json["syncDuration"] ?? 0,
    deleted: json["deleted"] ?? false,
  );

  Map<String, dynamic> toJson() => {
    "id": id,
    "roomId": roomId,
    "siteId": siteId,
    "userName": userName,
    "face": face,
    "updateTime": updateTime.toString(),
    "watchDuration": watchDuration ?? "00:00:00",
    "syncDuration": syncDuration,
    "deleted": deleted,
  };

  History copyWith({
    String? id,
    String? watchDuration,
    int? syncDuration,
    DateTime? updateTime,
    String? roomId,
    String? siteId,
    String? userName,
    String? face,
    bool? deleted,
  }) {
    return History(
      id: id ?? this.id,
      watchDuration: watchDuration ?? this.watchDuration,
      syncDuration: syncDuration ?? this.syncDuration,
      updateTime: updateTime ?? this.updateTime,
      roomId: roomId ?? this.roomId,
      siteId: siteId ?? this.siteId,
      userName: userName ?? this.userName,
      face: face ?? this.face,
      deleted: deleted ?? this.deleted,
    );
  }

  @override
  Map<String, dynamic> toMap() => toJson();
}
