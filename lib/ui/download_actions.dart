import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/models.dart';
import 'dialogs.dart';

/// Offers Open, Share and Save to device for a file that was just written to the app storage.
Future<void> showSavedFileSheet(BuildContext context, String path, {String title = 'File ready'}) async {
  final size = await File(path).length();
  final name = path.split('/').last;
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('$name (${fmtBytes(size)})'),
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Open'),
            onTap: () async {
              Navigator.pop(ctx);
              final r = await OpenFilex.open(path);
              if (r.type != ResultType.done && context.mounted) toast(context, 'No app found to open this file. Use Share or Save instead.');
            },
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: const Text('Share or send to another app'),
            onTap: () {
              Navigator.pop(ctx);
              Share.shareXFiles([XFile(path)]);
            },
          ),
          if (size <= 50 * 1024 * 1024)
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('Save to a folder on this phone'),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  final bytes = await File(path).readAsBytes();
                  final r = await FilePicker.platform.saveFile(dialogTitle: 'Save file', fileName: name, bytes: bytes);
                  if (r != null && context.mounted) toast(context, 'Saved');
                } catch (e) {
                  if (context.mounted) await showError(context, e);
                }
              },
            ),
        ],
      ),
    ),
  );
}
