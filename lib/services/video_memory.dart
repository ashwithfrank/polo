import 'package:shared_preferences/shared_preferences.dart';

/// Remembers where each video was stopped, so it can carry on from there.
/// Only the 60 most recent videos are kept. Stays on the phone.
class VideoMemory {
  VideoMemory._();

  static const _key = 'video_positions';
  static const _keep = 60;

  static Future<Duration?> get(String path) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final row in prefs.getStringList(_key) ?? const <String>[]) {
        final cut = row.lastIndexOf('|');
        if (cut > 0 && row.substring(0, cut) == path) {
          final ms = int.tryParse(row.substring(cut + 1));
          if (ms != null) return Duration(milliseconds: ms);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Saves [position], or forgets the video when [position] is null.
  static Future<void> set(String path, Duration? position) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = (prefs.getStringList(_key) ?? <String>[])
          .where((r) => !r.startsWith('$path|'))
          .toList();
      if (position != null) rows.add('$path|${position.inMilliseconds}');
      final trimmed = rows.length > _keep ? rows.sublist(rows.length - _keep) : rows;
      await prefs.setStringList(_key, trimmed);
    } catch (_) {}
  }
}
