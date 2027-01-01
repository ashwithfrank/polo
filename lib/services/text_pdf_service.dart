import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'file_service.dart';
import './output_location.dart';

enum TextPageSize { a4, a5, letter }

extension TextPageSizeX on TextPageSize {
  String get label => switch (this) {
        TextPageSize.a4 => 'A4',
        TextPageSize.a5 => 'A5',
        TextPageSize.letter => 'Letter',
      };

  /// Portrait width and height in PDF points.
  (int, int) get points => switch (this) {
        TextPageSize.a4 => (595, 842),
        TextPageSize.a5 => (420, 595),
        TextPageSize.letter => (612, 792),
      };
}

/// Turns plain text or Markdown into a PDF. Android draws the pages with the
/// phone's own fonts, so Kannada, Hindi and other scripts come out properly.
class TextPdfService {
  TextPdfService(this._files);

  final FileService _files;

  static const _channel = MethodChannel('com.aos.polo/textpdf');

  Future<String> create({
    required String text,
    required bool markdown,
    required TextPageSize size,
    required bool landscape,
    required double fontSize,
    required String dir,
    required String fileName,
  }) async {
    final outPath = await _files.uniquePath(
        await OutputLocation.resolve(dir, OutputKind.documents), fileName);
    final blocks = await Isolate.run(() => _blocks(text, markdown, fontSize));
    final (w, h) = size.points;

    // Written under a hidden name first, so a failure leaves no broken PDF.
    final temp = File(
        '${File(outPath).parent.path}/.polo_text_${DateTime.now().microsecondsSinceEpoch}.pdf');
    try {
      await _channel.invokeMethod<void>('create', {
        'blocks': blocks,
        'output': temp.path,
        'width': landscape ? h : w,
        'height': landscape ? w : h,
        'size': fontSize,
      });
      await temp.rename(outPath);
    } on PlatformException catch (e) {
      throw FormatException(e.code == 'too_long'
          ? 'This text is too long for one PDF'
          : "Couldn't create the PDF");
    } on MissingPluginException {
      throw const FormatException('This needs the latest Polo build');
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    return outPath;
  }
}

typedef _Block = Map<String, Object>;

List<_Block> _blocks(String raw, bool markdown, double size) {
  final text = raw.replaceAll('\r', '').replaceAll('\t', '    ');
  return markdown ? _markdown(text, size) : _plain(text, size);
}

Map<String, Object> _span(
  String text, {
  bool bold = false,
  bool italic = false,
  bool mono = false,
  bool link = false,
}) =>
    {'text': text, 'bold': bold, 'italic': italic, 'mono': mono, 'link': link};

_Block _space(double height) => {'type': 'space', 'height': height};

_Block _textBlock(
  List<Map<String, Object>> spans, {
  double scale = 1,
  double indent = 0,
  double before = 0,
  double after = 0,
  String? marker,
  bool quote = false,
  bool code = false,
}) =>
    {
      'type': 'text',
      'spans': spans,
      'scale': scale,
      'indent': indent,
      'before': before,
      'after': after,
      'marker': ?marker,
      'quote': quote,
      'code': code,
    };

List<_Block> _plain(String text, double size) => [
      for (final line in text.split('\n'))
        line.isEmpty ? _space(size * 1.2) : _textBlock([_span(line)]),
    ];

const _headingScale = [2.0, 1.6, 1.35, 1.2, 1.1, 1.0];

List<_Block> _markdown(String text, double size) {
  final blocks = <_Block>[];
  final paragraph = <String>[];
  final code = <String>[];
  var inCode = false;

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    blocks.add(_textBlock(_inline(paragraph.join(' ')), after: 6));
    paragraph.clear();
  }

  for (final line in text.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      if (inCode) {
        blocks.add(_codeBlock(code));
        code.clear();
        inCode = false;
      } else {
        flushParagraph();
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      code.add(line);
      continue;
    }
    if (line.trim().isEmpty) {
      flushParagraph();
      continue;
    }

    final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
    if (heading != null) {
      flushParagraph();
      final level = heading[1]!.length;
      blocks.add(_textBlock(
        _inline(heading[2]!, bold: true),
        scale: _headingScale[level - 1],
        before: 8,
        after: 4,
      ));
      continue;
    }

    if (RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$').hasMatch(line)) {
      flushParagraph();
      blocks.add({'type': 'rule'});
      continue;
    }

    final bullet = RegExp(r'^(\s*)[-*+]\s+(.*)$').firstMatch(line);
    final numbered = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$').firstMatch(line);
    if (bullet != null || numbered != null) {
      flushParagraph();
      final indent = ((bullet ?? numbered)![1]!.length ~/ 2) * 14.0;
      final marker = bullet != null ? '•' : '${numbered![2]}.';
      final body = bullet != null ? bullet[2]! : numbered![3]!;
      blocks.add(_textBlock(_inline(body), indent: indent, marker: marker, after: 3));
      continue;
    }

    final quote = RegExp(r'^>\s?(.*)$').firstMatch(line);
    if (quote != null) {
      flushParagraph();
      blocks.add(_textBlock(_inline(quote[1]!, italic: true), quote: true, after: 4));
      continue;
    }

    paragraph.add(line.trim());
  }

  if (inCode && code.isNotEmpty) blocks.add(_codeBlock(code));
  flushParagraph();
  return blocks;
}

_Block _codeBlock(List<String> lines) => _textBlock(
      [_span(lines.join('\n'), mono: true)],
      scale: 0.9,
      code: true,
      after: 8,
    );

/// Bold, italic, `code` and [links](url) inside one line of text.
List<Map<String, Object>> _inline(String text, {bool bold = false, bool italic = false}) {
  final pattern = RegExp(
    r'(\*\*[^*]+\*\*|__[^_]+__|\*[^*\s][^*]*\*|_[^_\s][^_]*_|`[^`]+`|\[[^\]]+\]\([^)]+\))',
  );

  Map<String, Object> span(String t, {bool b = false, bool i = false, bool mono = false, bool link = false}) =>
      _span(t, bold: bold || b, italic: italic || i, mono: mono, link: link);

  final spans = <Map<String, Object>>[];
  var at = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > at) spans.add(span(text.substring(at, m.start)));
    final token = m[0]!;
    if (token.startsWith('**') || token.startsWith('__')) {
      spans.add(span(token.substring(2, token.length - 2), b: true));
    } else if (token.startsWith('`')) {
      spans.add(span(token.substring(1, token.length - 1), mono: true));
    } else if (token.startsWith('[')) {
      spans.add(span(token.substring(1, token.indexOf(']')), link: true));
    } else {
      spans.add(span(token.substring(1, token.length - 1), i: true));
    }
    at = m.end;
  }
  if (at < text.length) spans.add(span(text.substring(at)));
  return spans;
}
