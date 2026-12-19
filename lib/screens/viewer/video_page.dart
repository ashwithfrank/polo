import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../models/file_item.dart';
import '../../services/mp4_repair.dart';
import '../../services/subtitle_service.dart';
import '../../widgets/video_track_sheets.dart';
import '../pick_files_screen.dart';
import '../../widgets/open_external.dart';
import '../../widgets/polo_message.dart';
import '../../widgets/progress_dialog.dart';
import 'player_bits.dart';

class VideoPage extends StatefulWidget {
  const VideoPage({super.key, required this.item, required this.onControlsChanged});

  final FileItem item;

  /// Called when the controls show or hide, so the viewer can hide its top bar
  /// and the system bars along with them.
  final ValueChanged<bool> onControlsChanged;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> with WidgetsBindingObserver {
  late VideoPlayerController _controller;
  bool _ready = false;
  bool _failed = false;
  bool _showControls = true;
  Timer? _hideTimer;

  // The "+10s" / "-10s" flash after a double tap.
  String? _seekHint;
  Alignment _seekHintAt = Alignment.center;
  Timer? _hintTimer;
  Offset _lastTap = Offset.zero;
  bool _warnedSeek = false;
  bool _repaired = false;
  final _subs = SubtitleSettings();
  bool _autoSubsDone = false;

  static const _orientationChannel = MethodChannel('com.aos.polo/orientation');

  static final _cacheDir = Directory('${Directory.systemTemp.path}/polo_video');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open(widget.item.path);
  }

