import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';

/// Column types the server accepts (same list as the PHP side).
const List<String> kColTypes = [
  'TINYINT', 'SMALLINT', 'MEDIUMINT', 'INT', 'BIGINT', 'DECIMAL', 'FLOAT', 'DOUBLE', 'BIT', 'DATE', 'DATETIME', 'TIMESTAMP', 'TIME', 'YEAR',
  'CHAR', 'VARCHAR', 'TINYTEXT', 'TEXT', 'MEDIUMTEXT', 'LONGTEXT', 'BINARY', 'VARBINARY', 'TINYBLOB', 'BLOB', 'MEDIUMBLOB', 'LONGBLOB',
  'ENUM', 'SET', 'JSON', 'UUID', 'BOOLEAN',
];

/// Shows a list of choices and returns the chosen key (null when dismissed).
Future<String?> pickOne(BuildContext context, String title, List<MapEntry<String, String>> options, String current) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        for (final o in options)
          ListTile(
            dense: true,
            title: Text(o.value),
            trailing: o.key == current ? const Icon(Icons.check, size: 18) : null,
            onTap: () => Navigator.pop(ctx, o.key),
          ),
      ],
    ),
  );
}

/// A field that looks like a drop-down and opens [pickOne].
class PickField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const PickField({super.key, required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.arrow_drop_down)),
        child: Text(value.isEmpty ? ' ' : value, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// Turns one row of SHOW FULL COLUMNS into the map the column editor and the server use.
Map<String, dynamic> columnFromShow(Map<String, dynamic> c) {
  final type = '${c['Type']}';
  final m = RegExp(r'^(\w+)(?:\((.*)\))?\s*(.*)$', dotAll: true).firstMatch(type);
  var base = (m?.group(1) ?? 'VARCHAR').toUpperCase();
  var len = m?.group(2) ?? '';
  final rest = (m?.group(3) ?? '').toLowerCase();
  if (base == 'INTEGER') base = 'INT';
  var attr = '';
  if (rest.contains('unsigned')) attr = rest.contains('zerofill') ? 'UNSIGNED ZEROFILL' : 'UNSIGNED';
  final extra = '${c['Extra'] ?? ''}'.toLowerCase();
  if (extra.contains('on update current_timestamp')) attr = 'ON UPDATE CURRENT_TIMESTAMP';
  if (base == 'ENUM' || base == 'SET') {
    len = RegExp(r"'((?:[^']|'')*)'").allMatches(len).map((x) => x.group(1)!.replaceAll("''", "'")).join('\n');
  }
  final nullable = '${c['Null']}' == 'YES';
  final d = c['Default'];
  var dt = 'NONE';
  var dv = '';
  if (d == null) {
    dt = nullable ? 'NULL' : 'NONE';
  } else {
    final sd = '$d';
    if (sd.toLowerCase().startsWith('current_timestamp')) {
      dt = 'CURRENT_TIMESTAMP';
    } else if (sd == 'NULL' && nullable) {
      dt = 'NULL';
    } else {
      dt = 'USER';
      dv = sd;
    }
  }
  return {
    'name': '${c['Field']}',
    'type': base,
    'length': len,
    'attr': attr,
    'null': nullable,
    'default_type': dt,
    'default': dv,
    'ai': extra.contains('auto_increment'),
    'comment': '${c['Comment'] ?? ''}',
    'index': '',
    if (c['Collation'] != null) 'collation': '${c['Collation']}',
  };
}

/// Add or change one column. Pops a map: {col, pos, after}.
class ColumnEditorScreen extends StatefulWidget {
  final String title;
  final Map<String, dynamic>? initial;
  final List<String> others; // the other columns, for "after column"
  final bool showIndex;
  final bool showPlacement;
  final String? afterColumn;
  const ColumnEditorScreen({
    super.key,
    required this.title,
    this.initial,
    this.others = const [],
    this.showIndex = false,
    this.showPlacement = false,
    this.afterColumn,
  });

  @override
  State<ColumnEditorScreen> createState() => _ColumnEditorScreenState();
}

class _ColumnEditorScreenState extends State<ColumnEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _len;
  late final TextEditingController _defv;
  late final TextEditingController _comment;
  String _type = 'INT';
  String _attr = '';
  bool _null = false;
  bool _ai = false;
  String _dt = 'NONE';
  String _index = '';
  String _pos = '';
  String _after = '';
  String? _collation;

  static const Map<String, String> _attrs = {
    '': 'None',
    'UNSIGNED': 'Unsigned',
    'UNSIGNED ZEROFILL': 'Unsigned zerofill',
    'ON UPDATE CURRENT_TIMESTAMP': 'On update current timestamp',
  };
  static const Map<String, String> _defaults = {
    'NONE': 'No default',
    'USER': 'A value',
    'NULL': 'NULL',
    'CURRENT_TIMESTAMP': 'Current timestamp',
  };
  static const Map<String, String> _indexes = {
    '': 'No index',
    'PRIMARY': 'Primary key',
    'UNIQUE': 'Unique',
    'INDEX': 'Index',
    'FULLTEXT': 'Full-text',
  };

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _name = TextEditingController(text: '${i?['name'] ?? ''}');
    _len = TextEditingController(text: '${i?['length'] ?? ''}');
    _defv = TextEditingController(text: '${i?['default'] ?? ''}');
    _comment = TextEditingController(text: '${i?['comment'] ?? ''}');
    if (i != null) {
      _type = '${i['type']}';
      _attr = '${i['attr'] ?? ''}';
      _null = i['null'] == true;
      _ai = i['ai'] == true;
      _dt = '${i['default_type'] ?? 'NONE'}';
      _index = '${i['index'] ?? ''}';
      if (i['collation'] != null) _collation = '${i['collation']}';
    } else {
      _type = 'INT';
      _dt = 'NONE';
    }
    if (widget.afterColumn != null && widget.others.contains(widget.afterColumn)) {
      _pos = 'AFTER';
      _after = widget.afterColumn!;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _len.dispose();
    _defv.dispose();
    _comment.dispose();
    super.dispose();
  }

  bool get _isList => _type == 'ENUM' || _type == 'SET';

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast(context, 'Enter a column name.');
      return;
    }
    if (_isList && _len.text.trim().isEmpty) {
      toast(context, '$_type needs its values, one per line.');
      return;
    }
    if (_pos == 'AFTER' && _after.isEmpty) {
      toast(context, 'Choose the column to place it after.');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'col': <String, dynamic>{
        'name': name,
        'type': _type,
        'length': _len.text.trim(),
        'attr': _attr,
        'null': _null,
        'default_type': _dt,
        'default': _defv.text,
        'ai': _ai,
        'comment': _comment.text.trim(),
        'index': _index,
        if (_collation != null) 'collation': _collation,
      },
      'pos': _pos,
      'after': _pos == 'AFTER' ? _after : '',
    });
  }

  @override
  Widget build(BuildContext context) {
    final types = <String>{...kColTypes, _type}.toList();
    final editing = widget.initial != null;
    final posLabel = _pos == 'FIRST' ? 'First column' : (_pos == 'AFTER' ? 'After a column' : (editing ? 'Keep the position' : 'At the end'));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [TextButton(onPressed: _save, child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _name, autofocus: !editing, decoration: const InputDecoration(labelText: 'Column name')),
          const SizedBox(height: 14),
          PickField(
            label: 'Type',
            value: _type,
            onTap: () async {
              final r = await pickOne(context, 'Type', [for (final t in types) MapEntry(t, t)], _type);
              if (r != null) setState(() => _type = r);
            },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _len,
            minLines: _isList ? 3 : 1,
            maxLines: _isList ? 6 : 1,
            decoration: InputDecoration(
              labelText: _isList ? 'Values (one per line)' : 'Length (optional, for example 255 or 10,2)',
            ),
          ),
          const SizedBox(height: 14),
          PickField(
            label: 'Attributes',
            value: _attrs[_attr] ?? _attr,
            onTap: () async {
              final r = await pickOne(context, 'Attributes', [for (final e in _attrs.entries) MapEntry(e.key, e.value)], _attr);
              if (r != null) setState(() => _attr = r);
            },
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Allow NULL'), value: _null, onChanged: (v) => setState(() => _null = v)),
          PickField(
            label: 'Default',
            value: _defaults[_dt] ?? _dt,
            onTap: () async {
              final r = await pickOne(context, 'Default', [for (final e in _defaults.entries) MapEntry(e.key, e.value)], _dt);
              if (r != null) setState(() => _dt = r);
            },
          ),
          if (_dt == 'USER') ...[
            const SizedBox(height: 14),
            TextField(controller: _defv, decoration: const InputDecoration(labelText: 'Default value')),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto increment'),
            subtitle: const Text('For a whole-number key such as id'),
            value: _ai,
            onChanged: (v) => setState(() => _ai = v),
          ),
          if (widget.showIndex) ...[
            PickField(
              label: 'Index',
              value: _indexes[_index] ?? _index,
              onTap: () async {
                final r = await pickOne(context, 'Index', [for (final e in _indexes.entries) MapEntry(e.key, e.value)], _index);
                if (r != null) setState(() => _index = r);
              },
            ),
            const SizedBox(height: 14),
          ],
          TextField(controller: _comment, decoration: const InputDecoration(labelText: 'Comment (optional)')),
          if (widget.showPlacement) ...[
            const SizedBox(height: 14),
            PickField(
              label: 'Position',
              value: posLabel,
              onTap: () async {
                final r = await pickOne(
                  context,
                  'Position',
                  [
                    MapEntry('', editing ? 'Keep the position' : 'At the end'),
                    const MapEntry('FIRST', 'First column'),
                    if (widget.others.isNotEmpty) const MapEntry('AFTER', 'After a column'),
                  ],
                  _pos,
                );
                if (r != null) setState(() => _pos = r);
              },
            ),
            if (_pos == 'AFTER') ...[
              const SizedBox(height: 14),
              PickField(
                label: 'After column',
                value: _after,
                onTap: () async {
                  final r = await pickOne(context, 'After column', [for (final c in widget.others) MapEntry(c, c)], _after);
                  if (r != null) setState(() => _after = r);
                },
              ),
            ],
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Choose the kind and columns of a new index. Returns {kind, name, cols}.
Future<Map<String, dynamic>?> showIndexDialog(BuildContext context, List<String> cols) {
  var kind = 'INDEX';
  final name = TextEditingController();
  final chosen = <String>[];
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Add index'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final k in const ['INDEX', 'UNIQUE', 'PRIMARY', 'FULLTEXT'])
                      ChoiceChip(label: Text(k == 'PRIMARY' ? 'Primary key' : k[0] + k.substring(1).toLowerCase()), selected: kind == k, onSelected: (_) => set(() => kind = k)),
                  ],
                ),
                if (kind != 'PRIMARY') ...[
                  const SizedBox(height: 8),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Index name (optional)')),
                ],
                const SizedBox(height: 12),
                const Text('Columns (tap in the order you want)', style: TextStyle(fontWeight: FontWeight.w600)),
                for (final c in cols)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(c),
                    secondary: chosen.contains(c) ? Text('${chosen.indexOf(c) + 1}') : null,
                    value: chosen.contains(c),
                    onChanged: (v) => set(() {
                      if (v == true) {
                        chosen.add(c);
                      } else {
                        chosen.remove(c);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (chosen.isEmpty) {
                toast(ctx, 'Choose at least one column.');
                return;
              }
              Navigator.pop(ctx, <String, dynamic>{'kind': kind, 'name': kind == 'PRIMARY' ? '' : name.text.trim(), 'cols': List<String>.of(chosen)});
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}

/// Add a relation (foreign key) from one column to a column of another table in the same database.
class FkDialog extends StatefulWidget {
  final String db;
  final String table;
  final List<String> cols;
  const FkDialog({super.key, required this.db, required this.table, required this.cols});

  @override
  State<FkDialog> createState() => _FkDialogState();
}

class _FkDialogState extends State<FkDialog> {
  final TextEditingController _name = TextEditingController();
  List<String> _tables = [];
  List<String> _rcols = [];
  String _local = '';
  String _rtbl = '';
  String _rcol = '';
  String _del = 'RESTRICT';
  String _upd = 'RESTRICT';
  bool _loading = true;

  static const List<String> _rules = ['RESTRICT', 'CASCADE', 'SET NULL', 'NO ACTION'];

  @override
  void initState() {
    super.initState();
    _loadTables();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadTables() async {
    try {
      final t = await DbApi.tables(widget.db);
      if (!mounted) return;
      setState(() {
        _tables = [for (final x in t) if (!'${x['type']}'.toUpperCase().contains('VIEW')) '${x['name']}'];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showError(context, e);
      }
    }
  }

  Future<void> _loadCols(String t) async {
    try {
      final s = await DbApi.structure(widget.db, t);
      if (!mounted) return;
      setState(() {
        _rcols = [for (final c in (s['columns'] as List? ?? const [])) '${(c as Map)['Field']}'];
        _rcol = '';
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add relation'),
      content: SizedBox(
        width: double.maxFinite,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name (optional)')),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'Column in ${widget.table}',
                      value: _local,
                      onTap: () async {
                        final r = await pickOne(context, 'Column', [for (final c in widget.cols) MapEntry(c, c)], _local);
                        if (r != null) setState(() => _local = r);
                      },
                    ),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'Points to table',
                      value: _rtbl,
                      onTap: () async {
                        final r = await pickOne(context, 'Table', [for (final t in _tables) MapEntry(t, t)], _rtbl);
                        if (r != null) {
                          setState(() => _rtbl = r);
                          _loadCols(r);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'Points to column',
                      value: _rcol,
                      onTap: () async {
                        if (_rtbl.isEmpty) {
                          toast(context, 'Choose the table first.');
                          return;
                        }
                        final r = await pickOne(context, 'Column', [for (final c in _rcols) MapEntry(c, c)], _rcol);
                        if (r != null) setState(() => _rcol = r);
                      },
                    ),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'On delete',
                      value: _del,
                      onTap: () async {
                        final r = await pickOne(context, 'On delete', [for (final x in _rules) MapEntry(x, x)], _del);
                        if (r != null) setState(() => _del = r);
                      },
                    ),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'On update',
                      value: _upd,
                      onTap: () async {
                        final r = await pickOne(context, 'On update', [for (final x in _rules) MapEntry(x, x)], _upd);
                        if (r != null) setState(() => _upd = r);
                      },
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (_local.isEmpty || _rtbl.isEmpty || _rcol.isEmpty) {
              toast(context, 'Choose the column and what it points to.');
              return;
            }
            Navigator.pop(context, <String, dynamic>{
              'name': _name.text.trim(),
              'cols': [_local],
              'rdb': widget.db,
              'rtbl': _rtbl,
              'rcols': [_rcol],
              'del': _del,
              'upd': _upd,
            });
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

/// Build a new table: name, columns, engine, collation. Pops true when it was created.
class CreateTableScreen extends StatefulWidget {
  final String db;
  const CreateTableScreen({super.key, required this.db});

  @override
  State<CreateTableScreen> createState() => _CreateTableScreenState();
}

class _CreateTableScreenState extends State<CreateTableScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _comment = TextEditingController();
  final List<Map<String, dynamic>> _cols = [];
  List<String> _engines = [];
  List<String> _collations = [];
  String _engine = '';
  String _collation = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _cols.add(_idColumn());
    _loadOptions();
  }

  @override
  void dispose() {
    _name.dispose();
    _comment.dispose();
    super.dispose();
  }

  Map<String, dynamic> _idColumn() => <String, dynamic>{
        'name': 'id',
        'type': 'INT',
        'length': '',
        'attr': 'UNSIGNED',
        'null': false,
        'default_type': 'NONE',
        'default': '',
        'ai': true,
        'comment': '',
        'index': 'PRIMARY',
      };

  Future<void> _loadOptions() async {
    try {
      final c = await DbApi.charsets();
      if (!mounted) return;
      setState(() {
        _engines = [for (final e in (c['engines'] as List? ?? const [])) '$e'];
        _collations = [for (final x in (c['collations'] as List? ?? const [])) '${(x as Map)['n']}'];
      });
    } catch (_) {}
  }

  Future<void> _editColumn(int? at) async {
    final others = <String>[for (var i = 0; i < _cols.length; i++) if (i != at) '${_cols[i]['name']}'];
    final r = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => ColumnEditorScreen(
          title: at == null ? 'Add column' : 'Edit column',
          initial: at == null ? null : _cols[at],
          others: others,
          showIndex: true,
        ),
      ),
    );
    if (r == null || !mounted) return;
    final col = Map<String, dynamic>.from(r['col'] as Map);
    setState(() {
      if (at == null) {
        _cols.add(col);
      } else {
        _cols[at] = col;
      }
    });
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast(context, 'Enter a table name.');
      return;
    }
    if (_cols.isEmpty) {
      toast(context, 'Add at least one column.');
      return;
    }
    setState(() => _busy = true);
    try {
      await DbApi.createTable(widget.db, name, _cols, {
        'engine': _engine,
        'collation': _collation,
        'comment': _comment.text.trim(),
      });
      if (!mounted) return;
      toast(context, 'Table "$name" created');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('New table'),
        actions: [
          TextButton(
            onPressed: _busy ? null : _create,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Create', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('In ${widget.db}', style: TextStyle(color: context.muted)),
          const SizedBox(height: 8),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Table name')),
          const SizedBox(height: 16),
          Text('Columns (${_cols.length})', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          const SizedBox(height: 6),
          for (var i = 0; i < _cols.length; i++)
            Card(
              elevation: 0,
              color: context.cardBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
              child: ListTile(
                onTap: () => _editColumn(i),
                leading: _cols[i]['index'] == 'PRIMARY' ? const Icon(Icons.vpn_key, size: 18, color: kYellow) : const Icon(Icons.view_column_outlined, size: 20),
                title: Text('${_cols[i]['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([
                  '${_cols[i]['type']}${'${_cols[i]['length']}'.isNotEmpty && _cols[i]['type'] != 'ENUM' && _cols[i]['type'] != 'SET' ? '(${_cols[i]['length']})' : ''}',
                  if (_cols[i]['null'] == true) 'NULL',
                  if (_cols[i]['ai'] == true) 'auto increment',
                  if ('${_cols[i]['index']}'.isNotEmpty && _cols[i]['index'] != 'PRIMARY') '${_cols[i]['index']}'.toLowerCase(),
                ].join('  -  ')),
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _cols.removeAt(i))),
              ),
            ),
          Row(
            children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _editColumn(null), icon: const Icon(Icons.add), label: const Text('Add column'))),
              if (!_cols.any((c) => c['name'] == 'id')) ...[
                const SizedBox(width: 8),
                OutlinedButton(onPressed: () => setState(() => _cols.insert(0, _idColumn())), child: const Text('Add id')),
              ],
            ],
          ),
          const SizedBox(height: 20),
          PickField(
            label: 'Engine',
            value: _engine.isEmpty ? 'Server default' : _engine,
            onTap: () async {
              final r = await pickOne(context, 'Engine', [const MapEntry('', 'Server default'), for (final e in _engines) MapEntry(e, e)], _engine);
              if (r != null) setState(() => _engine = r);
            },
          ),
          const SizedBox(height: 14),
          PickField(
            label: 'Collation',
            value: _collation.isEmpty ? 'Database default' : _collation,
            onTap: () async {
              final r = await pickOne(context, 'Collation', [const MapEntry('', 'Database default'), for (final c in _collations) MapEntry(c, c)], _collation);
              if (r != null) setState(() => _collation = r);
            },
          ),
          const SizedBox(height: 14),
          TextField(controller: _comment, decoration: const InputDecoration(labelText: 'Comment (optional)')),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

String errMessage(Object e) => e is ApiException ? e.message : '$e';
