import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/common/sync_mode.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/blockwords_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/settings_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/user_account_cookie_sync_resource.dart';
import 'package:simple_live_app/requests/webdav_client.dart';
import 'package:simple_live_app/services/history_service.dart';

class SyncExecutor {
  static final SyncExecutor instance = SyncExecutor._();

  static const int maxDownloadBytes = 16 * 1024 * 1024;
  static const int maxArchiveEntries = 32;
  static const int maxArchiveEntryBytes = 8 * 1024 * 1024;
  static const int maxArchiveUncompressedBytes = 32 * 1024 * 1024;

  late Future<List<int>> Function() _recovery;
  late Future<bool> Function(Uint8List) _backup;
  bool _configured = false;
  List<SyncResource> _resources = <SyncResource>[];

  SyncExecutor._();

  @visibleForTesting
  SyncExecutor.forTesting({
    required this._recovery,
    required this._backup,
  }) : _configured = true;

  void buildExecutorAttr(
    DAVClient davClient, {
    bool isSyncFollows = true,
    bool isSyncHistories = true,
    bool isSyncBlockWord = true,
    bool isSyncAccount = true,
    bool isSyncSetting = true,
  }) {
    _recovery = davClient.recovery;
    _backup = davClient.backup;
    _configured = true;
    _replaceResources(
      isSyncFollows: isSyncFollows,
      isSyncHistories: isSyncHistories,
      isSyncBlockWord: isSyncBlockWord,
      isSyncAccount: isSyncAccount,
      isSyncSetting: isSyncSetting,
    );
  }

  @visibleForTesting
  void replaceResourcesForTesting({
    bool isSyncFollows = true,
    bool isSyncHistories = true,
    bool isSyncBlockWord = true,
    bool isSyncAccount = true,
    bool isSyncSetting = true,
  }) {
    _replaceResources(
      isSyncFollows: isSyncFollows,
      isSyncHistories: isSyncHistories,
      isSyncBlockWord: isSyncBlockWord,
      isSyncAccount: isSyncAccount,
      isSyncSetting: isSyncSetting,
    );
  }

  @visibleForTesting
  List<String> get selectedResourceFileNames =>
      List.unmodifiable(_resources.map((resource) => resource.fileName));

  @visibleForTesting
  void setResourcesForTesting(List<SyncResource> resources) {
    _resources = List<SyncResource>.of(resources);
  }

  void _replaceResources({
    required bool isSyncFollows,
    required bool isSyncHistories,
    required bool isSyncBlockWord,
    required bool isSyncAccount,
    required bool isSyncSetting,
  }) {
    _resources = <SyncResource>[
      if (isSyncFollows) FollowSyncResource(),
      if (isSyncHistories) HistorySyncResource(),
      if (isSyncBlockWord) BlockwordsSyncResource(),
      if (isSyncAccount) UserAccountCookieSyncResource(),
      if (isSyncSetting) SettingsSyncResource(),
    ];
  }