  /// Starts playing [path]. After a repair it carries on from [resumeAt].
  void _open(String path, {Duration? resumeAt}) {
    final controller = VideoPlayerController.file(File(path));
    _controller = controller;
    controller.addListener(_onPlayerChanged);
    controller.initialize().then((_) async {
      if (!mounted) return;
      if (resumeAt != null) await controller.seekTo(resumeAt);
      if (!mounted) return;
      setState(() => _ready = true);
      controller.play();
      _applySubtitles(controller);
      _scheduleHide();
      // A fragmented MP4 can't be skipped around even when it shows a length,
      // so check the file itself and fix it before anyone tries to seek.
      if (resumeAt == null) _checkOnOpen();
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  /// Puts the chosen subtitle file on [controller]. On the first start it
  /// looks for a file with the same name next to the video, like VLC does.
  Future<void> _applySubtitles(VideoPlayerController controller) async {
    if (!_autoSubsDone) {
      _autoSubsDone = true;
      final near = SubtitleService.findNear(widget.item.path);
      if (near.isNotEmpty) {
        _subs.path = near.first.path;
      } else {
        // No file next to the video: use the first subtitle inside it, if any.
        final inside = await SubtitleService.embeddedTracks(widget.item.path);
        if (inside.isNotEmpty && mounted) {
          final p = await SubtitleService.extractEmbedded(widget.item.path, inside.first);
          if (p != null) _subs.path = p;
        }
      }
    }
    final path = _subs.path;
    if (path == null) return;
    await _loadSubtitle(path, controller: controller, quiet: true);
  }

  Future<bool> _loadSubtitle(String path, {VideoPlayerController? controller, bool quiet = false}) async {
    final c = controller ?? _controller;
    try {
      await c.setClosedCaptionFile(SubtitleService.load(path));
      c.setCaptionOffset(-_subs.delay);
      _subs.path = path;
      _subs.enabled = true;
      if (mounted) {
        setState(() {});
        if (!quiet) showPoloMessage(context, 'Subtitles: ${SubtitleService.fileName(path)}');
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _pickSubtitleFile() async {
    final picked = await Navigator.of(context).push<List<FileItem>>(
      MaterialPageRoute(
        builder: (_) => PickFilesScreen(
          title: 'Choose a subtitle file',
          single: true,
          accepts: (item) => SubtitleService.isSubtitle(item.name),
        ),
      ),
    );
    if (picked == null || picked.isEmpty) return null;
    return picked.first.path;
  }

  Future<bool> _loadEmbedded(EmbeddedSub track) async {
    final p = await SubtitleService.extractEmbedded(widget.item.path, track);
    if (p == null) return false;
    return _loadSubtitle(p);
  }

  Future<void> _openSubtitleSheet() async {
    _hideTimer?.cancel();
    final embedded = await SubtitleService.embeddedTracks(widget.item.path);
    if (!mounted) return;
    await showSubtitleSheet(
      context,
      videoPath: widget.item.path,
      settings: _subs,
      onLoad: _loadSubtitle,
      onChanged: () {
        _controller.setCaptionOffset(-_subs.delay);
        if (mounted) setState(() {});
      },
      onPickFile: _pickSubtitleFile,
      embedded: embedded,
      onLoadEmbedded: _loadEmbedded,
    );
    if (mounted) _scheduleHide();
  }

  Future<void> _openAudioSheet() async {
    _hideTimer?.cancel();
    await showAudioSheet(context, _controller);
    if (mounted) _scheduleHide();
  }

  void _onPlayerChanged() {
    // Bring the controls back when the video ends.
    if (hasFinished(_controller.value) && !_showControls && mounted) {
      _setControls(true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _controller.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    _controller.removeListener(_onPlayerChanged);
    _controller.dispose();
    try {
      if (_cacheDir.existsSync()) _cacheDir.deleteSync(recursive: true);
    } catch (_) {}
    SubtitleService.clearEmbedded();
    _orientationChannel.invokeMethod<void>('set', {'mode': 'auto'}).catchError((Object _) {});
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _setControls(bool visible) {
    if (visible == _showControls) return;
    setState(() => _showControls = visible);
    widget.onControlsChanged(visible);
    if (visible) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _controller.value.isPlaying) _setControls(false);
    });
  }

  void _togglePlay() {
    final v = _controller.value;
    if (hasFinished(v)) {
      _controller.seekTo(Duration.zero);
      _controller.play();
    } else if (v.isPlaying) {
      _controller.pause();
      _hideTimer?.cancel();
    } else {
      _controller.play();
      _scheduleHide();
    }
  }

  Future<void> _seekBy(int seconds) async {
    final v = _controller.value;
    // Without a known length the player can't jump at all (it would go back
    // to the start), so offer the fix instead.
    if (!hasKnownLength(v)) {
      _warnedSeek = false; // show the offer again if it was dismissed
      _seekFailed();
      return;
    }
    var target = v.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > v.duration) target = v.duration;
    if (_showControls) _scheduleHide();
    if (!await seekChecked(_controller, target)) _seekFailed();
  }

  /// Runs once when a video opens. A fragmented MP4 is fixed right away, so
  /// skipping works from the first second. Anything else is left alone.
  Future<void> _checkOnOpen() async {
    var fixable = false;
    try {
      fixable = await Mp4Repair.needsRepair(widget.item.path);
    } catch (_) {}
    if (!mounted || _repaired) return;
    if (fixable) {
      _warnedSeek = true;
      await _repair();
    } else if (!hasKnownLength(_controller.value)) {
      _seekFailed();
    }
  }

  /// The player can't jump around in this video. If the file is a fragmented
  /// MP4, Polo fixes it by itself. Otherwise it suggests another app.
  Future<void> _seekFailed() async {
    if (!mounted || _warnedSeek || _repaired) return;
    _warnedSeek = true;

    var fixable = false;
    try {
      fixable = await Mp4Repair.needsRepair(widget.item.path);
    } catch (_) {}
    if (!mounted) return;

    if (fixable) {
      // Fix it automatically, no need to ask.
      await _repair();
    } else {
      showPoloMessage(
        context,
        "Skipping around doesn't work in Polo for this video",
        actionLabel: 'Open in another app',
        onAction: () => openExternally(context, widget.item),
      );
    }
  }

  /// Makes a seekable copy in the cache (the original is never changed) and
  /// carries on playing from the same place.
  Future<void> _repair() async {
    final position = _controller.value.position;
    _controller.pause();
    await _cacheDir.create(recursive: true);
    if (!mounted) return;
    final out = '${_cacheDir.path}/video.mp4';

    final String? error;
    try {
      error = await runWithProgress(
        context,
        'Making the video seekable…',
            () => Mp4Repair.makeSeekable(widget.item.path, out),
      );
    } catch (_) {
      if (mounted) showPoloMessage(context, "Couldn't fix this video");
      return;
    }
    if (!mounted) return;
    if (error != null) {
      showPoloMessage(context, error);
      return;
    }

    _repaired = true;
    setState(() => _ready = false);
    final old = _controller;
    await WidgetsBinding.instance.endOfFrame;
    old.removeListener(_onPlayerChanged);
    await old.dispose();
    if (!mounted) return;
    _open(out, resumeAt: position);
  }

  void _doubleTap(double width) {
    // Left third goes back, right third goes forward, the middle toggles play.
    final x = _lastTap.dx;
    if (x < width / 3) {
      _flashHint('-10s', Alignment.centerLeft);
      _seekBy(-10);
    } else if (x > width * 2 / 3) {
      _flashHint('+10s', Alignment.centerRight);
      _seekBy(10);
    } else {
      _togglePlay();
    }
  }

  void _flashHint(String text, Alignment at) {
    _hintTimer?.cancel();
    setState(() {
      _seekHint = text;
      _seekHintAt = at;
    });
    _hintTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _seekHint = null);
    });
  }

  /// Switches between portrait and landscape. The screen looks at how the
  /// phone is turned (sensor landscape), so it picks landscape left or right
  /// by itself and follows if the phone is turned the other way.
  Future<void> _rotate() async {
    final toLandscape = MediaQuery.orientationOf(context) != Orientation.landscape;
    try {
      await _orientationChannel.invokeMethod<void>('set', {
        'mode': toLandscape ? 'landscape' : 'portrait',
      });
    } on MissingPluginException {
      // An older build without the native part: use Flutter's own switch.
      await SystemChrome.setPreferredOrientations(
        toLandscape
            ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
            : [DeviceOrientation.portraitUp],
      );
    } on PlatformException {
      // Leave the screen as it is.
    }
    if (mounted) _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return PlaybackError(
        light: true,
        onOpenExternally: () => openExternally(context, widget.item),
      );
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }

    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _setControls(!_showControls),
        onDoubleTapDown: (d) => _lastTap = d.localPosition,
        onDoubleTap: () => _doubleTap(box.maxWidth),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: VideoPlayer(_controller),
              ),
            ),
            // Buffering spinner.
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _controller,
              builder: (_, v, _) => v.isBuffering
                  ? const Center(child: CircularProgressIndicator())
                  : const SizedBox.shrink(),
            ),
            // Subtitles, drawn by Polo so the size can be changed.
            if (_subs.enabled && _subs.path != null)
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: _controller,
                builder: (_, v, _) {
                  final text = v.caption.text;
                  if (text.isEmpty) return const SizedBox.shrink();
                  return Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 0, 24, _showControls ? 96 : 28),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          text,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: _subs.size, height: 1.25),
                        ),
                      ),
                    ),
                  );
                },
              ),
            if (_seekHint != null)
              Align(
                alignment: _seekHintAt,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _seekHint!,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            // Controls: fade in and out, and don't catch taps while hidden.
            IgnorePointer(
              ignoring: !_showControls,
              child: AnimatedOpacity(
                opacity: _showControls ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: _buildControls(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls(BuildContext context) {
    return Container(
      color: Colors.black38,
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 36,
                  color: Colors.white,
                  icon: const Icon(Icons.replay_10),
                  onPressed: () => _seekBy(-10),
                ),
                const SizedBox(width: 16),
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _controller,
                  builder: (_, v, _) => IconButton.filled(
                    iconSize: 44,
                    icon: Icon(
                      hasFinished(v)
                          ? Icons.replay
                          : v.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                    onPressed: _togglePlay,
                  ),
                ),
                const SizedBox(width: 16),
                IconButton(
                  iconSize: 36,
                  color: Colors.white,
                  icon: const Icon(Icons.forward_10),
                  onPressed: () => _seekBy(10),
                ),
              ],
            ),
            const Spacer(),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    color: Colors.white,
                    tooltip: 'Audio track',
                    icon: const Icon(Icons.audiotrack_outlined),
                    onPressed: _openAudioSheet,
                  ),
                  IconButton(
                    color: (_subs.enabled && _subs.path != null)
                        ? Theme.of(context).colorScheme.primary
                        : Colors.white,
                    tooltip: 'Subtitles',
                    icon: const Icon(Icons.subtitles_outlined),
                    onPressed: _openSubtitleSheet,
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 4, 4),
              child: Row(
                children: [
                  Expanded(child: SeekBar(controller: _controller, color: Colors.white, onSeekFailed: _seekFailed)),
                  SpeedMenu(controller: _controller, color: Colors.white),
                  ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: _controller,
                    builder: (_, v, _) => IconButton(
                      color: v.isLooping ? Theme.of(context).colorScheme.primary : Colors.white,
                      tooltip: 'Repeat',
                      icon: Icon(v.isLooping ? Icons.repeat_on_outlined : Icons.repeat),
                      onPressed: () => _controller.setLooping(!v.isLooping),
                    ),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: 'Rotate',
                    icon: const Icon(Icons.screen_rotation_outlined),
                    onPressed: _rotate,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}