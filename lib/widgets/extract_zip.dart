import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../services/archive_service.dart';
import '../services/file_service.dart';
import 'progress_dialog.dart';

/// Extracts [item]. When the folder it would extract into already exists, asks
/// whether to replace the old files, keep them, or extract somewhere new.
/// Returns null if the person cancelled; throws if extracting failed.
Future<ExtractResult?> extractZipAsking(BuildContext context, FileItem item) async {
  final archive = ArchiveService(FileService());
  final conflict = await askZipConflict(context, item);
  if (conflict == null || !context.mounted) return null;
  return runWithProgress(
    context,
    'Extracting ${item.name}…',
    () => archive.extractZip(item, conflict: conflict),
  );
}

/// Asks what to do when the folder a ZIP extracts into already exists.
/// Returns [ZipConflict.newFolder] without asking when there is no clash,
/// and null when the person cancels.
Future<ZipConflict?> askZipConflict(BuildContext context, FileItem item) async {
  final archive = ArchiveService(FileService());
  var conflict = ZipConflict.newFolder;

  if (await archive.targetExists(item)) {
    if (!context.mounted) return null;
    final folder = archive.plainFolderPath(item).split('/').last;
    final choice = await showDialog<ZipConflict>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Folder already exists'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text('"$folder" is already in this folder. What should Polo do with files that have the same name?'),
          ),
          _option(context, Icons.find_replace, 'Replace old files',
              'Files with the same name are overwritten. Other files stay.', ZipConflict.replace),
          _option(context, Icons.shield_outlined, 'Keep old files',
              'Same-named files are skipped. Only new files are added.', ZipConflict.keepOld),
          _option(context, Icons.create_new_folder_outlined, 'Keep both',
              'Extract into a new folder, "$folder (1)".', ZipConflict.newFolder),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ),
          ),
        ],
      ),
    );
    if (choice == null) return null;
    conflict = choice;
  }
  return conflict;
}

Widget _option(BuildContext context, IconData icon, String title, String subtitle, ZipConflict value) {
  return ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    onTap: () => Navigator.pop(context, value),
  );
}

/// "Extracted 5 files to Photos" (and how many were skipped, if any).
String describeExtract(ExtractResult r) {
  final files = '${r.fileCount} ${r.fileCount == 1 ? 'file' : 'files'}';
  final skipped = r.skipped > 0 ? ', kept ${r.skipped} old ${r.skipped == 1 ? 'file' : 'files'}' : '';
  return 'Extracted $files to ${r.folderName}$skipped';
}
