import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/follow_service.dart';

import 'support/test_platform_file.dart';

void main() {
  group('关注列表文件传输', () {
    test('导出通过 saveFile 直接写入 UTF-8 bytes', () async {
      final picker = _RecordingFilePicker(
        Uri.parse('content://documents/follow.json'),
      );
      const jsonText = '{"name":"测试用户"}';

      final saved = await saveFollowJsonExport(
        filePicker: picker,
        jsonText: jsonText,
        now: DateTime.fromMillisecondsSinceEpoch(1234000),
      );

      expect(saved, isTrue);
      expect(picker.dialogTitle, '导出关注列表');
      expect(picker.fileName, 'SimpleLive_1234.json');
      expect(picker.mimeType, 'application/json');
      expect(picker.darwinOptions.saveExtensions, const ['json']);
      expect(picker.windowsOptions.saveExtensions, const ['json']);
      expect(picker.linuxOptions.saveExtensions, const ['json']);
      expect(picker.bytes, Uint8List.fromList(utf8.encode(jsonText)));
    });

    test('用户取消导出时不报告成功', () async {
      final saved = await saveFollowJsonExport(
        filePicker: _RecordingFilePicker(null),
        jsonText: '{}',
        now: DateTime.fromMillisecondsSinceEpoch(0),
      );

      expect(saved, isFalse);
    });

    test('通过文件选择器读取没有磁盘路径的文件', () async {
      final file = TestPlatformFile(
        uri: Uri.parse('content://documents/follow.json'),
        xFile: XFile.fromData(
          Uint8List.fromList(utf8.encode('{"name":"测试"}')),
          name: 'follow.json',
        ),
      );

      expect(file.path, isNull);
      expect(await readFollowJsonImport(file), '{"name":"测试"}');
    });

    test('桌面导入可回退到选择器返回的文件路径', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'slive-follow-import-',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));
      final jsonFile = File('${tempDirectory.path}/follow.json');
      await jsonFile.writeAsString('{"siteId":"huya"}');

      final content = await readFollowJsonImport(
        TestPlatformFile(
          uri: jsonFile.uri,
          xFile: XFile(jsonFile.path),
        ),
      );

      expect(content, '{"siteId":"huya"}');
    });

    test('所选文件读取失败时向调用方传递错误', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'slive-follow-missing-',
      );
      addTearDown(() => tempDirectory.delete(recursive: true));
      final missingFile = File('${tempDirectory.path}/missing.json');
      final file = TestPlatformFile(
        uri: missingFile.uri,
        xFile: XFile(missingFile.path),
      );

      await expectLater(
        readFollowJsonImport(file),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  test('Android 主清单不再声明广泛存储权限', () async {
    final manifest = await File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsString();

    expect(manifest, contains('android.permission.INTERNET'));
    expect(manifest, isNot(contains('WRITE_EXTERNAL_STORAGE')));
    expect(manifest, isNot(contains('READ_EXTERNAL_STORAGE')));
    expect(manifest, isNot(contains('MANAGE_EXTERNAL_STORAGE')));
  });
}

class _RecordingFilePicker extends FilePickerPlatform {
  _RecordingFilePicker(this.result);

  final Uri? result;
  String? dialogTitle;
  String? fileName;
  String? mimeType;
  DarwinOptions darwinOptions = const DarwinOptions();
  WindowsOptions windowsOptions = const WindowsOptions();
  LinuxOptions linuxOptions = const LinuxOptions();
  Uint8List? bytes;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    this.dialogTitle = dialogTitle;
    this.fileName = fileName;
    this.mimeType = mimeType;
    this.darwinOptions = darwinOptions;
    this.windowsOptions = windowsOptions;
    this.linuxOptions = linuxOptions;
    this.bytes = bytes;
    return result;
  }
}
