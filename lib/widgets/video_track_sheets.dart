import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/subtitle_service.dart';
import 'polo_message.dart';

/// One audio track of a video.
class AudioTrackInfo {
  AudioTrackInfo(this.id, this.label, this.selected);
  final Object id;
  final String label;
  final bool selected;
}

/// Reads and switches audio tracks. Written loosely on purpose so Polo still
/// builds and runs with any video_player version; when the player can't do
/// it, the list is simply empty.
class AudioTracks {
  AudioTracks._();

  static Future<List<AudioTrackInfo>> list(VideoPlayerController c) async {
    try {
      final raw = await (c as dynamic).getAudioTracks() as List<dynamic>;
      final out = <AudioTrackInfo>[];
      var n = 0;
      for (final t in raw) {
        n++;
        String label = '';
        String lang = '';
        bool sel = false;
        Object id = n;
        try { id = (t as dynamic).id as Object; } catch (_) {}
        try { label = '${(t as dynamic).label ?? ''}'.trim(); } catch (_) {}
        try { lang = '${(t as dynamic).language ?? ''}'.trim(); } catch (_) {}
        try { sel = (t as dynamic).isSelected == true; } catch (_) {}
        final parts = <String>[
          if (label.isNotEmpty) label,
          if (lang.isNotEmpty && lang != 'und' && lang != label) lang,
        ];
        out.add(AudioTrackInfo(id, parts.isEmpty ? 'Track $n' : parts.join(' · '), sel));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<bool> select(VideoPlayerController c, Object id) async {
    try {
      await (c as dynamic).selectAudioTrack(id);
      return true;
    } catch (_) {
      return false;
    }
  }
}

Future<void> showAudioSheet(BuildContext context, VideoPlayerController controller) async {
  final tracks = await AudioTracks.list(controller);
  if (!context.mounted) return;
  if (tracks.length < 2) {
    showPoloMessage(context, tracks.isEmpty
        ? "This video has no audio tracks to choose from"
        : 'This video has only one audio track');
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.6),
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Audio track', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            for (final t in tracks)
              ListTile(
                leading: Icon(t.selected ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(t.label),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final ok = await AudioTracks.select(controller, t.id);
                  if (!context.mounted) return;
                  showPoloMessage(context, ok ? 'Audio: ${t.label}' : "Couldn't switch the audio track");
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// What the subtitle sheet changes. Lives in the video page.
class SubtitleSettings {
  SubtitleSettings({this.enabled = true, this.size = 20, this.delay = Duration.zero, this.path});
  bool enabled;
  double size;
  Duration delay;
  String? path;
}

Future<void> showSubtitleSheet(
    BuildContext context, {
      required String videoPath,
      required SubtitleSettings settings,
      required Future<bool> Function(String path) onLoad,
      required VoidCallback onChanged,
      required Future<String?> Function() onPickFile,
      required List<EmbeddedSub> embedded,
      required Future<bool> Function(EmbeddedSub track) onLoadEmbedded,
    }) async {
  final nearby = SubtitleService.findNear(videoPath).map((f) => f.path).toList();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (_, setSheet) {
        void refresh() {
          setSheet(() {});
          onChanged();
        }

        final paths = <String>[
          ...nearby,
          if (settings.path != null &&
              !nearby.contains(settings.path) &&
              !SubtitleService.isEmbeddedPath(settings.path!))
            settings.path!,
        ];
        final secs = settings.delay.inMilliseconds / 1000;
        final delayText = secs == 0 ? 'No delay' : '${secs > 0 ? '+' : ''}${secs.toStringAsFixed(1)} s';
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text('Subtitles', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ),
                SwitchListTile(
                  title: const Text('Show subtitles'),
                  value: settings.enabled,
                  onChanged: settings.path == null
                      ? null
                      : (v) {
                    settings.enabled = v;
                    refresh();
                  },
                ),
                for (final e in embedded)
                  ListTile(
                    leading: Icon(settings.path == SubtitleService.embeddedPath(e.index)
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off),
                    title: Text(e.label),
                    onTap: () async {
                      final ok = await onLoadEmbedded(e);
                      if (!sheetContext.mounted) return;
                      if (!ok) showPoloMessage(sheetContext, "Couldn't read that subtitle track");
                      refresh();
                    },
                  ),
                for (final p in paths)
                  ListTile(
                    leading: Icon(settings.path == p ? Icons.radio_button_checked : Icons.radio_button_off),
                    title: Text(SubtitleService.fileName(p), maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () async {
                      final ok = await onLoad(p);
                      if (!sheetContext.mounted) return;
                      if (!ok) {
                        showPoloMessage(sheetContext, "Couldn't read that subtitle file");
                      }
                      refresh();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: const Text('Choose a subtitle file…'),
                  subtitle: const Text('.srt or .vtt'),
                  onTap: () async {
                    final p = await onPickFile();
                    if (p == null) return;
                    final ok = await onLoad(p);
                    if (!sheetContext.mounted) return;
                    if (!ok) showPoloMessage(sheetContext, "Couldn't read that subtitle file");
                    if (!nearby.contains(p)) nearby.add(p);
                    refresh();
                  },
                ),
                const Divider(),
                ListTile(
                  title: const Text('Text size'),
                  trailing: Text('${settings.size.round()}'),
                  subtitle: Slider(
                    min: 12,
                    max: 40,
                    divisions: 14,
                    value: settings.size.clamp(12, 40).toDouble(),
                    onChanged: (v) {
                      settings.size = v;
                      refresh();
                    },
                  ),
                ),
                ListTile(
                  title: const Text('Timing'),
                  subtitle: Text('$delayText  (subtitles appear later with +, earlier with −)'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.outlined(
                        icon: const Icon(Icons.remove),
                        onPressed: () {
                          settings.delay -= const Duration(milliseconds: 500);
                          refresh();
                        },
                      ),
                      const SizedBox(width: 4),
                      IconButton.outlined(
                        icon: const Icon(Icons.add),
                        onPressed: () {
                          settings.delay += const Duration(milliseconds: 500);
                          refresh();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
