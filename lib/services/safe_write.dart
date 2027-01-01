import 'dart:io';

/// Saves through a hidden temporary file that is renamed only once it is
/// complete. A job that fails or is stopped never leaves a half-written file,
/// and an existing file keeps its old content until the new one is ready.
class SafeWrite {
  SafeWrite._();

  /// A hidden name in the same folder as [path], with the same extension.
  static String tempFor(String path) {
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    final extension = dot > slash + 1 ? path.substring(dot) : '';
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return '${path.substring(0, slash)}/.polo_tmp_$stamp$extension';
  }

  /// Runs [write] on a temporary path, then renames the result to [path].
  static Future<void> file(String path, Future<Object?> Function(String temp) write) async {
    final temp = tempFor(path);
    try {
      await write(temp);
      await File(temp).rename(path);
    } finally {
      if (await File(temp).exists()) await File(temp).delete();
    }
  }

  /// The same, for code that already runs off the UI thread.
  static void fileSync(String path, void Function(String temp) write) {
    final temp = tempFor(path);
    try {
      write(temp);
      File(temp).renameSync(path);
    } finally {
      if (File(temp).existsSync()) File(temp).deleteSync();
    }
  }

  /// The same, for a whole new folder.
  static Future<void> folder(String path, Future<Object?> Function(String temp) fill) async {
    final temp = tempFor(path);
    try {
      await fill(temp);
      await Directory(temp).rename(path);
    } finally {
      if (await Directory(temp).exists()) await Directory(temp).delete(recursive: true);
    }
  }

  static Future<void> bytes(String path, List<int> data) =>
      file(path, (temp) => File(temp).writeAsBytes(data, flush: true));

  static Future<void> text(String path, String data) =>
      file(path, (temp) => File(temp).writeAsString(data, flush: true));

  static Future<void> copy(String source, String path) =>
      file(path, (temp) => File(source).copy(temp));
}
