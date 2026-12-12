import 'package:flutter/material.dart';

import '../../ui/dialogs.dart';
import 'structure_editor.dart';

/// Row filter operators the server understands.
const Map<String, String> kFilterOps = {
  '=': 'equals (=)',
  '!=': 'is not (!=)',
  '>': 'greater than (>)',
  '>=': 'at least (>=)',
  '<': 'less than (<)',
  '<=': 'at most (<=)',
  'LIKE': 'LIKE',
  'NOT LIKE': 'NOT LIKE',
  'CONTAINS': 'contains',
  'REGEXP': 'REGEXP',
  'IN': 'in a list (a,b,c)',
  'IS NULL': 'is NULL',
  'IS NOT NULL': 'is not NULL',
  'EMPTY': 'is empty',
};

bool filterNeedsValue(String op) => op != 'IS NULL' && op != 'IS NOT NULL' && op != 'EMPTY';

String filterText(List<String> f) => '${f[0]} ${f[1]}${f.length > 2 && f[2].isNotEmpty ? ' ${f[2]}' : ''}';

/// Build column conditions. Returns the new list ([column, operator, value] each), or null when cancelled.
Future<List<List<String>>?> showFiltersDialog(BuildContext context, List<String> columns, List<List<String>> current) {
  final items = [for (final f in current) List<String>.of(f)];
  var col = columns.isEmpty ? '' : columns.first;
  var op = 'CONTAINS';
  final val = TextEditingController();
  return showDialog<List<List<String>>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Filter rows'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items.isNotEmpty) ...[
                  const Text('Active conditions (all must match)', style: TextStyle(fontWeight: FontWeight.w600)),
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(filterText(items[i])),
                      trailing: IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => set(() => items.removeAt(i))),
                    ),
                  const Divider(),
                ],
                const Text('Add a condition', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                PickField(
                  label: 'Column',
                  value: col,
                  onTap: () async {
                    final r = await pickOne(ctx, 'Column', [for (final c in columns) MapEntry(c, c)], col);
                    if (r != null) set(() => col = r);
                  },
                ),
                const SizedBox(height: 10),
                PickField(
                  label: 'Condition',
                  value: kFilterOps[op] ?? op,
                  onTap: () async {
                    final r = await pickOne(ctx, 'Condition', [for (final e in kFilterOps.entries) MapEntry(e.key, e.value)], op);
                    if (r != null) set(() => op = r);
                  },
                ),
                if (filterNeedsValue(op)) ...[
                  const SizedBox(height: 10),
                  TextField(controller: val, decoration: const InputDecoration(labelText: 'Value')),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    if (col.isEmpty) return;
                    if (filterNeedsValue(op) && val.text.isEmpty) {
                      toast(ctx, 'Type a value.');
                      return;
                    }
                    set(() {
                      items.add([col, op, filterNeedsValue(op) ? val.text : '']);
                      val.clear();
                    });
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Add condition'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          if (items.isNotEmpty) TextButton(onPressed: () => Navigator.pop(ctx, <List<String>>[]), child: const Text('Clear all')),
          FilledButton(
            onPressed: () {
              final out = [for (final f in items) List<String>.of(f)];
              if (col.isNotEmpty && filterNeedsValue(op) && val.text.isNotEmpty) out.add([col, op, val.text]);
              Navigator.pop(ctx, out);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
}
