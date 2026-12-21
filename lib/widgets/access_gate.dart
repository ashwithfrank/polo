import 'package:flutter/material.dart';

import '../services/storage_access.dart';
import '../tools/tool.dart';

/// Tools that never read the phone's files, so they work without "All files
/// access".
const _toolsWithoutFiles = {
  'qr_scanner', 'qr_generator', 'json_tools', 'encode_tools', 'jwt_decoder',
  'text_hash', 'regex', 'colors', 'converters', 'password',
};

/// Makes sure Polo may read files, asking only now that something needs it.
/// Returns true when access is granted.
Future<bool> ensureFileAccess(BuildContext context) async {
  if (await StorageAccess.isGranted()) return true;
  if (!context.mounted) return false;
  final go = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.folder_special_outlined, color: Theme.of(sheetContext).colorScheme.primary),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Allow access to your files',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'This tool works on files from your phone, so Android needs your OK. Polo uses '
                  '"All files access" only to show and manage your files. Nothing is uploaded, '
                  'because Polo has no internet access.\n\n'
                  'On the next screen, turn on the switch next to Polo, then come back.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.pop(sheetContext, false),
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: () => Navigator.pop(sheetContext, true),
                    child: const Text('Continue'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (go != true) return false;
  return StorageAccess.request();
}

/// Starts a tool. Asks for file access first, but only for tools that need it.
Future<void> startTool(BuildContext context, Tool tool) async {
  final run = tool.run;
  if (run == null) return;
  if (!_toolsWithoutFiles.contains(tool.id) && !await ensureFileAccess(context)) return;
  if (context.mounted) run(context);
}
