import 'dart:io';

import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../services/file_service.dart';
import '../services/media_service.dart';
import '../services/output_location.dart';
import '../utils/format.dart';
import '../widgets/confirm_stop.dart';
import '../widgets/pdf_result.dart';
import 'pick_files_screen.dart';

/// Puts several videos, or several songs, one after another in the order shown.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, required this.files, required this.video});

  final List<FileItem> files;
  final bool video;

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  late final List<FileItem> _files = List.of(widget.files);
  final _name = TextEditingController(text: 'Joined');

  bool _busy = false;
  int _percent = 0;
  String? _nameError;
  String? _error;
  String? _saved;
  int _savedSize = 0;

  bool get _video => widget.video;
  String get _extension => _video ? 'mp4' : 'm4a';
  String get _things => _video ? 'videos' : 'audio files';

  @override
  void dispose() {
    if (_busy) MediaService.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final kind = _video ? FileKind.video : FileKind.audio;
    final picked = await Navigator.of(context).push<List<FileItem>>(
      MaterialPageRoute(
        builder: (_) => PickFilesScreen(
          title: 'Add $_things',
          accepts: (i) => !i.isDirectory && i.kind == kind,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _error = null;
      for (final f in picked) {
        if (!_files.any((x) => x.path == f.path)) _files.add(f);
      }
    });
  }

  Future<void> _stop({bool leave = false}) async {
    if (!await confirmStop(context) || !mounted) return;
    if (_busy) MediaService.cancel();
    if (leave) Navigator.of(context).pop();
  }

  Future<void> _join() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.contains('/')) {
      setState(() => _nameError = name.isEmpty ? 'Enter a name' : "Names can't contain /");
      return;
    }
    if (_files.length < 2) {
      setState(() => _error = 'Add at least two $_things to join');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _percent = 0;
      _error = null;
      _nameError = null;
    });

    File? temp;
    try {
      final dir = await OutputLocation.resolve(_files.first.parentPath, OutputKind.media);
      // Written to a hidden temporary file first, so a failed run leaves nothing behind.
      final work = File('$dir/.polo_join_${DateTime.now().microsecondsSinceEpoch}.$_extension');
      temp = work;
      await MediaService.join(
        inputs: [for (final f in _files) f.path],
        output: work.path,
        audioOnly: !_video,
        onProgress: (p) {
          if (mounted) setState(() => _percent = p);
        },
      );
      final out = await FileService().uniquePath(dir, '$name.$_extension');
      final size = await work.length();
      await work.rename(out);
      temp = null;
      await OutputLocation.announce(out);
      _saved = out;
      _savedSize = size;
    } on MediaCancelled {
      // The person chose Stop.
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't join these files";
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
    final saved = _saved;
    final locked = _busy || saved != null;

    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stop(leave: true);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_video ? 'Join videos' : 'Join audio')),
        body: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          buildDefaultDragHandles: false,
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              if (saved != null) ...[
                SavedBanner(
                    text: 'Saved ${saved.split('/').last} · ${formatBytes(_savedSize)}'),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _name,
                enabled: !locked,
                decoration: InputDecoration(
                  labelText: 'File name',
                  suffixText: '.$_extension',
                  helperText: OutputLocation.hint('the first file', OutputKind.media),
                  errorText: _nameError,
                ),
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
              ),
              if (_busy) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _percent == 0 ? null : _percent / 100),
                const SizedBox(height: 8),
                Text('Joining… $_percent%', style: muted),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Text(
                    '${_files.length} ${_files.length == 1 ? 'file' : 'files'}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const Spacer(),
                  if (!locked)
                    TextButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add more'),
                    ),
                ],
              ),
              if (!locked)
                Text(
                  _video
                      ? 'Drag to change the order. All clips take the shape of the first one, '
                          'with black bars where needed.'
                      : 'Drag the handles to change the order.',
                  style: muted,
                ),
              const SizedBox(height: 4),
            ],
          ),
          itemCount: _files.length,
          onReorderItem: locked
              ? (_, _) {}
              : (oldIndex, newIndex) => setState(() {
                    _files.insert(newIndex, _files.removeAt(oldIndex));
                  }),
          itemBuilder: (context, i) {
            final f = _files[i];
            return ListTile(
              key: ValueKey(f.path),
              contentPadding: EdgeInsets.zero,
              leading: Icon(_video ? Icons.movie_outlined : Icons.audiotrack_outlined,
                  color: scheme.primary),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${i + 1} · ${f.sizeLabel}'),
              trailing: locked
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _files.removeAt(i)),
                        ),
                        ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.drag_handle),
                          ),
                        ),
                      ],
                    ),
            );
          },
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
                        onPressed: _join,
                        child: const Text('Join'),
                      ),
          ),
        ),
      ),
    );
  }
}
