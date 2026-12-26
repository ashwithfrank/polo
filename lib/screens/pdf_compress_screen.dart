import 'dart:io';

import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../services/file_service.dart';
import '../services/output_location.dart';
import '../services/pdf_compress_service.dart';
import '../utils/format.dart';
import '../widgets/cockpit.dart';
import '../widgets/pdf_result.dart';
import '../widgets/progress_dialog.dart';

enum _Level {
  light('Light', 'Sharp pages, smaller saving', 150, 80),
  medium('Medium', 'Good for reading and sharing', 120, 65),
  strong('Strong', 'Smallest file, softer pages', 90, 50);

  const _Level(this.label, this.hint, this.dpi, this.quality);
  final String label;
  final String hint;
  final int dpi;
  final int quality;
}

/// Saves a smaller copy of a PDF. The original is never changed.
class PdfCompressScreen extends StatefulWidget {
  const PdfCompressScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<PdfCompressScreen> createState() => _PdfCompressScreenState();
}

class _PdfCompressScreenState extends State<PdfCompressScreen> {
  _Level _level = _Level.medium;
  String? _error;
  bool _busy = false;
  String? _savedPath;
  int _oldSize = 0;
  int _newSize = 0;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final item = widget.item;
    final detail = ValueNotifier<String>('');
    File? temp;
    try {
      final dir = await OutputLocation.resolve(item.parentPath, OutputKind.documents);
      // Written to a hidden temporary file first, so a failed run leaves nothing behind.
      final work = File('$dir/.polo_compress_${DateTime.now().microsecondsSinceEpoch}.pdf');
      temp = work;
      if (!mounted) return;
      await runWithProgress(
        context,
        'Compressing…',
        () => PdfCompressService.compress(
          item.path,
          work.path,
          dpi: _level.dpi,
          quality: _level.quality,
          onPage: (page, total) => detail.value = 'Page $page of $total',
        ),
        detail: detail,
      );

      final before = await File(item.path).length();
      final after = await work.length();
      // Not worth a second copy unless it saves at least 5%.
      if (after >= before * 0.95) {
        _error = _level == _Level.strong
            ? "This PDF is already small, so there's nothing to gain. No file was saved."
            : "This level doesn't make it smaller. Try a stronger one. No file was saved.";
      } else {
        final out = await FileService()
            .uniquePath(dir, '${baseName(item.name)} (compressed).pdf');
        await work.rename(out);
        temp = null;
        await OutputLocation.announce(out);
        _savedPath = out;
        _oldSize = before;
        _newSize = after;
      }
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't compress this PDF";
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

    return Scaffold(
      appBar: AppBar(title: const Text('Compress PDF')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (saved != null) ...[
            SavedBanner(text: 'Saved ${saved.split('/').last}'),
            const SizedBox(height: 12),
            Text(
              '${formatBytes(_oldSize)} → ${formatBytes(_newSize)} '
              '(${(100 - _newSize * 100 / _oldSize).round()}% smaller)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.compress, color: Colors.red, size: 22),
            ),
            title: Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: widget.item.size > 0 ? Text(formatBytes(widget.item.size)) : null,
          ),
          if (saved == null) ...[
            CockpitPanel(
              margin: const EdgeInsets.symmetric(vertical: 8),
              title: 'How much',
              children: [
                for (final level in _Level.values)
                  LightChoiceRow(
                    title: level.label,
                    subtitle: level.hint,
                    selected: _level == level,
                    onTap: () {
                      if (_busy) return;
                      setState(() {
                        _level = level;
                        _error = null;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Pages become pictures, so text can no longer be selected or searched and '
              'links stop working. Best for scanned documents. The original is not changed.',
              style: muted,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: saved != null
              ? SavedActions(openPath: saved)
              : FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _busy ? null : _run,
                  child: Text(_busy ? 'Working…' : 'Compress a copy'),
                ),
        ),
      ),
    );
  }
}
