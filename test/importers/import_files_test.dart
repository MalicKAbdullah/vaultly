import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaultkey/src/features/importers/services/import_files.dart';

/// The picker as it behaves on Android: a cached copy on disk, and (when
/// asked for data) bytes that arrive read-only over the platform channel.
class _AndroidLikePicker extends FilePicker {
  _AndroidLikePicker(this.path);
  final String path;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final onDisk = File(path).readAsBytesSync();
    return FilePickerResult([
      PlatformFile(
        name: 'export.csv',
        path: path,
        size: onDisk.length,
        bytes: withData ? onDisk.asUnmodifiableView() : null,
      ),
    ]);
  }
}

void main() {
  test('a picked export can be wiped after parsing', () async {
    final dir = await Directory.systemTemp.createTemp('vaultly_pick');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/export.csv')
      ..writeAsStringSync('name,url,username,password\nA,a.com,ann,pw\n');
    FilePicker.platform = _AndroidLikePicker(file.path);

    final picked = await ImportFiles.pickExport();

    expect(picked!.name, 'export.csv');
    expect(String.fromCharCodes(picked.bytes), startsWith('name,url'));
    picked.wipe();
    expect(picked.bytes.every((b) => b == 0), isTrue);
    expect(picked.bytes, isA<Uint8List>());
  });
}
