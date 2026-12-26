import 'dart:io';

import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../services/audio_export_service.dart';
import '../services/file_service.dart';
import '../services/media_service.dart';
import '../services/output_location.dart';
import '../utils/format.dart';
import '../widgets/cockpit.dart';
import '../widgets/confirm_stop.dart';
import '../widgets/pdf_result.dart';

enum _Target {
  m4a('M4A', 'Small and plays almost everywhere', 'm4a', false),
  wav('WAV', 'Uncompressed, very big files', 'wav', false),
  flac('FLAC', 'Lossless, big files', 'flac', false),
  ogg('OGG (Opus)', 'Small files, good sound', 'ogg', false),
  mp4('MP4', 'H.264, plays almost everywhere', 'mp4', true),
  mp4h265('MP4 (H.265)', 'Newer format, not every player opens it', 'mp4', true);

  const _Target(this.label, this.hint, this.extension, this.video);
  final String label;
  final String hint;
  final String extension;
  final bool video;
}

/// Save a song or video in another format.
class ConvertToScreen extends StatefulWidget {
  const ConvertToScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<ConvertToScreen> createState() => _ConvertToScreenState();
}

class _ConvertToScreenState extends State<ConvertToScreen> {
  Set<String> _phone = {};
  bool _loaded = false;
  late _Target _target = _video ? _Target.mp4 : _Target.m4a;
  bool _busy = false;
  int _percent = 0;
  String? _error;
  String? _savedPath;
  int _savedSize = 0;

  bool get _video => widget.item.kind == FileKind.video;

  @override
  void initState() {
    super.initState();
    AudioExportService.formats().then((v) {
      if (mounted) {
        setState(() {
          _phone = v;
          _loaded = true;
        });
      }
    });
  }

  @override
  void dispose() {
    if (_busy) _cancel();
    super.dispose();
  }

  List<_Target> get _choices => [
        if (_video) _Target.mp4,
        if (_video && _phone.contains('h265')) _Target.mp4h265,
        _Target.m4a,
        if (_phone.contains('wav')) _Target.wav,
        if (_phone.contains('flac')) _Target.flac,
        if (_phone.contains('ogg')) _Target.ogg,
      ];

  /// M4A and MP4 go through the video library; the others through Polo's own writer.
  bool get _usesMedia => _target.video || _target == _Target.m4a;

  void _cancel() => _usesMedia ? MediaService.cancel() : AudioExportService.cancel();

  Future<void> _stop({bool leave = false}) async {
    if (!await confirmStop(context) || !mounted) return;
    if (_busy) _cancel();
    if (leave) Navigator.of(context).pop();
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _percent = 0;
      _error = null;
    });
    final item = widget.item;
    final target = _target;
    void progress(int p) {
      if (mounted) setState(() => _percent = p);
    }

    File? temp;
    try {
      final dir = await OutputLocation.resolve(item.parentPath, OutputKind.media);
      // Written to a hidden temporary file first, so a failed run leaves nothing behind.
      final work = File(
          '$dir/.polo_convert_${DateTime.now().microsecondsSinceEpoch}.${target.extension}');
      temp = work;
      if (_usesMedia) {
        await MediaService.convert(
          input: item.path,
          output: work.path,
          audioOnly: !target.video,
          h265: target == _Target.mp4h265,
          onProgress: progress,
        );
      } else {
        await AudioExportService.convert(
          input: item.path,
          output: work.path,
          format: target.extension,
          onProgress: progress,
        );
      }
      final out = await FileService()
          .uniquePath(dir, '${baseName(item.name)}.${target.extension}');
      final size = await work.length();
      await work.rename(out);
      temp = null;
      await OutputLocation.announce(out);
      _savedPath = out;
      _savedSize = size;
    } on MediaCancelled {
      // The person chose Stop.
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't convert this file";
    } finally {
      try {
        if (temp != null && await temp.exists()) await temp.delete();
      } catch (_) {}
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurface.withValues(alpha: 0.6), fontSize: 12);
    final saved = _savedPath;

    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stop(leave: true);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Convert to')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (saved != null) ...[
              SavedBanner(text: 'Saved ${saved.split('/').last} · ${formatBytes(_savedSize)}'),
              const SizedBox(height: 16),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_video ? Icons.movie_outlined : Icons.audiotrack_outlined,
                  color: scheme.primary),
              title: Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(widget.item.sizeLabel),
            ),
            if (saved == null) ...[
              if (!_loaded)
                const Center(child: CircularProgressIndicator())
              else
                CockpitPanel(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  title: 'Format',
                  children: [
                    for (final t in _choices)
                      LightChoiceRow(
                        title: t.label,
                        subtitle: _video && !t.video ? '${t.hint} (sound only)' : t.hint,
                        selected: _target == t,
                        onTap: () {
                          if (_busy) return;
                          setState(() {
                            _target = t;
                            _error = null;
                          });
                        },
                      ),
                  ],
                ),
              Text('The original is not changed. MP3 is not offered: Android cannot create it.',
                  style: muted),
            ],
            if (_busy) ...[
              const SizedBox(height: 20),
              LinearProgressIndicator(value: _percent == 0 ? null : _percent / 100),
              const SizedBox(height: 8),
              Text('Converting… $_percent%', style: muted),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: saved != null
                ? SavedActions(openPath: saved)
                : _busy
                    ? OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: _stop,
                        child: const Text('Cancel'),
                      )
                    : FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: _loaded ? _run : null,
                        child: const Text('Convert'),
                      ),
          ),
        ),
      ),
    );
  }
}
