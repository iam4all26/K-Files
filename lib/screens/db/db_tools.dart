import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import 'structure_editor.dart';

/// Asks for a name and copies a database. Returns true when a copy was made.
Future<bool> copyDatabaseFlow(BuildContext context, String db) async {
  final nameC = TextEditingController(text: '${db}_copy');
  var data = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text('Copy $db'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameC, autofocus: true, decoration: const InputDecoration(labelText: 'Name of the new database')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Copy the rows too'), value: data, onChanged: (v) => set(() => data = v)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copy')),
        ],
      ),
    ),
  );
  final to = nameC.text.trim();
  nameC.dispose();
  if (ok != true || !context.mounted) return false;
  if (to.isEmpty) {
    toast(context, 'Enter a name for the copy.');
    return false;
  }
  try {
    final n = await runWithProgress<int>(context, 'Copying database', (c) async {
      c.update(null, 'Copying tables...');
      return DbApi.copyDb(db, to, data);
    });
    if (n == null) return false;
    if (context.mounted) toast(context, 'Copied $n table(s) to "$to"');
    return true;
  } catch (e) {
    if (context.mounted) await showError(context, e);
    return false;
  }
}

/// Lets the person choose a new default collation for a database. Returns true when it was changed.
Future<bool> collationFlow(BuildContext context, String db, String current) async {
  try {
    final ch = await DbApi.charsets();
    final colls = [for (final x in (ch['collations'] as List? ?? const [])) '${(x as Map)['n']}'];
    if (!context.mounted) return false;
    final r = await pickOne(context, 'Collation of $db', [for (final c in colls) MapEntry(c, c)], current);
    if (r == null || r == current || !context.mounted) return false;
    final ok = await confirmDialog(
      context,
      'Change collation?',
      'New tables in "$db" will use $r. Tables and columns that already exist keep their own collation (change those in each table\'s Properties).',
      action: 'Change',
    );
    if (!ok) return false;
    await DbApi.dbCollation(db, r);
    if (context.mounted) toast(context, 'Collation changed');
    return true;
  } catch (e) {
    if (context.mounted) await showError(context, e);
    return false;
  }
}