  // fetch -> local -> remote -> select sync-mode
  Future<void> sync(SyncMode mode) async {
    if (!_configured) {
      throw StateError('SyncExecutor 尚未配置 WebDAV 客户端');
    }

    final remoteArchive = await _doWebDAVFetch();
    final uploadArchive = Archive();
    final pendingLocalSaves = <Future<void> Function()>[];

    final hasIncrementalResources =
        mode == SyncMode.bidirectional &&
        _resources.any((resource) => resource is IncrementalSyncResource);
    Future<void> prepare() async {
      for (final resource in _resources) {
        final local = await resource.loadLocal();
        final remote = remoteArchive == null
            ? null
            : resource.loadRemote(remoteArchive);

        switch (mode) {
          case SyncMode.uploadAll:
            resource.saveRemote(uploadArchive, local);
            break;
          case SyncMode.recoveryAll:
            if (remote != null) {
              await resource.saveLocal(remote);
            }
            break;
          case SyncMode.bidirectional:
            final IncrementalSyncResource? incremental =
                resource is IncrementalSyncResource ? resource : null;
            final merged = remote == null
                ? incremental?.prepareInitialUpload(local) ?? local
                : resource.merge(local, remote);
            // 上传失败不消费本地增量；确认时以 original 为基准保留新写入。
            pendingLocalSaves.add(
              () => incremental == null
                  ? resource.saveLocal(merged)
                  : incremental.acknowledgeUpload(local, merged),
            );
            resource.saveRemote(uploadArchive, merged);
            break;
        }
      }
    }

    if (hasIncrementalResources) {
      // Follow 和 History 共用计时增量；不能让 Timer 或身份迁移夹在两份快照之间。
      await HistoryService.instance.commitHistory(prepare);
    } else {
      await prepare();
    }

    if (mode != SyncMode.recoveryAll) {
      final zipBytes = ZipEncoder().encode(uploadArchive);
      if (zipBytes.length > maxDownloadBytes) {
        throw WebDAVBackupValidationException(
          '生成的 WebDAV 备份超过 ${maxDownloadBytes ~/ (1024 * 1024)} MiB',
        );
      }
      final success = await _backup(Uint8List.fromList(zipBytes));
      if (!success) {
        throw StateError('WebDAV 备份上传失败');
      }
    }

    Future<void> confirmUpload() async {
      for (final saveLocal in pendingLocalSaves) {
        await saveLocal();
      }
    }

    if (hasIncrementalResources) {
      // 全部确认共用一次计时 checkpoint，避免 Follow 确认之后才写回旧历史增量。
      await HistoryService.instance.commitHistory(confirmUpload);
    } else {
      await confirmUpload();
    }
  }

  /// 远端确实不存在 backup.zip 时返回 null；其余网络、鉴权和格式错误上抛。
  Future<Archive?> _doWebDAVFetch() async {
    late final List<int> data;
    try {
      data = await _recovery();
    } catch (error, stackTrace) {
      if (_isNotFound(error)) return null;
      Log.e('WebDAV 恢复失败：$error', stackTrace);
      Error.throwWithStackTrace(error, stackTrace);
    }

    if (data.isEmpty) {
      throw const WebDAVBackupValidationException('WebDAV 备份文件为空');
    }
    if (data.length > maxDownloadBytes) {
      throw WebDAVBackupValidationException(
        'WebDAV 备份下载大小超过 ${maxDownloadBytes ~/ (1024 * 1024)} MiB',
      );
    }

    final bytes = Uint8List.fromList(data);
    return Isolate.run<Archive>(() => _decodeArchiveWithLimits(bytes));
  }

  static bool _isNotFound(Object error) =>
      error is DioException && error.response?.statusCode == 404;

  static Archive _decodeArchiveWithLimits(Uint8List data) {
    var entryCount = 0;
    var totalUncompressedBytes = 0;

    return ZipDecoder().decodeBytes(
      data,
      callback: (entry) {
        entryCount++;
        if (entryCount > maxArchiveEntries) {
          throw const WebDAVBackupValidationException('WebDAV 备份条目数量过多');
        }
        if (!entry.isFile || entry.isSymbolicLink) {
          throw const WebDAVBackupValidationException('WebDAV 备份包含不允许的条目类型');
        }
        if (entry.name.contains('/') ||
            entry.name.contains('\\') ||
            entry.name.contains('..') ||
            !entry.name.endsWith('.json')) {
          throw WebDAVBackupValidationException(
            'WebDAV 备份包含非法条目：${entry.name}',
          );
        }
        if (entry.size < 0 || entry.size > maxArchiveEntryBytes) {
          throw WebDAVBackupValidationException('WebDAV 备份条目过大：${entry.name}');
        }
        totalUncompressedBytes += entry.size;
        if (totalUncompressedBytes > maxArchiveUncompressedBytes) {
          throw const WebDAVBackupValidationException('WebDAV 备份解压后体积过大');
        }
      },
    );
  }
}

class WebDAVBackupValidationException implements Exception {
  const WebDAVBackupValidationException(this.message);

  final String message;

  @override
  String toString() => 'WebDAVBackupValidationException: $message';
}
