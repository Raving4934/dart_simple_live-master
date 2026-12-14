import 'package:archive/archive.dart';

abstract class SyncResource<T> {
  String get fileName;

  Future<T> loadLocal();

  /// 从下载后的 archive 中读取
  T? loadRemote(Archive archive);

  Future<void> saveLocal(T data);

  /// 写入待上传的 archive
  void saveRemote(Archive archive, T data);

  T merge(T local, T remote);
}

/// 带本地待同步增量的资源。读取返回独立快照；上传成功后只确认快照中
/// 已上传的部分，保留网络等待期间发生的编辑、观看和身份迁移。
abstract interface class IncrementalSyncResource<T> implements SyncResource<T> {
  T prepareInitialUpload(T local);

  Future<void> acknowledgeUpload(T original, T uploaded);
}
