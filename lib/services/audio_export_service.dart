import 'package:flutter/services.dart';

import 'media_service.dart' show MediaCancelled;

/// Writes WAV, FLAC and OGG files with the phone's own codecs.
class AudioExportService {
  AudioExportService._();

  static const _channel = MethodChannel('com.aos.polo/audioexport');

  /// The extra formats this phone can write: 'wav', 'flac', 'ogg', and 'h265' for video.
  static Future<Set<String>> formats() async {
    try {
      final list = await _channel.invokeListMethod<String>('formats');
      return {...?list};
    } catch (_) {
      return {};
    }
  }

  static Future<void> convert({
    required String input,
    required String output,
    required String format,
    required void Function(int percent) onProgress,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') onProgress(call.arguments as int);
    });
    try {
      await _channel.invokeMethod<void>('convert', {
        'input': input,
        'output': output,
        'format': format,
      });
    } on PlatformException catch (e) {
      if (e.code == 'cancelled') throw const MediaCancelled();
      throw FormatException(
        e.code == 'noaudio' ? 'This file has no sound to save' : "Couldn't convert this file",
      );
    } on MissingPluginException {
      throw const FormatException('Conversion needs the latest Polo build');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  static Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } catch (_) {}
  }
}
