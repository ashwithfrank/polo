import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

/// Finds and reads subtitle files (.srt and .vtt) for the video player.
/// A subtitle track stored inside the video file.
class EmbeddedSub {
  EmbeddedSub(this.index, this.language, this.mime);
  final int index;
  final String language;
  final String mime;

  String get label {
    final l = language.isEmpty || language == 'und' ? 'Track ${index + 1}' : language.toUpperCase();
    return 'Inside the video · $l';
  }
}

class SubtitleService {
  SubtitleService._();

  static const _channel = MethodChannel('com.aos.polo/subtitles');

  /// Where subtitles taken out of a video are kept (cleared by the player).
  static final embeddedDir = '${Directory.systemTemp.path}/polo_subs';

  static String embeddedPath(int index) => '$embeddedDir/embedded_$index.srt';

  static bool isEmbeddedPath(String path) => path.startsWith(embeddedDir);

  /// Subtitle tracks inside [videoPath]. Empty when there are none, or when
  /// this phone's Android can't read them.
  static Future<List<EmbeddedSub>> embeddedTracks(String videoPath) async {
    try {
      final raw = await _channel.invokeListMethod<Map<dynamic, dynamic>>('list', {'path': videoPath});
      return [
        for (final m in raw ?? const <Map<dynamic, dynamic>>[])
          EmbeddedSub(m['index'] as int, '${m['language'] ?? ''}', '${m['mime'] ?? ''}'),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Writes the track out as an .srt file and returns its path, or null.
  static Future<String?> extractEmbedded(String videoPath, EmbeddedSub track) async {
    try {
      final out = embeddedPath(track.index);
      final n = await _channel.invokeMethod<int>('extract', {
        'path': videoPath,
        'index': track.index,
        'output': out,
      });
      return (n ?? 0) > 0 ? out : null;
    } catch (_) {
      return null;
    }
  }

  static void clearEmbedded() {
    try {
      final d = Directory(embeddedDir);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } catch (_) {}
  }

  static bool isSubtitle(String name) {
    final n = name.toLowerCase();
    return n.endsWith('.srt') || n.endsWith('.vtt');
  }

  /// Subtitle files next to [videoPath] that share its name, such as
  /// movie.srt or movie.en.srt. Never throws.
  static List<File> findNear(String videoPath) {
    try {
      final slash = videoPath.lastIndexOf('/');
      final dir = Directory(videoPath.substring(0, slash));
      final file = videoPath.substring(slash + 1);
      final dot = file.lastIndexOf('.');
      final base = (dot > 0 ? file.substring(0, dot) : file).toLowerCase();
      final found = <File>[];
      for (final e in dir.listSync(followLinks: false)) {
        if (e is! File) continue;
        final name = e.path.substring(e.path.lastIndexOf('/') + 1);
        if (!isSubtitle(name)) continue;
        final lower = name.toLowerCase();
        if (lower.startsWith('$base.')) found.add(e);
      }
      found.sort((a, b) => a.path.compareTo(b.path));
      return found;
    } catch (_) {
      return [];
    }
  }

  static String fileName(String path) => path.substring(path.lastIndexOf('/') + 1);

  /// Reads a subtitle file. Falls back to a single-byte reading when the file
  /// isn't UTF-8 (common with older subtitle files).
  static Future<ClosedCaptionFile> load(String path) async {
    final bytes = await File(path).readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      text = latin1.decode(bytes);
    }
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final isVtt = path.toLowerCase().endsWith('.vtt') || text.trimLeft().startsWith('WEBVTT');
    return isVtt ? WebVTTCaptionFile(text) : SubRipCaptionFile(text);
  }
}
