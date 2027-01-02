import 'dart:async';
import '../widgets/motion.dart';
import '../widgets/extract_zip.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../models/file_item.dart';
import '../services/archive_service.dart';
import 'batch_rename_screen.dart';
import 'checksum_screen.dart';
import 'compare_screen.dart';
import '../services/convert_service.dart';
import '../services/settings_controller.dart';
import '../services/file_service.dart';
import '../services/trash_service.dart';
import '../widgets/drag_select.dart';
import '../widgets/file_details.dart';
import '../widgets/file_grid_tile.dart';
import '../widgets/file_tile.dart';
import '../widgets/name_dialog.dart';
import '../widgets/open_file.dart';
import '../widgets/progress_dialog.dart';
import 'convert_images_screen.dart';
import 'images_to_pdf_screen.dart';
import '../widgets/polo_message.dart';
import '../widgets/quick_actions.dart';
import '../widgets/haptics.dart';

class BrowseScreen extends StatefulWidget {
  const BrowseScreen({
    super.key,
    required this.active,
    required this.settings,
    this.jumpTo,
    this.handlesBack,
  });

  /// True while this tab is the visible one. Used so the system back button
  /// only walks up folders when Browse is on screen.
  final bool active;

  /// Set a folder path on this notifier to make Browse open that folder.
  final ValueNotifier<String?>? jumpTo;

  /// Tells the app shell whether Browse wants the back button right now (it
  /// is inside a folder or selecting), so the shell doesn't also act on it.
  final ValueNotifier<bool>? handlesBack;

  /// Sort order and hidden-files choice, saved between launches.
  final SettingsController settings;

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> with WidgetsBindingObserver {
  final _service = FileService();
  late final _archive = ArchiveService(_service);
  final _listScroll = ScrollController();

  bool? _granted;
  String _path = FileService.rootPath;
  List<FileItem> _items = const [];
  bool _loading = false;
  String? _error;

  // For the animations: which visit is on screen and which way it arrived
  // (1 forward, -1 back, 0 just fade).
  String? _shownPath;
  int _visit = 0;
  int _direction = 0;
  int _request = 0;
  bool _opening = false;
  late bool _lastGrid = widget.settings.gridView;

  SortBy get _sortBy => widget.settings.sortBy;
  bool get _showHidden => widget.settings.showHidden;
  late SortBy _lastSort = _sortBy;
  late bool _lastHidden = _showHidden;

  final Set<String> _selected = {};
  List<FileItem> _clipboard = const [];
  bool _clipboardIsMove = false;

  bool get _atRoot => _path == FileService.rootPath;
  bool get _selecting => _selected.isNotEmpty;
  List<FileItem> get _selectedItems =>
      _items.where((i) => _selected.contains(i.path)).toList();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.jumpTo?.addListener(_onJump);
    widget.settings.addListener(_onSettings);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.jumpTo?.removeListener(_onJump);
    widget.settings.removeListener(_onSettings);
    _listScroll.dispose();
    super.dispose();
  }

  void _onSettings() {
    // Sort order or hidden-files choice changed, here or in Settings.
    final changed = _lastSort != _sortBy || _lastHidden != _showHidden;
    _lastSort = _sortBy;
    _lastHidden = _showHidden;
    if (_lastGrid != widget.settings.gridView) {
      _lastGrid = widget.settings.gridView;
      _direction = 0;
      _visit++; // fades the new layout in
    }
    if (changed && _granted == true) {
      _load(_path, showSpinner: false);
    } else if (mounted) {
      setState(() {}); // e.g. list/grid switch
    }
  }

  void _onJump() {
    final path = widget.jumpTo?.value;
    if (path == null) return;
    widget.jumpTo!.value = null;

    if (_granted != true) {
      // Opened once access has been granted.
      _path = path;
      return;
    }
    if (!Directory(path).existsSync()) {
      _toast("That folder doesn't exist on this device");
      return;
    }
    _selected.clear();
    _path = path;
    _load(path);
  }

