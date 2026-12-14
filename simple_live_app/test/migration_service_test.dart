import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
// The path_provider dependency supplies this platform interface for tests.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:simple_live_app/hive_registrar.g.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/migration_service.dart';

const _legacyBoxes = {
  'followuser': 'followuser',
  'hostiry': 'history',
  'followusertag': 'followusertag',
  'localstorage': 'localstorage',
  'danmushield': 'danmushield',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Hive.registerAdapters);

  late Directory root;
  late Directory documents;
  late Directory support;
  late PathProviderPlatform originalPaths;

  File oldFile(String name) => File(p.join(documents.path, name));
  File newFile(String name) => File(p.join(support.path, name));

  Future<void> seedLegacyFiles() async {
    for (final name in _legacyBoxes.keys) {
      await oldFile('$name.hive').writeAsString('legacy:$name');
      await oldFile('$name.lock').writeAsString('');
    }
  }

  Future<void> expectComplete({Map<String, String> current = const {}}) async {
    for (final box in _legacyBoxes.entries) {
      expect(
        await newFile('${box.value}.hive').readAsString(),
        current[box.value] ?? 'legacy:${box.key}',
        reason: '${box.key} must reach its own destination',
      );
    }
    expect(
      support.listSync().where((file) => file.path.endsWith('.migrating')),
      isEmpty,
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('desktop_hive_migration_');
    documents = await Directory(p.join(root.path, 'documents')).create();
    support = Directory(p.join(root.path, 'support', 'application'));
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DesktopPaths(documents, support);
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPaths;
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('creates the target directory and migrates every legacy file', () async {
    await seedLegacyFiles();
    await oldFile('unrelated.txt').writeAsString('keep');

    await MigrationService.migrateData();
    await expectComplete();
    for (final name in _legacyBoxes.keys) {
      expect(await oldFile('$name.hive').exists(), isFalse);
      expect(await oldFile('$name.lock').exists(), isFalse);
    }
    expect(await oldFile('unrelated.txt').readAsString(), 'keep');

    await MigrationService.migrateData();
    await expectComplete();
  });

  test(
    'an existing follow database does not suppress other migrations',
    () async {
      await seedLegacyFiles();
      await support.create(recursive: true);
      await newFile('followuser.hive').writeAsString('current follows');

      await MigrationService.migrateData();

      await expectComplete(current: {'followuser': 'current follows'});
      expect(
        await oldFile('followuser.hive').readAsString(),
        'legacy:followuser',
      );
      expect(await oldFile('followuser.lock').exists(), isTrue);
      await MigrationService.migrateData();
      await expectComplete(current: {'followuser': 'current follows'});
    },
  );

  test(
    'preserves current settings and history while copying missing files',
    () async {
      await seedLegacyFiles();
      await support.create(recursive: true);
      const current = {
        'history': 'current history',
        'localstorage': 'new settings',
      };
      for (final entry in current.entries) {
        await newFile('${entry.key}.hive').writeAsString(entry.value);
      }

      await MigrationService.migrateData();

      await expectComplete(current: current);
      expect(await oldFile('hostiry.hive').readAsString(), 'legacy:hostiry');
      expect(
        await oldFile('localstorage.hive').readAsString(),
        'legacy:localstorage',
      );
    },
  );

  test(
    'resumes when an earlier run already committed and removed followuser',
    () async {
      await seedLegacyFiles();
      await support.create(recursive: true);
      await oldFile('followuser.hive').copy(newFile('followuser.hive').path);
      await oldFile('followuser.hive').delete();
      await oldFile('followuser.lock').delete();

      await MigrationService.migrateData();

      await expectComplete();
      expect(documents.listSync(), isEmpty);
    },
  );

  test(
    'accepts the corrected old history filename before the historical typo',
    () async {
      await seedLegacyFiles();
      await oldFile('history.hive')
          .writeAsString('correctly named old history');
      await oldFile('history.lock').writeAsString('');

      await MigrationService.migrateData();

      await expectComplete(current: {'history': 'correctly named old history'});
      expect(await oldFile('history.hive').exists(), isFalse);
      expect(await oldFile('history.lock').exists(), isFalse);
      expect(await oldFile('hostiry.hive').readAsString(), 'legacy:hostiry');
    },
  );

  test(
    'same directory keeps current files and still renames legacy hostiry',
    () async {
      await seedLegacyFiles();
      support = Directory(p.join(documents.path, '.'));
      PathProviderPlatform.instance = _DesktopPaths(documents, support);

      await MigrationService.migrateData();

      await expectComplete();
      for (final name in _legacyBoxes.keys.where((name) => name != 'hostiry')) {
        expect(await oldFile('$name.hive').readAsString(), 'legacy:$name');
        expect(await oldFile('$name.lock').exists(), isTrue);
      }
      expect(await oldFile('hostiry.hive').exists(), isFalse);
      expect(await oldFile('hostiry.lock').exists(), isFalse);
    },
  );

  test('missing source directory is an idempotent first launch', () async {
    await documents.delete();

    await MigrationService.migrateData();
    await MigrationService.migrateData();

    expect(await support.exists(), isTrue);
    expect(support.listSync(), isEmpty);
    expect(await documents.exists(), isFalse);
  });

  test(
    'replaces an interrupted staging copy without treating it as current data',
    () async {
      await seedLegacyFiles();
      await support.create(recursive: true);
      await newFile('history.hive.migrating').writeAsString('incomplete');

      await MigrationService.migrateData();

      await expectComplete();
      expect(documents.listSync(), isEmpty);
    },
  );

  test(
    'directory creation failure leaves sources intact and can be retried',
    () async {
      await seedLegacyFiles();
      final obstruction = File(p.join(root.path, 'support'));
      await obstruction.writeAsString('not a directory');

      await expectLater(
        MigrationService.migrateData(),
        throwsA(isA<FileSystemException>()),
      );
      for (final name in _legacyBoxes.keys) {
        expect(await oldFile('$name.hive').readAsString(), 'legacy:$name');
      }
      await obstruction.delete();
      await MigrationService.migrateData();
      await expectComplete();
    },
  );

  test(
    'a failed target commit keeps the original and removes the staging file',
    () async {
      await seedLegacyFiles();
      final obstruction = await Directory(
        newFile('followuser.hive').path,
      ).create(recursive: true);

      await expectLater(
        MigrationService.migrateData(),
        throwsA(isA<FileSystemException>()),
      );

      expect(
        await oldFile('followuser.hive').readAsString(),
        'legacy:followuser',
      );
      expect(await oldFile('followuser.lock').exists(), isTrue);
      expect(await newFile('followuser.hive.migrating').exists(), isFalse);
      await obstruction.delete();
      await MigrationService.migrateData();
      await expectComplete();
    },
  );

  for (final box in _legacyBoxes.entries) {
    for (final operation in ['copy', 'rename', 'delete']) {
      test(
        'resumes ${box.key} after a controlled $operation failure',
        () async {
          await seedLegacyFiles();
          await support.create(recursive: true);
          final fault = _FileFault(
            operation,
            oldFile('${box.key}.hive').path,
            newFile('${box.value}.hive').path,
          );
          var openedDatabases = false;

          await expectLater(
            IOOverrides.runWithIOOverrides(() async {
              await MigrationService.migrateData();
              openedDatabases = true;
            }, fault),
            throwsA(same(fault.error)),
          );

          expect(
            fault.failures,
            1,
            reason: 'the requested I/O boundary was reached',
          );
          expect(
            openedDatabases,
            isFalse,
            reason: 'startup must not open empty boxes',
          );
          expect(
            await oldFile('${box.key}.hive').readAsString(),
            'legacy:${box.key}',
          );
          expect(await oldFile('${box.key}.lock').exists(), isTrue);
          expect(
            await newFile('${box.value}.hive.migrating').exists(),
            isFalse,
          );
          if (operation == 'delete') {
            expect(
              await newFile('${box.value}.hive').readAsString(),
              'legacy:${box.key}',
            );
            // The committed box may receive current data before a later run.
            await newFile('${box.value}.hive')
                .writeAsString('current after commit');
          } else {
            expect(await newFile('${box.value}.hive').exists(), isFalse);
          }

          await MigrationService.migrateData();
          await MigrationService.migrateData();

          await expectComplete(
            current: {
              if (operation == 'delete') box.value: 'current after commit',
            },
          );
          if (operation != 'delete') {
            expect(await oldFile('${box.key}.hive').exists(), isFalse);
          }
        },
      );
    }
  }

  for (final scenario in [
    'separate directories',
    'source deletion failure',
    'same directory',
  ]) {
    test(
      'actual Hive files reopen through both current services: $scenario',
      () async {
        Hive.init(documents.path);
        final follow = FollowUser(
          id: 'huya_42',
          roomId: '42',
          siteId: 'huya',
          userName: 'old profile',
          face: 'avatar',
          addTime: DateTime.utc(2024, 1, 2),
          tag: 'favourites',
          remark: 'keep this note',
          watchDurationSec: 123,
          syncDuration: 7,
        );
        final history = History(
          id: follow.id,
          roomId: follow.roomId,
          siteId: follow.siteId,
          userName: follow.userName,
          face: follow.face,
          updateTime: DateTime.utc(2025, 3, 4),
          watchDuration: '00:02:03',
          syncDuration: 11,
        );
        final tag = FollowUserTag(
          id: 'a',
          tag: follow.tag,
          userId: [follow.id],
        );
        final followBox = await Hive.openBox<FollowUser>('FollowUser');
        final historyBox = await Hive.openBox<History>('Hostiry');
        final tagBox = await Hive.openBox<FollowUserTag>('FollowUserTag');
        final settingsBox = await Hive.openBox('LocalStorage');
        final shieldBox = await Hive.openBox<String>('DanmuShield');
        await followBox.put(follow.id, follow);
        await historyBox.put(history.id, history);
        await tagBox.put(tag.id, tag);
        await settingsBox.put(LocalStorageService.kHiveDbVer, 10708);
        await settingsBox.put('preserved-setting', {
          'enabled': true,
          'order': [3, 1, 2],
        });
        await shieldBox.put('word', 'blocked phrase');
        await Hive.close();
        for (final name in _legacyBoxes.keys) {
          expect(await oldFile('$name.hive').exists(), isTrue);
          await oldFile('$name.lock').writeAsString('stale lock');
        }
        if (scenario == 'same directory') {
          support = documents;
          PathProviderPlatform.instance = _DesktopPaths(documents, support);
        }
        if (scenario == 'source deletion failure') {
          final fault = _FileFault(
            'delete',
            oldFile('followuser.hive').path,
            newFile('followuser.hive').path,
          );
          await expectLater(
            IOOverrides.runWithIOOverrides(MigrationService.migrateData, fault),
            throwsA(same(fault.error)),
          );
          expect(await oldFile('followuser.hive').exists(), isTrue);
          expect(await newFile('followuser.hive').exists(), isTrue);
        }

        await MigrationService.migrateData();
        await MigrationService.migrateData();
        if (scenario != 'separate directories') {
          expect(await oldFile('followuser.lock').readAsString(), 'stale lock');
        }

        Hive.init(support.path);
        final database = DBService();
        final settings = LocalStorageService();
        await database.init();
        await settings.init();
        expect(database.followBox.get(follow.id)!.toJson(), follow.toJson());
        expect(database.historyBox.get(history.id)!.toJson(), history.toJson());
        expect(database.tagBox.get(tag.id)!.toJson(), tag.toJson());
        expect(settings.settingsBox.get(LocalStorageService.kHiveDbVer), 10708);
        expect(settings.settingsBox.get('preserved-setting'), {
          'enabled': true,
          'order': [3, 1, 2],
        });
        expect(settings.shieldBox.get('word'), 'blocked phrase');
        expect(await newFile('hostiry.hive').exists(), isFalse);
        if (scenario == 'separate directories') {
          expect(documents.listSync(), isEmpty);
        }
      },
    );
  }
}

class _DesktopPaths extends PathProviderPlatform {
  _DesktopPaths(this.documents, this.support);

  final Directory documents;
  final Directory support;

  @override
  Future<String?> getApplicationDocumentsPath() async => documents.path;

  @override
  Future<String?> getApplicationSupportPath() async => support.path;
}

final class _FileFault extends IOOverrides {
  _FileFault(this.operation, this.sourcePath, this.targetPath)
    : error = FileSystemException('controlled $operation failure', sourcePath);

  final String operation;
  final String sourcePath;
  final String targetPath;
  final FileSystemException error;
  int failures = 0;

  File originalFile(String path) => super.createFile(path);

  @override
  File createFile(String path) => _FaultFile(originalFile(path), this);

  Never fail() {
    failures++;
    throw error;
  }
}

class _FaultFile extends Fake implements File {
  _FaultFile(this.file, this.fault);

  final File file;
  final _FileFault fault;

  @override
  String get path => file.path;

  @override
  Future<bool> exists() => file.exists();

  @override
  Future<File> copy(String newPath) async {
    if (fault.operation == 'copy' && path == fault.sourcePath) {
      await fault.originalFile(newPath).writeAsString('partial');
      fault.fail();
    }
    return file.copy(newPath);
  }

  @override
  Future<File> rename(String newPath) async {
    if (fault.operation == 'rename' && newPath == fault.targetPath) {
      fault.fail();
    }
    return file.rename(newPath);
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    if (fault.operation == 'delete' && path == fault.sourcePath) {
      fault.fail();
    }
    return file.delete(recursive: recursive);
  }
}
