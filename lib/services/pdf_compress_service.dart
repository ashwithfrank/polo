import 'package:flutter/services.dart';

/// Makes a PDF smaller with Android's own tools. Nothing is uploaded.
class PdfCompressService {
  PdfCompressService._();

  static const _channel = MethodChannel('com.aos.polo/pdfcompress');

  static Future<void> compress(
    String input,
    String output, {
    required int dpi,
    required int quality,
    void Function(int page, int total)? onPage,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final args = call.arguments as Map;
        onPage?.call(args['page'] as int, args['total'] as int);
      }
    });
    try {
      await _channel.invokeMethod<void>('compress', {
        'input': input,
        'output': output,
        'dpi': dpi,
        'quality': quality,
      });
    } on PlatformException catch (e) {
      throw FormatException(switch (e.code) {
        'locked' => 'This PDF has a password. Unlock it first, then compress the copy.',
        'memory' => 'This PDF is too big for that level. Try Strong.',
        _ => "Couldn't compress this PDF",
      });
    } on MissingPluginException {
      throw const FormatException('This needs the latest Polo build');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }
}
