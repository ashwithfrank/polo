import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shows Markdown the way it is meant to look: headings, bold and italic,
/// lists, check boxes, quotes, code, tables and links. It is a small reader
/// for everyday .md files; pictures are shown as their description.
class MarkdownView extends StatefulWidget {
  const MarkdownView({super.key, required this.text, this.padding = const EdgeInsets.all(16)});

  final String text;
  final EdgeInsets padding;

  @override
  State<MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<MarkdownView> {
  final List<TapGestureRecognizer> _links = [];

  void _disposeLinks() {
    for (final r in _links) {
      r.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    _disposeLinks();
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodyMedium!.copyWith(height: 1.5, fontSize: 15);
    final blocks = _parse(widget.text);
    final children = <Widget>[];

    TextSpan inline(String text, TextStyle style) => TextSpan(
          children: _inline(text, style, scheme, _links, _open),
          style: style,
        );

    for (final b in blocks) {
      switch (b) {
        case _Heading h:
          final sizes = [28.0, 24.0, 20.0, 18.0, 16.0, 15.0];
          final style = base.copyWith(
            fontSize: sizes[h.level - 1],
            fontWeight: FontWeight.w700,
            height: 1.3,
          );
          children.add(Padding(
            padding: EdgeInsets.only(top: h.level <= 2 ? 18 : 12, bottom: 6),
            child: SelectableText.rich(inline(h.text, style)),
          ));
          if (h.level <= 2) children.add(Divider(height: 1, color: scheme.outlineVariant));
        case _Paragraph p:
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SelectableText.rich(inline(p.text, base)),
          ));
        case _Quote q:
          children.add(Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: scheme.primary, width: 3)),
            ),
            child: SelectableText.rich(
              inline(q.text, base.copyWith(color: scheme.onSurface.withValues(alpha: 0.75))),
            ),
          ));
        case _Code c:
          children.add(Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                c.text,
                style: base.copyWith(fontFamily: 'monospace', fontSize: 13, height: 1.4),
              ),
            ),
          ));
        case _Rule():
          children.add(const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider()));
        case _Item i:
          children.add(Padding(
            padding: EdgeInsets.only(left: 4.0 + i.depth * 20, top: 2, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: i.checked != null ? 26 : 22,
                  child: i.checked != null
                      ? Icon(
                          i.checked! ? Icons.check_box : Icons.check_box_outline_blank,
                          size: 18,
                          color: scheme.primary,
                        )
                      : Text(i.marker, style: base),
                ),
                Expanded(child: SelectableText.rich(inline(i.text, base))),
              ],
            ),
          ));
        case _Table t:
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder.all(color: scheme.outlineVariant),
                children: [
                  for (var r = 0; r < t.rows.length; r++)
                    TableRow(
                      decoration: r == 0 ? BoxDecoration(color: scheme.surfaceContainerHighest) : null,
                      children: [
                        for (var c = 0; c < t.columns; c++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Text.rich(
                              inline(
                                c < t.rows[r].length ? t.rows[r][c] : '',
                                r == 0 ? base.copyWith(fontWeight: FontWeight.w700) : base,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ));
      }
    }

    return Scrollbar(
      child: ListView(
        padding: widget.padding,
        children: children,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Blocks
// -----------------------------------------------------------------------------

sealed class _Block {}

class _Heading extends _Block {
  _Heading(this.level, this.text);
  final int level;
  final String text;
}

class _Paragraph extends _Block {
  _Paragraph(this.text);
  final String text;
}

class _Quote extends _Block {
  _Quote(this.text);
  final String text;
}

class _Code extends _Block {
  _Code(this.text);
  final String text;
}

class _Rule extends _Block {}

class _Item extends _Block {
  _Item(this.marker, this.text, this.depth, this.checked);
  final String marker;
  final String text;
  final int depth;
  final bool? checked;
}

class _Table extends _Block {
  _Table(this.rows) : columns = rows.fold(0, (m, r) => r.length > m ? r.length : m);
  final List<List<String>> rows;
  final int columns;
}

final _headingRe = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _ruleRe = RegExp(r'^\s{0,3}([-*_])(\s*\1){2,}\s*$');
final _bulletRe = RegExp(r'^(\s*)([-*+])\s+(.*)$');
final _numberRe = RegExp(r'^(\s*)(\d{1,9})[.)]\s+(.*)$');
final _taskRe = RegExp(r'^\[([ xX])\]\s+(.*)$');
final _tableSepRe = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');

List<String> _cells(String line) {
  var t = line.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|')) t = t.substring(0, t.length - 1);
  return [for (final c in t.split('|')) c.trim()];
}

List<_Block> _parse(String text) {
  final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final out = <_Block>[];
  final para = <String>[];

  void flush() {
    if (para.isNotEmpty) {
      out.add(_Paragraph(para.join(' ')));
      para.clear();
    }
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    final trimmed = line.trim();

    // Front matter at the very top.
    if (i == 0 && trimmed == '---') {
      var end = -1;
      for (var j = 1; j < lines.length && j < 60; j++) {
        if (lines[j].trim() == '---') {
          end = j;
          break;
        }
      }
      if (end > 0) {
        out.add(_Code(lines.sublist(1, end).join('\n')));
        i = end + 1;
        continue;
      }
    }

    // Fenced code.
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      flush();
      final fence = trimmed.substring(0, 3);
      final code = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith(fence)) {
        code.add(lines[i]);
        i++;
      }
      i++;
      out.add(_Code(code.join('\n')));
      continue;
    }

    if (trimmed.isEmpty) {
      flush();
      i++;
      continue;
    }

    final h = _headingRe.firstMatch(trimmed);
    if (h != null) {
      flush();
      out.add(_Heading(h.group(1)!.length, h.group(2)!));
      i++;
      continue;
    }

    // A line followed by === is a big heading.
    if (para.length == 1 && RegExp(r'^=+\s*$').hasMatch(trimmed)) {
      out.add(_Heading(1, para.removeLast()));
      i++;
      continue;
    }

    if (_ruleRe.hasMatch(line)) {
      flush();
      out.add(_Rule());
      i++;
      continue;
    }

    if (trimmed.startsWith('>')) {
      flush();
      final quote = <String>[];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        quote.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
        i++;
      }
      out.add(_Quote(quote.join(' ')));
      continue;
    }

    // Table: a row with pipes followed by a separator row.
    if (line.contains('|') && i + 1 < lines.length && _tableSepRe.hasMatch(lines[i + 1]) && lines[i + 1].contains('-')) {
      flush();
      final rows = <List<String>>[_cells(line)];
      i += 2;
      while (i < lines.length && lines[i].contains('|') && lines[i].trim().isNotEmpty) {
        rows.add(_cells(lines[i]));
        i++;
      }
      out.add(_Table(rows));
      continue;
    }

    final bullet = _bulletRe.firstMatch(line);
    final number = bullet == null ? _numberRe.firstMatch(line) : null;
    if (bullet != null || number != null) {
      flush();
      final m = bullet ?? number!;
      final indent = m.group(1)!.replaceAll('\t', '    ').length;
      var body = m.group(3)!;
      bool? checked;
      final task = _taskRe.firstMatch(body);
      if (task != null) {
        checked = task.group(1) != ' ';
        body = task.group(2)!;
      }
      out.add(_Item(
        bullet != null ? '•' : '${m.group(2)}.',
        body,
        (indent ~/ 2).clamp(0, 6),
        checked,
      ));
      i++;
      continue;
    }

    para.add(trimmed);
    i++;
  }
  flush();
  return out;
}

// -----------------------------------------------------------------------------
// Inline text
// -----------------------------------------------------------------------------

final _inlineRe = RegExp(
  r'(`[^`\n]+`)'
  r'|(\*\*[^*\n]+?\*\*|__[^_\n]+?__)'
  r'|(~~[^~\n]+?~~)'
  r'|(!\[[^\]\n]*\]\([^)\n]*\))'
  r'|(\[[^\]\n]+\]\([^)\n]+\))'
  r'|(\*[^*\s][^*\n]*?\*|(?<![A-Za-z0-9])_[^_\s][^_\n]*?_(?![A-Za-z0-9]))'
  r'|(https?://[^\s<>)]+)',
);

List<InlineSpan> _inline(
  String text,
  TextStyle style,
  ColorScheme scheme,
  List<TapGestureRecognizer> links,
  void Function(String url) open,
) {
  final spans = <InlineSpan>[];
  var pos = 0;

  InlineSpan link(String label, String url) {
    final r = TapGestureRecognizer()..onTap = () => open(url);
    links.add(r);
    return TextSpan(
      text: label,
      style: style.copyWith(color: scheme.primary, decoration: TextDecoration.underline),
      recognizer: r,
    );
  }

  for (final m in _inlineRe.allMatches(text)) {
    if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start)));
    final s = m.group(0)!;
    if (m.group(1) != null) {
      spans.add(TextSpan(
        text: s.substring(1, s.length - 1),
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: (style.fontSize ?? 15) - 1,
          backgroundColor: scheme.surfaceContainerHighest,
        ),
      ));
    } else if (m.group(2) != null) {
      spans.add(TextSpan(
        children: _inline(s.substring(2, s.length - 2), style.copyWith(fontWeight: FontWeight.w700), scheme, links, open),
      ));
    } else if (m.group(3) != null) {
      spans.add(TextSpan(
        children: _inline(s.substring(2, s.length - 2), style.copyWith(decoration: TextDecoration.lineThrough), scheme, links, open),
      ));
    } else if (m.group(4) != null) {
      final alt = RegExp(r'!\[([^\]]*)\]').firstMatch(s)!.group(1)!;
      spans.add(TextSpan(
        text: alt.isEmpty ? '[picture]' : '[picture: $alt]',
        style: TextStyle(fontStyle: FontStyle.italic, color: scheme.onSurface.withValues(alpha: 0.6)),
      ));
    } else if (m.group(5) != null) {
      final parts = RegExp(r'\[([^\]]+)\]\(([^)]+)\)').firstMatch(s)!;
      spans.add(link(parts.group(1)!, parts.group(2)!.split(' ').first));
    } else if (m.group(6) != null) {
      spans.add(TextSpan(
        children: _inline(s.substring(1, s.length - 1), style.copyWith(fontStyle: FontStyle.italic), scheme, links, open),
      ));
    } else if (m.group(7) != null) {
      spans.add(link(s, s));
    }
    pos = m.end;
  }
  if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
  return spans;
}
