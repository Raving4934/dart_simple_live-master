import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';

final class TestPlatformFile extends PlatformFile {
  TestPlatformFile({
    required this.xFile,
    required this.uri,
    this.reportedLength,
  });

  @override
  final XFile xFile;

  @override
  final Uri uri;

  final int? reportedLength;

  @override
  String get name => xFile.name;

  @override
  int? lengthSync() => reportedLength;

  @override
  Future<int> length() => xFile.length();

  @override
  Future<Uint8List> readAsBytes() => xFile.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      xFile.openRead().map(Uint8List.fromList);
}
