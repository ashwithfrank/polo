import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import 'media_service.dart' show MediaCancelled;

/// Turns a short piece of a video into a GIF, all on the phone.
class GifService {
  static const _channel = MethodChannel('com.aos.polo/gif');

  bool _cancelled = false;
  Isolate? _isolate;
  ReceivePort? _port;
  Completer<void>? _encoding;

  /// Writes a GIF to [output]. [onProgress] gets 0 to 100.
  Future<void> make({
    required String input,
    required String output,
    required int startMs,
    required int endMs,
    required int fps,
    required int maxSide,
    required void Function(int percent) onProgress,
  }) async {
    _cancelled = false;
    final dir = await Directory.systemTemp.createTemp('polo_gif');
    final count = ((endMs - startMs) * fps / 1000).round().clamp(2, 10 * fps);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        // Reading frames is the first half of the work.
        onProgress(((call.arguments as int) * 50 / count).round().clamp(0, 50));
      }
    });
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('frames', {
        'input': input,
        'outDir': dir.path,
        'startMs': startMs,
        'count': count,
        'fps': fps,
        'maxSide': maxSide,
      });
      if (_cancelled) throw const MediaCancelled();
      final frames = info?['frames'] as int? ?? 0;
      if (frames == 0) throw const FormatException("Couldn't read pictures from this video");
      await _encode(
        dir.path,
        output,
        info!['width'] as int,
        info['height'] as int,
        frames,
        fps,
        (done) => onProgress(50 + (done * 50 / frames).round()),
      );
    } on PlatformException {
      throw const FormatException("Couldn't read pictures from this video");
    } on MissingPluginException {
      throw const FormatException('This needs the latest Polo build');
    } finally {
      _channel.setMethodCallHandler(null);
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _encode(String dir, String output, int width, int height, int frames, int fps,
      void Function(int done) onFrame) async {
    final port = ReceivePort();
    final done = Completer<void>();
    _port = port;
    _encoding = done;
    port.listen((message) {
      if (done.isCompleted) return;
      if (message is int) {
        onFrame(message);
      } else if (message == 'ok') {
        done.complete();
      } else {
        done.completeError(const FormatException("Couldn't make the GIF. Try a smaller size."));
      }
    });
    try {
      _isolate = await Isolate.spawn(
        _encodeEntry,
        (port.sendPort, dir, output, width, height, frames, fps),
        onError: port.sendPort,
        onExit: port.sendPort,
      );
      if (_cancelled) cancel();
      await done.future;
    } finally {
      port.close();
      _isolate = null;
      _port = null;
      _encoding = null;
    }
  }

  void cancel() {
    _cancelled = true;
    _channel.invokeMethod<void>('cancel').catchError((_) {});
    _isolate?.kill(priority: Isolate.immediate);
    final done = _encoding;
    if (done != null && !done.isCompleted) {
      done.completeError(const MediaCancelled());
      _port?.close();
    }
  }
}

void _encodeEntry((SendPort, String, String, int, int, int, int) args) {
  final (port, dir, output, width, height, frames, fps) = args;
  final encoder = img.GifEncoder(repeat: 0, samplingFactor: 20);
  for (var i = 0; i < frames; i++) {
    final file = File('$dir/$i.rgba');
    final bytes = file.readAsBytesSync();
    file.deleteSync();
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: bytes.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    // GIF timing is in hundredths of a second; spread the rounding across frames.
    final delay = ((i + 1) * 100 / fps).round() - (i * 100 / fps).round();
    encoder.addFrame(image, duration: delay);
    port.send(i + 1);
  }
  final gif = encoder.finish();
  if (gif == null) throw StateError('no frames');
  File(output).writeAsBytesSync(gif, flush: true);
  port.send('ok');
}