  @override
  void didUpdateWidget(BrowseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Pick up files created elsewhere, for example by a conversion in Tools.
    if (widget.active && !oldWidget.active && _granted == true) {
      _load(_path, showSpinner: false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just granted access in system settings.
    if (state == AppLifecycleState.resumed && _granted != true) {
      _checkPermission();
    }
  }

  // ---------------------------------------------------------------------------
  // Permission and loading
  // ---------------------------------------------------------------------------

  Future<bool> _hasAccess() async {
    if (await Permission.manageExternalStorage.isGranted) return true;
    return Permission.storage.isGranted;
  }

  Future<void> _checkPermission() async {
    final ok = await _hasAccess();
    if (!mounted) return;
    final wasGranted = _granted == true;
    setState(() => _granted = ok);
    if (ok && !wasGranted) await _load(_path);
  }

  Future<void> _requestPermission() async {
    var status = await Permission.manageExternalStorage.request();
    if (!status.isGranted) status = await Permission.storage.request();
    await _checkPermission();
  }

  Future<void> _load(String path, {bool showSpinner = true}) async {
    final request = ++_request;
    // The old list stays up while the next one loads. A spinner only appears
    // if that takes a while, so quick folders don't flash.
    Timer? slow;
    if (showSpinner) {
      setState(() => _opening = true);
      slow = Timer(const Duration(milliseconds: 250), () {
        if (mounted && request == _request) setState(() => _loading = true);
      });
    }

    var items = const <FileItem>[];
    String? error;
    try {
      items = await _service.list(path, sortBy: _sortBy, showHidden: _showHidden);
    } on FileSystemException catch (e) {
      error = e.osError?.message ?? e.message;
    } catch (_) {
      error = "Couldn't read this folder";
    } finally {
      slow?.cancel();
    }
    // Another folder was asked for in the meantime.
    if (!mounted || request != _request) return;

    final keep = items.map((i) => i.path).toSet();
    setState(() {
      final from = _shownPath;
      if (from != path) {
        _direction = from == null ? 0 : (from.startsWith('$path/') ? -1 : 1);
        _visit++;
        _shownPath = path;
      }
      _path = path;
      _items = items;
      _selected.removeWhere((p) => !keep.contains(p));
      _error = error;
      _loading = false;
      _opening = false;
    });
  }

  void _goUp() {
    if (_atRoot) return;
    _load(Directory(_path).parent.path);
  }

  // ---------------------------------------------------------------------------
  // Selection and opening
  // ---------------------------------------------------------------------------

  void _toggle(FileItem item) {
    Haptics.select();
    setState(() {
      if (!_selected.remove(item.path)) _selected.add(item.path);
    });
  }

  Future<void> _onTap(FileItem item) async {
    if (_selecting) {
      _toggle(item);
      return;
    }
    if (item.isDirectory) {
      await _load(item.path);
      return;
    }
    if (item.extension == 'zip') {
      await _zipTapMenu(item);
      return;
    }
    await openFile(context, item);
    // A file may have been deleted or edited (its size and date change).
    if (mounted) await _load(_path, showSpinner: false);
  }

  void _toast(String message) {
    showPoloMessage(context, message);
  }

  String _count(int n) => n == 1 ? '1 item' : '$n items';

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _stageClipboard({required bool move}) {
    final items = _selectedItems;
    if (items.isEmpty) return;
    setState(() {
      _clipboard = items;
      _clipboardIsMove = move;
      _selected.clear();
    });
    _toast('${_count(items.length)} ready. Open a folder and tap Paste here');
  }

  void _clearClipboard() {
    setState(() => _clipboard = const []);
  }

  Future<void> _paste() async {
    final items = _clipboard;
    final move = _clipboardIsMove;
    // Paste works once: the copied or cut items are released straight away.
    setState(() => _clipboard = const []);

    final detail = ValueNotifier<String>('');
    var done = 0;
    String? error;
    await runWithProgress(context, move ? 'Moving…' : 'Copying…', () async {
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        detail.value = '${i + 1} of ${items.length} · ${item.name}';
        try {
          if (move) {
            await _service.move(item, _path);
          } else {
            await _service.copy(item, _path);
          }
          done++;
        } on FileSystemException catch (e) {
          error = e.osError?.message ?? e.message;
        }
      }
    }, detail: detail);

    if (!mounted) return;
    await _load(_path);
    if (!mounted) return;
    _toast(error ??
        '${move ? 'Moved' : 'Copied'} ${_count(done)}');
  }

  Future<void> _share() async {
    final files = _selectedItems.where((i) => !i.isDirectory).toList();
    if (files.isEmpty) {
      _toast("Folders can't be shared. Select files instead");
      return;
    }
    await SharePlus.instance.share(
      ShareParams(files: [for (final f in files) XFile(f.path)]),
    );
  }

  /// The Quick Actions sheet for one file or folder.
  Future<void> _quick(FileItem item) async {
    final changed = await showQuickActions(context, item);
    if (!mounted) return;
    setState(_selected.clear);
    if (changed) await _load(_path, showSpinner: false);
  }

  Future<void> _more() async {
    final items = _selectedItems;
    if (items.isEmpty) return;
    if (items.length == 1) {
      await _quick(items.first);
      return;
    }
    final single = items.length == 1;
    final allImages = items.every(ConvertService.canConvert);
    final isZip = single && !items.first.isDirectory && items.first.extension == 'zip';

    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (single)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Details'),
                onTap: () => Navigator.pop(context, 'details'),
              ),
            if (single)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: const Text('Rename'),
                onTap: () => Navigator.pop(context, 'rename'),
              ),
            if (!single)
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: const Text('Add to favourites'),
                onTap: () => Navigator.pop(context, 'fav'),
              ),
            if (!single)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: const Text('Batch rename'),
                onTap: () => Navigator.pop(context, 'batchrename'),
              ),
            if (single && !items.first.isDirectory)
              ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: const Text('Checksum'),
                onTap: () => Navigator.pop(context, 'checksum'),
              ),
            if (items.length == 2 && items.every((f) => !f.isDirectory))
              ListTile(
                leading: const Icon(Icons.difference_outlined),
                title: const Text('Compare the two files'),
                onTap: () => Navigator.pop(context, 'compare'),
              ),
            ListTile(
              leading: const Icon(Icons.folder_zip_outlined),
              title: const Text('Compress to ZIP'),
              onTap: () => Navigator.pop(context, 'zip'),
            ),
            if (isZip)
              ListTile(
                leading: const Icon(Icons.unarchive_outlined),
                title: const Text('Extract here'),
                onTap: () => Navigator.pop(context, 'unzip'),
              ),
            if (allImages) ...[
              ListTile(
                leading: const Icon(Icons.transform),
                title: const Text('Convert format'),
                onTap: () => Navigator.pop(context, 'image'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_size_select_large_outlined),
                title: const Text('Resize and compress'),
                onTap: () => Navigator.pop(context, 'resize'),
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: Text(single ? 'Make a PDF' : 'Combine into one PDF'),
                onTap: () => Navigator.pop(context, 'pdf'),
              ),
            ],
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'details':
        await showFileDetails(context, items.first);
      case 'rename':
        await _rename();
      case 'fav':
        await widget.settings.addFavorites(items.map((i) => i.path));
        if (!mounted) return;
        setState(_selected.clear);
        showPoloMessage(context, 'Added ${items.length} to favourites');
      case 'batchrename':
        final renamed = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => BatchRenameScreen(items: items)),
        );
        if (renamed == true && mounted) {
          setState(_selected.clear);
          await _load(_path, showSpinner: false);
        }
      case 'compare':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => CompareScreen(a: items[0], b: items[1])),
        );
      case 'checksum':
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ChecksumScreen(file: items.first)),
        );
      case 'zip':
        await _zip(items);
      case 'unzip':
        await _unzip(items.first);
      case 'image' || 'pdf' || 'resize':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => choice == 'pdf'
                ? ImagesToPdfScreen(files: items)
                : ConvertImagesScreen(files: items, keepFormat: choice == 'resize'),
          ),
        );
        if (!mounted) return;
        setState(_selected.clear);
        await _load(_path, showSpinner: false);
    }
  }

  Future<void> _zip(List<FileItem> items) async {
    final first = items.first;
    final dot = first.name.lastIndexOf('.');
    final base = first.isDirectory || dot <= 0 ? first.name : first.name.substring(0, dot);

    final name = await showDialog<String>(
      context: context,
      builder: (_) => NameDialog(
        title: 'Compress to ZIP',
        confirmLabel: 'Compress',
        initial: items.length == 1 ? base : 'Archive',
        hint: 'File name',
        suffix: '.zip',
        existing: const {},
      ),
    );
    if (name == null || !mounted) return;

    String? created;
    String? error;
    try {
      created = await runWithProgress(
        context,
        'Compressing to $name.zip…',
        () => _archive.createZip(items, _path, '$name.zip'),
      );
    } on FileSystemException catch (e) {
      error = e.message;
    } catch (_) {
      error = "Couldn't create the ZIP";
    }

    setState(_selected.clear);
    await _load(_path);
    if (!mounted) return;
    _toast(error ?? 'Created ${created!.split('/').last}');
  }

  Future<void> _unzip(FileItem item) async {
    ExtractResult? result;
    String? error;
    try {
      result = await extractZipAsking(context, item);
      if (result == null) return; // cancelled
    } catch (_) {
      error = "Couldn't extract this ZIP. It may be damaged or password protected.";
    }

    setState(_selected.clear);
    await _load(_path);
    if (!mounted) return;

    if (result == null) {
      _toast(error!);
      return;
    }
    final extracted = result;
    showPoloMessage(
      context,
      describeExtract(extracted),
      actionLabel: 'Open',
      onAction: () => _load(extracted.folderPath),
    );
  }

  Future<void> _zipTapMenu(FileItem item) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.unarchive_outlined),
              title: const Text('Extract here'),
              onTap: () => Navigator.pop(context, 'extract'),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open with another app'),
              onTap: () => Navigator.pop(context, 'open'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'extract') {
      await _unzip(item);
    } else {
      final result = await OpenFilex.open(item.path);
      if (result.type != ResultType.done && mounted) {
        _toast(result.type == ResultType.noAppToOpen
            ? 'No app can open this file'
            : result.message);
      }
    }
  }

  Future<void> _rename() async {
    final items = _selectedItems;
    if (items.length != 1) return;
    final item = items.first;

    final name = await showDialog<String>(
      context: context,
      builder: (_) => NameDialog(
        title: 'Rename',
        confirmLabel: 'Rename',
        initial: item.name,
        existing: _items.where((i) => i.path != item.path).map((i) => i.name).toSet(),
      ),
    );
    if (name == null || name == item.name) return;

    try {
      await _service.rename(item, name);
      setState(() => _selected.clear());
      await _load(_path, showSpinner: false);
    } on FileSystemException catch (e) {
      if (mounted) _toast(e.osError?.message ?? e.message);
    }
  }

  Future<void> _delete() async {
    final items = _selectedItems;
    if (items.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Move ${_count(items.length)} to trash?'),
        content: Text('You can restore them from Trash (in Settings) for ${TrashService.retentionDays} days.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Move to trash'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final trash = TrashService(_service);
    final moved = <TrashEntry>[];
    final detail = ValueNotifier<String>('');
    var done = 0;
    String? error;
    await runWithProgress(context, 'Moving to trash…', () async {
      for (var i = 0; i < items.length; i++) {
        detail.value = '${i + 1} of ${items.length} · ${items[i].name}';
        try {
          moved.add(await trash.moveToTrash(items[i]));
          done++;
        } on FileSystemException catch (e) {
          error = e.osError?.message ?? e.message;
        }
      }
    }, detail: detail);
    if (!mounted) return;
    setState(() => _selected.clear());
    await _load(_path);
    if (!mounted) return;
    if (error != null || moved.isEmpty) {
      _toast(error ?? 'Nothing was deleted');
      return;
    }
    showPoloMessage(
      context,
      'Moved ${_count(done)} to trash',
      actionLabel: 'Undo',
      onAction: () async {
        for (final e in moved) {
          try {
            await trash.restore(e);
          } on FileSystemException catch (_) {}
        }
        if (mounted) await _load(_path, showSpinner: false);
      },
    );
  }

  Future<void> _createNew() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New folder'),
              onTap: () => Navigator.pop(context, 'folder'),
            ),
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: const Text('New file'),
              subtitle: const Text('An empty file, for example notes.txt'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _create(isFolder: choice == 'folder');
  }

  Future<void> _create({required bool isFolder}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => NameDialog(
        title: isFolder ? 'New folder' : 'New file',
        confirmLabel: 'Create',
        hint: isFolder ? 'Folder name' : 'File name, for example notes.txt',
        existing: _items.map((i) => i.name).toSet(),
      ),
    );
    if (name == null) return;

    try {
      if (isFolder) {
        await _service.createFolder(_path, name);
      } else {
        await _service.createFile(_path, name);
      }
      await _load(_path, showSpinner: false);
      if (mounted) _toast('Created $name');
    } on FileSystemException catch (e) {
      if (mounted) _toast(e.osError?.message ?? e.message);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  List<({String label, String path})> _crumbs() {
    final crumbs = <({String label, String path})>[
      (label: 'Internal storage', path: FileService.rootPath),
    ];
    var current = FileService.rootPath;
    final relative = _path.substring(FileService.rootPath.length);
    for (final part in relative.split('/').where((s) => s.isNotEmpty)) {
      current = '$current/$part';
      crumbs.add((label: part, path: current));
    }
    return crumbs;
  }

  @override
  Widget build(BuildContext context) {
    if (_granted == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_granted == false) {
      return _PermissionPrompt(onGrant: _requestPermission);
    }

    final handles = widget.active && !(_atRoot && !_selecting);
    final guard = widget.handlesBack;
    if (guard != null && guard.value != handles) {
      WidgetsBinding.instance.addPostFrameCallback((_) => guard.value = handles);
    }

    return PopScope(
      canPop: !widget.active || (_atRoot && !_selecting),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          setState(_selected.clear);
        } else {
          _goUp();
        }
      },
      child: Column(
        children: [
          AnimatedSwitcher(
            duration: motion(context, 180),
            child: ConstrainedBox(
              key: ValueKey(_selecting),
              constraints: const BoxConstraints(minHeight: 56),
              child: _selecting ? _buildSelectionBar(context) : _buildToolbar(context),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(ignoring: _opening, child: _buildBody(context)),
                ),
                // Out of the way while files are selected or waiting to be pasted.
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: _buildAddButton(context),
                ),
              ],
            ),
          ),
          _buildBottomBar(context),
        ],
      ),
    );
  }

  Widget _buildAddButton(BuildContext context) {
    final show = !_selecting && _clipboard.isEmpty && _error == null;
    return IgnorePointer(
      ignoring: !show,
      child: ExcludeSemantics(
        excluding: !show,
        child: AnimatedScale(
          scale: show ? 1 : 0,
          duration: motion(context, 180),
          curve: Curves.easeOutCubic,
          child: FloatingActionButton(
            heroTag: null,
            tooltip: 'New file or folder',
            onPressed: _createNew,
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }

  /// The selection or paste bar, sliding up from behind the navigation bar.
  Widget _buildBottomBar(BuildContext context) {
    final Widget bar;
    if (_selecting) {
      bar = KeyedSubtree(key: const ValueKey('actions'), child: _buildActionBar(context));
    } else if (_clipboard.isNotEmpty) {
      bar = KeyedSubtree(key: const ValueKey('paste'), child: _buildPasteBar(context));
    } else {
      bar = const SizedBox(key: ValueKey('none'), width: double.infinity);
    }
    return AnimatedSwitcher(
      duration: motion(context, 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        // A bar on its way out can't be tapped.
        builder: (_, inner) => IgnorePointer(
          ignoring: animation.status == AnimationStatus.reverse,
          child: inner,
        ),
        child: SizeTransition(
          sizeFactor: animation,
          alignment: Alignment.topCenter,
          child: child,
        ),
      ),
      child: bar,
    );
  }

  Widget _buildSelectionBar(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Cancel selection',
          icon: const Icon(Icons.close),
          onPressed: () => setState(_selected.clear),
        ),
        Expanded(
          child: Text(
            '${_selected.length} selected',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          tooltip: 'Select all',
          icon: const Icon(Icons.select_all),
          onPressed: () => setState(() {
            _selected
              ..clear()
              ..addAll(_items.map((i) => i.path));
          }),
        ),
      ],
    );
  }

  /// Up (or the phone, at the top), the folder's name with its path, view and sort.
  Widget _buildToolbar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final crumbs = _crumbs();
    final parents = crumbs.sublist(0, crumbs.length - 1);
    // Only the nearest two parents are written out; the menu has them all.
    final trail = [
      if (parents.length > 2) '…',
      for (final c in parents.skip(parents.length > 2 ? parents.length - 2 : 0)) c.label,
    ].join(' / ');

    final title = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            crumbs.last.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (parents.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    trail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: scheme.onSurface.withValues(alpha: 0.6)),
                  ),
                ),
                Icon(Icons.arrow_drop_down, size: 18, color: scheme.primary),
              ],
            ),
        ],
      ),
    );

    return Row(
      children: [
        const SizedBox(width: 4),
        SizedBox(
          width: 48,
          height: 52,
          child: _atRoot
              ? Icon(Icons.smartphone, color: scheme.primary)
              : IconButton(
                  tooltip: 'Up one folder',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _goUp,
                ),
        ),
        Expanded(
          child: parents.isEmpty
              ? title
              : PopupMenuButton<String>(
                  tooltip: 'Jump to a parent folder',
                  position: PopupMenuPosition.under,
                  onSelected: _load,
                  itemBuilder: (_) => [
                    for (final c in parents.reversed)
                      PopupMenuItem(value: c.path, child: Text(c.label)),
                  ],
                  child: title,
                ),
        ),
        IconButton(
          tooltip: widget.settings.gridView ? 'List view' : 'Grid view',
          icon: Icon(widget.settings.gridView ? Icons.view_list_outlined : Icons.grid_view_outlined),
          onPressed: () => widget.settings.setGridView(!widget.settings.gridView),
        ),
        PopupMenuButton<SortBy>(
          tooltip: 'Sort',
          icon: const Icon(Icons.sort),
          initialValue: _sortBy,
          onSelected: widget.settings.setSortBy,
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: SortBy.name,
              checked: _sortBy == SortBy.name,
              child: const Text('Name'),
            ),
            CheckedPopupMenuItem(
              value: SortBy.date,
              checked: _sortBy == SortBy.date,
              child: const Text('Date modified'),
            ),
            CheckedPopupMenuItem(
              value: SortBy.size,
              checked: _sortBy == SortBy.size,
              child: const Text('Size'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_shownPath == null) return const SizedBox.shrink();
    if (_error != null) {
      return _Message(
        icon: Icons.lock_outline,
        title: "Couldn't open this folder",
        body: _error!,
        actionLabel: 'Try again',
        onAction: () => _load(_path),
      );
    }
    if (_items.isEmpty) {
      return const _Message(
        icon: Icons.folder_open_outlined,
        title: 'This folder is empty',
        body: 'Files you add here will show up in this list.',
      );
    }
    return _FolderEntrance(
      key: ValueKey(_visit),
      direction: _direction,
      builder: (context, entrance) => _buildFiles(context, entrance),
    );
  }

  Widget _buildFiles(BuildContext context, Animation<double> entrance) {
    return DragSelectArea(
      order: [for (final i in _items) i.path],
      selected: _selected,
      holdFor: Duration(milliseconds: widget.settings.longPressMs),
      drag: widget.settings.dragSelect,
      scroll: _listScroll,
      onChanged: (next) => setState(() {
        _selected
          ..clear()
          ..addAll(next);
      }),
      child: RefreshIndicator(
      onRefresh: () => _load(_path, showSpinner: false),
      child: widget.settings.gridView
          ? GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.82,
              ),
              itemCount: _items.length,
              controller: _listScroll,
              itemBuilder: (context, i) {
                final item = _items[i];
                return _Stagger(
                  animation: entrance,
                  index: i,
                  child: DragSelectItem(
                    path: item.path,
                    child: FileGridTile(
                      item: item,
                      selected: _selected.contains(item.path),
                      onTap: () => _onTap(item),
                      onMore: _selecting ? null : () => _quick(item),
                    ),
                  ),
                );
              },
            )
          : ListView.builder(
        controller: _listScroll,
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: _items.length,
        itemBuilder: (context, i) {
          final item = _items[i];
          return _Stagger(
            animation: entrance,
            index: i,
            child: DragSelectItem(
              path: item.path,
              child: PressScale(
                child: FileTile(
                  item: item,
                  selected: _selected.contains(item.path),
                  onTap: () => _onTap(item),
                  onMore: _selecting ? null : () => _quick(item),
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  Widget _buildActionBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            _ActionButton(
              icon: Icons.copy_outlined,
              label: 'Copy',
              onTap: () => _stageClipboard(move: false),
            ),
            _ActionButton(
              icon: Icons.drive_file_move_outlined,
              label: 'Move',
              onTap: () => _stageClipboard(move: true),
            ),
            _ActionButton(icon: Icons.share_outlined, label: 'Share', onTap: _share),
            _ActionButton(icon: Icons.more_horiz, label: 'More', onTap: _more),
            _ActionButton(
              icon: Icons.delete_outline,
              label: 'Delete',
              color: scheme.error,
              onTap: _delete,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPasteBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${_count(_clipboard.length)} to ${_clipboardIsMove ? 'move' : 'copy'}',
                style: TextStyle(color: scheme.onPrimaryContainer),
              ),
            ),
            TextButton(onPressed: _clearClipboard, child: const Text('Cancel')),
            const SizedBox(width: 4),
            FilledButton(onPressed: _paste, child: const Text('Paste here')),
          ],
        ),
      ),
    );
  }
}

/// Brings a newly opened folder in from the side it came from.
class _FolderEntrance extends StatefulWidget {
  const _FolderEntrance({super.key, required this.direction, required this.builder});

  final int direction;
  final Widget Function(BuildContext context, Animation<double> entrance) builder;

  @override
  State<_FolderEntrance> createState() => _FolderEntranceState();
}

class _FolderEntranceState extends State<_FolderEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller.drive(
        Tween<double>(begin: 0.2, end: 1).chain(CurveTween(curve: Curves.easeOut)),
      ),
      child: SlideTransition(
        position: _controller.drive(
          Tween<Offset>(begin: Offset(0.08 * widget.direction, 0), end: Offset.zero)
              .chain(CurveTween(curve: Curves.easeOutCubic)),
        ),
        child: widget.builder(context, _controller),
      ),
    );
  }
}

/// Lets the first few items of a folder arrive one after another. Items built
/// later, by scrolling, are already in place.
class _Stagger extends StatelessWidget {
  const _Stagger({required this.animation, required this.index, required this.child});

  final Animation<double> animation;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (index >= 10) return child;
    final step = CurveTween(
      curve: Interval(index * 0.05, 0.55 + index * 0.05, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: animation.drive(step),
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero).chain(step),
        ),
        child: child,
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: fg),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 11, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionPrompt extends StatelessWidget {
  const _PermissionPrompt({required this.onGrant});

  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) {
    return _Message(
      icon: Icons.folder_special_outlined,
      title: 'Allow access to your files',
      body: 'Polo is a file manager, so Android asks for "All files access". Polo uses it only to show and manage the files on your phone. Nothing is uploaded, because Polo has no internet access. On the next screen, turn on the switch next to Polo, then come back.',
      actionLabel: 'Continue',
      onAction: onGrant,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: scheme.primary),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
