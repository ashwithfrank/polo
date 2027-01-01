import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';

import '../models/file_item.dart';
import 'file_service.dart';
import 'safe_write.dart';

/// What to do when the folder a ZIP would extract into already exists.
enum ZipConflict {
  /// Extract into a new folder, "name (1)".
  newFolder,

  /// Extract into the existing folder and replace files with the same name.
  replace,

  /// Extract into the existing folder and keep the old files with the same name.
  keepOld,
}

class ExtractResult {
  const ExtractResult({required this.folderPath, required this.fileCount, this.skipped = 0});

  final String folderPath;
  final int fileCount;

  /// Files that were not extracted because an old file with the same name was kept.
  final int skipped;

  String get folderName => folderPath.split('/').last;
}

class ArchiveService {
  ArchiveService(this._files);

  final FileService _files;

  /// Compresses [items] (files and folders) into [fileName] inside [dir].
  /// Never overwrites: a taken name becomes "name (1).zip". Returns the path.
  Future<String> createZip(
      List<FileItem> items,
      String dir,
      String fileName,
      ) async {
    final outPath = await _files.uniquePath(dir, fileName);

    for (final item in items) {
      if (item.isDirectory && outPath.startsWith('${item.path}/')) {
        throw const FileSystemException(
          "Can't save the ZIP inside a folder you're compressing",
        );
      }
    }

    final paths = [for (final i in items) i.path];
    final isDir = [for (final i in items) i.isDirectory];
    await SafeWrite.file(outPath, (temp) => _zip(paths, isDir, temp));
    return outPath;
  }

  String _folderName(FileItem item) {
    final name = item.name;
    final base = name.toLowerCase().endsWith('.zip') ? name.substring(0, name.length - 4) : name;
    return base.isEmpty ? 'Extracted' : base;
  }

  /// The folder [extractZip] would use, if it didn't already exist.
  String plainFolderPath(FileItem item) => '${item.parentPath}/${_folderName(item)}';

  /// True when a file or folder already has the name the ZIP would extract to.
  Future<bool> targetExists(FileItem item) async {
    final type = await FileSystemEntity.type(plainFolderPath(item), followLinks: false);
    return type != FileSystemEntityType.notFound;
  }

  /// Moves files that were extracted into [temp] into [dest], following
  /// [conflict]. Returns [moved, skipped]. Used for password-protected ZIPs.
  Future<List<int>> mergeFolder(String temp, String dest, ZipConflict conflict) {
    final replace = conflict == ZipConflict.replace;
    return Isolate.run(() => mergeFolderSync(temp, dest, replace));
  }

  /// Extracts [item] next to it, into a folder named after the ZIP.
  /// [conflict] says what to do when that folder already exists.
  Future<ExtractResult> extractZip(
    FileItem item, {
    ZipConflict conflict = ZipConflict.newFolder,
  }) async {
    final zipPath = item.path;
    final plain = plainFolderPath(item);
    final merge = conflict != ZipConflict.newFolder &&
        await FileSystemEntity.type(plain, followLinks: false) == FileSystemEntityType.directory;

    if (!merge) {
      final outDir = await _files.uniquePath(item.parentPath, _folderName(item));
      try {
        final count = await Isolate.run(() => _unzipSync(zipPath, outDir));
        return ExtractResult(folderPath: outDir, fileCount: count);
      } catch (_) {
        // Don't leave a half-extracted folder behind.
        try {
          Directory(outDir).deleteSync(recursive: true);
        } catch (_) {}
        rethrow;
      }
    }

    // Extract to a hidden temporary folder first, then move files in one by
    // one, so the files that are already there are only touched on purpose.
    final temp = '${item.parentPath}/.polo_extract_${DateTime.now().microsecondsSinceEpoch}';
    final replace = conflict == ZipConflict.replace;
    try {
      final counts = await Isolate.run(() => _mergeSync(zipPath, temp, plain, replace));
      return ExtractResult(folderPath: plain, fileCount: counts[0], skipped: counts[1]);
    } finally {
      try {
        Directory(temp).deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}

/// Kept outside the class so the background task carries only these values.
Future<void> _zip(List<String> paths, List<bool> isDir, String outPath) =>
    Isolate.run(() => _zipSync(paths, isDir, outPath));

Future<void> _zipSync(List<String> paths, List<bool> isDir, String outPath) async {
  final encoder = ZipFileEncoder();
  try {
    await (encoder.create(outPath) as dynamic);
    for (var i = 0; i < paths.length; i++) {
      if (isDir[i]) {
        await (encoder.addDirectory(Directory(paths[i])) as dynamic);
      } else {
        await (encoder.addFile(File(paths[i])) as dynamic);
      }
    }
    await (encoder.close() as dynamic);
  } catch (_) {
    try {
      File(outPath).deleteSync();
    } catch (_) {}
    rethrow;
  }
}

Future<int> _unzipSync(String zipPath, String outDir) async {
  await Directory(outDir).create(recursive: true);
  await (extractFileToDisk(zipPath, outDir) as dynamic);
  return Directory(outDir)
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .length;
}

/// Moves the extracted files from [temp] into [dest]. Returns [moved, skipped].
Future<List<int>> _mergeSync(String zipPath, String temp, String dest, bool replace) async {
  await Directory(temp).create(recursive: true);
  await (extractFileToDisk(zipPath, temp) as dynamic);
  return mergeFolderSync(temp, dest, replace);
}

/// Moves every file under [temp] into [dest]. Returns [moved, skipped].
List<int> mergeFolderSync(String temp, String dest, bool replace) {
  var moved = 0;
  var skipped = 0;
  for (final entity in Directory(temp).listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = entity.path.substring(temp.length + 1);
    final target = '$dest/$relative';
    Directory(target.substring(0, target.lastIndexOf('/'))).createSync(recursive: true);
    if (FileSystemEntity.typeSync(target, followLinks: false) != FileSystemEntityType.notFound) {
      if (!replace) {
        skipped++;
        continue;
      }
      if (FileSystemEntity.isDirectorySync(target)) {
        skipped++;
        continue;
      }
      File(target).deleteSync();
    }
    try {
      entity.renameSync(target);
    } on FileSystemException {
      entity.copySync(target);
    }
    moved++;
  }
  return [moved, skipped];
}
