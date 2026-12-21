import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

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
