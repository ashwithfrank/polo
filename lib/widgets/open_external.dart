import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

import '../models/file_item.dart';
import 'polo_message.dart';

const _openChannel = MethodChannel('com.aos.polo/open');

const _mimeByExtension = {
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mkv': 'video/x-matroska',
  'webm': 'video/webm',
  '3gp': 'video/3gpp',
  'avi': 'video/x-msvideo',
  'mov': 'video/quicktime',
  'mpg': 'video/mpeg',
  'mpeg': 'video/mpeg',
  'wmv': 'video/x-ms-wmv',
  'flv': 'video/x-flv',
  'wma': 'audio/x-ms-wma',
  'amr': 'audio/amr',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/x-wav',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'flac': 'audio/flac',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
};

String _mimeFor(FileItem item) {
  final known = _mimeByExtension[item.extension];
  if (known != null) return known;
  return switch (item.kind) {
    FileKind.video => 'video/*',
    FileKind.audio => 'audio/*',
    FileKind.image => 'image/*',
    _ => '*/*',
  };
}

/// Opens [item] in another installed app and shows a message if that fails.
///
/// Videos, music and pictures go through Polo's own "open with" code. The
/// general file opener asks Android 13+ for the photo and video permission
/// before it opens these, and shows "Permission denied" when it isn't given.
Future<void> openExternally(BuildContext context, FileItem item) async {
  final media = item.kind == FileKind.video || item.kind == FileKind.audio || item.kind == FileKind.image;
  if (media) {
    try {
      final result = await _openChannel.invokeMethod<String>('view', {
        'path': item.path,
        'mime': _mimeFor(item),
      });
      if (result == 'noapp' && context.mounted) {
        showPoloMessage(context, 'No app can open this file');
      }
      return;
    } on MissingPluginException {
      // An older build without the native part: use the general opener below.
    } on PlatformException {
      if (context.mounted) showPoloMessage(context, "Couldn't open this file");
      return;
    }
  }

  final result = await OpenFilex.open(item.path);
  if (result.type != ResultType.done && context.mounted) {
    final message = result.type == ResultType.noAppToOpen
        ? 'No app can open this file'
        : result.message;
    showPoloMessage(context, message);
  }
}
