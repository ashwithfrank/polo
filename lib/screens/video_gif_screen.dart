import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/file_item.dart';
import '../services/file_service.dart';
import '../services/gif_service.dart';
import '../services/media_service.dart';
import '../services/mp4_repair.dart';
import '../services/output_location.dart';
import '../utils/format.dart';
import '../widgets/cockpit.dart';
import '../widgets/confirm_stop.dart';
import '../widgets/pdf_result.dart';

/// Pick up to 10 seconds of a video and save it as a GIF.
class VideoGifScreen extends StatefulWidget {
  const VideoGifScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<VideoGifScreen> createState() => _VideoGifScreenState();
}

class _VideoGifScreenState extends State<VideoGifScreen> {
  static const _maxMs = 10000.0;
  static const _minMs = 500.0;

  final _gif = GifService();
  VideoPlayerController? _player;
  Directory? _tmp;

  /// The file that is read. Usually the original; a repaired copy for videos
  /// that don't say how long they are.
  late String _source = widget.item.path;

  int _length = 0;
  bool _loaded = false;
  RangeValues _range = const RangeValues(0, 1);
  int _side = 360;
  int _fps = 10;
  bool _dragging = false;
  bool _paused = false;
  bool _busy = false;
  int _percent = 0;
  String? _error;
  String? _savedPath;
  int _savedSize = 0;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    var ms = await MediaService.duration(widget.item.path);
    if (ms <= 0) {
      try {
        if (await Mp4Repair.needsRepair(widget.item.path)) {
          final tmp = await Directory.systemTemp.createTemp('polo_gifsrc');
          _tmp = tmp;
          final fixed = '${tmp.path}/video.mp4';
          if (await Mp4Repair.makeSeekable(widget.item.path, fixed) == null) {
            _source = fixed;
            ms = await MediaService.duration(fixed);
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _length = ms;
      _loaded = true;
      _range = RangeValues(0, math.min(ms.toDouble(), 3000.0));
    });
    if (ms <= 0) return;

    // The preview is a bonus: if it can't play, the GIF can still be made.
    final player = VideoPlayerController.file(File(_source));
    try {
      await player.initialize();
      await player.setVolume(0); // A GIF has no sound.
      if (!mounted) {
        await player.dispose();
        return;
      }
      player.addListener(_keepInClip);
      setState(() => _player = player);
      await player.play();
    } catch (_) {
      await player.dispose();
    }
  }

  /// Loops the preview inside the chosen part.
  void _keepInClip() {
    final p = _player;
    if (p == null || _dragging || _paused) return;
    final v = p.value;
    final at = v.position.inMilliseconds;
    if (v.isCompleted || at >= _range.end || at < _range.start - 300) {
      p.seekTo(Duration(milliseconds: _range.start.round())).then((_) => p.play());
    }
  }

  void _seek(double ms) => _player?.seekTo(Duration(milliseconds: ms.round()));

  void _playClip() {
    _paused = false;
    _seek(_range.start);
    _player?.play();
  }

  /// Keeps the clip between half a second and ten seconds. [movedStart] says
  /// which handle the person moved, so the other one follows.
  RangeValues _fit(double start, double end, bool movedStart) {
    final max = _length.toDouble();
    start = start.clamp(0.0, max);
    end = end.clamp(0.0, max);
    final min = math.min(_minMs, max);
    if (movedStart) {
      start = math.min(start, max - min);
      end = end.clamp(start + min, math.min(start + _maxMs, max));
    } else {
      end = math.max(end, min);
      start = start.clamp(math.max(end - _maxMs, 0.0), end - min);
    }
    return RangeValues(start, end);
  }

  void _nudge({double start = 0, double end = 0}) {
    setState(() => _range = _fit(_range.start + start, _range.end + end, start != 0));
    if (start != 0) {
      _playClip();
    } else {
      _paused = false;
      _seek(math.max(_range.end - 1000, _range.start));
      _player?.play();
    }
  }

  @override
  void dispose() {
    if (_busy) _gif.cancel();
    _player?.removeListener(_keepInClip);
    _player?.dispose();
    try {
      _tmp?.deleteSync(recursive: true);
    } catch (_) {}
    super.dispose();
  }

  String _time(num ms) {
    final total = ms / 1000;
    final m = total ~/ 60;
    final s = total - m * 60;
    return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
  }

  Future<void> _run() async {
    _paused = true;
    _player?.pause();
    setState(() {
      _busy = true;
      _percent = 0;
      _error = null;
    });
    final item = widget.item;
    File? temp;
    try {
      final dir = await OutputLocation.resolve(item.parentPath, OutputKind.images);
      // Written to a hidden temporary file first, so a failed run leaves nothing behind.
      final work = File('$dir/.polo_gif_${DateTime.now().microsecondsSinceEpoch}.gif');
      temp = work;
      await _gif.make(
        input: _source,
        output: work.path,
        startMs: _range.start.round(),
        endMs: _range.end.round(),
        fps: _fps,
        maxSide: _side,
        onProgress: (p) {
          if (mounted) setState(() => _percent = p);
        },
      );
      final out = await FileService().uniquePath(dir, '${baseName(item.name)}.gif');
      final size = await work.length();
      await work.rename(out);
      temp = null;
      await OutputLocation.announce(out);
      _savedPath = out;
      _savedSize = size;
    } on MediaCancelled {
      // The person pressed Cancel.
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't make the GIF";
    } finally {
      try {
        if (temp != null && await temp.exists()) await temp.delete();
      } catch (_) {}
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _preview(ColorScheme scheme) {
    final p = _player;
    if (p == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: () {
        setState(() => _paused = !_paused);
        _paused ? p.pause() : p.play();
      },
      child: Container(
        height: 220,
        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p)),
            if (_paused)
              const Icon(Icons.play_circle_fill, color: Colors.white70, size: 56),
          ],
        ),
      ),
    );
  }

  Widget _edge(String label, double value, {required bool isStart}) {
    void step(double by) => isStart ? _nudge(start: by) : _nudge(end: by);
    return Row(
      children: [
        SizedBox(width: 44, child: Text(label)),
        Text(_time(value), style: const TextStyle(fontWeight: FontWeight.w600)),
        const Spacer(),
        IconButton(
          tooltip: '$label 0.5 seconds earlier',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: _busy ? null : () => step(-500),
        ),
        IconButton(
          tooltip: '$label 0.5 seconds later',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: _busy ? null : () => step(500),
        ),
      ],
    );
  }

  Widget _chips(String title, List<(int, String)> options, int value, ValueChanged<int> onPick) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final (v, label) in options)
                ChoiceChip(
                  label: Text(label),
                  selected: value == v,
                  onSelected: _busy ? null : (_) => setState(() => onPick(v)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Asks first, then stops the job. With [leave] the screen closes too.
  Future<void> _stop({bool leave = false}) async {
    if (!await confirmStop(context) || !mounted) return;
    if (_busy) _gif.cancel();
    if (leave) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurface.withValues(alpha: 0.6), fontSize: 12);
    final saved = _savedPath;
    final length = _range.end - _range.start;

    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stop(leave: true);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Video to GIF')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (saved != null) ...[
              SavedBanner(text: 'Saved ${saved.split('/').last} · ${formatBytes(_savedSize)}'),
              const SizedBox(height: 16),
              Image.file(File(saved), height: 260),
            ] else ...[
              Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 12),
              if (!_loaded)
                const Center(child: CircularProgressIndicator())
              else if (_length <= 0)
                Text("Polo can't read the length of this video.",
                    style: TextStyle(color: scheme.error))
              else ...[
                _preview(scheme),
                const SizedBox(height: 8),
                RangeSlider(
                  min: 0,
                  max: _length.toDouble(),
                  values: _range,
                  onChangeStart: _busy ? null : (_) {
                    _dragging = true;
                    _player?.pause();
                  },
                  onChanged: _busy
                      ? null
                      : (v) {
                          final movedStart = v.start != _range.start;
                          setState(() => _range = _fit(v.start, v.end, movedStart));
                          _seek(movedStart ? _range.start : _range.end);
                        },
                  onChangeEnd: _busy
                      ? null
                      : (_) {
                          _dragging = false;
                          _playClip();
                        },
                ),
                _edge('Start', _range.start, isStart: true),
                _edge('End', _range.end, isStart: false),
                Text('Clip length ${_time(length)} (10 seconds at most).', style: muted),
                const SizedBox(height: 8),
                CockpitPanel(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  title: 'GIF settings',
                  children: [
                    _chips('Size (longest side)', const [(240, 'Small'), (360, 'Medium'), (480, 'Large')],
                        _side, (v) => _side = v),
                    _chips('Frames a second', const [(8, '8'), (10, '10'), (15, '15')], _fps,
                        (v) => _fps = v),
                  ],
                ),
                Text('Longer, larger and smoother GIFs take more time and space.', style: muted),
              ],
            ],
            if (_busy) ...[
              const SizedBox(height: 20),
              LinearProgressIndicator(value: _percent == 0 ? null : _percent / 100),
              const SizedBox(height: 8),
              Text('Making the GIF… $_percent%', style: muted),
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
                        onPressed: !_loaded || _length <= 0 ? null : _run,
                        child: const Text('Make GIF'),
                      ),
          ),
        ),
      ),
    );
  }
}
