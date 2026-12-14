import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';
import 'sql_editor_screen.dart';
import 'structure_editor.dart';

/// Views, routines (procedures and functions), triggers and events of one database.
class DbObjectsScreen extends StatefulWidget {
  final String db;
  const DbObjectsScreen({super.key, required this.db});

  @override
  State<DbObjectsScreen> createState() => _DbObjectsScreenState();
}

class _DbObjectsScreenState extends State<DbObjectsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _views = [];
  List<Map<String, dynamic>> _routines = [];
  List<Map<String, dynamic>> _triggers = [];
  List<Map<String, dynamic>> _events = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _l(dynamic v) => [for (final e in (v as List? ?? const [])) Map<String, dynamic>.from(e as Map)];

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final o = await DbApi.objects(widget.db);
      final t = await DbApi.tables(widget.db);
      if (!mounted) return;
      setState(() {
        _routines = _l(o['routines']);
        _triggers = _l(o['triggers']);
        _events = _l(o['events']);
        _views = [for (final x in t) if ('${x['type']}'.toUpperCase().contains('VIEW')) x];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : '$e';
        });
      }
    }
  }

  Future<void> _show(String type, String name) async {
    try {
      final sql = await DbApi.objectDef(widget.db, type, name);
      if (!mounted) return;
      final act = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(name),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(child: SelectableText(sql.isEmpty ? '(no definition available)' : sql, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12))),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'drop'), child: Text('Delete', style: TextStyle(color: Colors.red.shade400))),
            TextButton(onPressed: () => Navigator.pop(ctx, 'copy'), child: const Text('Copy')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );
      if (!mounted) return;
      if (act == 'copy') {
        await Clipboard.setData(ClipboardData(text: sql));
        if (mounted) toast(context, 'Copied');
      } else if (act == 'drop') {
        final ok = await confirmDialog(context, 'Delete $name?', 'This $type will be deleted permanently.', action: 'Delete', danger: true);
        if (!ok || !mounted) return;
        await DbApi.objectDrop(widget.db, type, name);
        await _load();
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  static const Map<String, String> _templates = {
    'PROCEDURE': 'DELIMITER \$\$\nCREATE PROCEDURE `my_proc`(IN p_id INT)\nBEGIN\n  SELECT * FROM `table_name` WHERE id = p_id;\nEND\$\$\nDELIMITER ;',
    'FUNCTION': 'DELIMITER \$\$\nCREATE FUNCTION `my_func`(p INT) RETURNS INT\nDETERMINISTIC\nBEGIN\n  RETURN p * 2;\nEND\$\$\nDELIMITER ;',
    'TRIGGER': 'DELIMITER \$\$\nCREATE TRIGGER `my_trigger` BEFORE INSERT ON `table_name`\nFOR EACH ROW\nBEGIN\n  SET NEW.created_at = NOW();\nEND\$\$\nDELIMITER ;',
    'EVENT': 'CREATE EVENT `my_event`\nON SCHEDULE EVERY 1 DAY\nDO\n  DELETE FROM `table_name` WHERE created_at < NOW() - INTERVAL 30 DAY;',
    'VIEW': 'CREATE VIEW `my_view` AS\nSELECT * FROM `table_name`;',
  };

  Future<void> _new() async {
    final t = await pickOne(
      context,
      'Create new',
      const [
        MapEntry('PROCEDURE', 'Procedure'),
        MapEntry('FUNCTION', 'Function'),
        MapEntry('TRIGGER', 'Trigger'),
        MapEntry('EVENT', 'Event'),
        MapEntry('VIEW', 'View'),
      ],
      '',
    );
    if (t == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SqlEditorScreen(db: widget.db, initialSql: _templates[t] ?? '')));
    if (mounted) _load();
  }

  Widget _head(String t, int n) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text('$t ($n)', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
      );

  Widget _row(IconData icon, String title, String sub, VoidCallback onTap) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          leading: Container(width: 40, height: 40, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: context.accent, size: 21)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: sub.isEmpty ? null : Text(sub),
          onTap: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final empty = _views.isEmpty && _routines.isEmpty && _triggers.isEmpty && _events.isEmpty;
    return Scaffold(
      floatingActionButton: GradientFab(onPressed: _new, icon: Icons.add, label: 'New'),
      appBar: AppBar(
        title: Text('Objects in ${widget.db}', overflow: TextOverflow.ellipsis),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : empty
                  ? const Center(child: Text('No views, routines, triggers or events'))
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 88),
                      children: [
                        if (_views.isNotEmpty) _head('Views', _views.length),
                        for (final v in _views) _row(Icons.visibility_outlined, '${v['name']}', '', () => _show('VIEW', '${v['name']}')),
                        if (_routines.isNotEmpty) _head('Routines', _routines.length),
                        for (final r in _routines)
                          _row(Icons.functions, '${r['name']}', '${r['type']}${'${r['returns'] ?? ''}'.isNotEmpty ? '  -  returns ${r['returns']}' : ''}', () => _show('${r['type']}'.toUpperCase(), '${r['name']}')),
                        if (_triggers.isNotEmpty) _head('Triggers', _triggers.length),
                        for (final t in _triggers)
                          _row(Icons.bolt_outlined, '${t['name']}', '${t['timing']} ${t['event']} on ${t['tbl']}', () => _show('TRIGGER', '${t['name']}')),
                        if (_events.isNotEmpty) _head('Events', _events.length),
                        for (final e in _events)
                          _row(Icons.schedule, '${e['name']}', '${e['status']}  -  every ${e['iv']} ${e['inf']}', () => _show('EVENT', '${e['name']}')),
                      ],
                    ),
    );
  }
}
