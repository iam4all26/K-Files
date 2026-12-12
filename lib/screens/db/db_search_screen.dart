import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'table_screen.dart';

/// Looks for a value in every table of a database and shows how many rows match in each.
class DbSearchScreen extends StatefulWidget {
  final String db;
  const DbSearchScreen({super.key, required this.db});

  @override
  State<DbSearchScreen> createState() => _DbSearchScreenState();
}

class _DbSearchScreenState extends State<DbSearchScreen> {
  final TextEditingController _term = TextEditingController();
  String _mode = 'contains';
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>>? _results;
  String _searched = '';

  static const Map<String, String> _modes = {
    'contains': 'Contains',
    'words': 'All words',
    'exact': 'Exact',
    'regex': 'Pattern (regex)',
  };

  @override
  void dispose() {
    _term.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final t = _term.text.trim();
    if (t.isEmpty) {
      toast(context, 'Type what to look for.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _results = null;
    });
    try {
      final r = await DbApi.searchDb(widget.db, t, _mode);
      if (!mounted) return;
      setState(() {
        _results = r;
        _searched = t;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ApiException ? e.message : '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _results;
    final hits = res == null ? <Map<String, dynamic>>[] : res.where((r) => DbApi.n(r['count']) > 0).toList();
    final fails = res == null ? <Map<String, dynamic>>[] : res.where((r) => r['error'] != null).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Search in ${widget.db}', overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _term,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: const InputDecoration(labelText: 'Look for', prefixIcon: Icon(Icons.search)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final e in _modes.entries) ChoiceChip(label: Text(e.value), selected: _mode == e.key, onSelected: (_) => setState(() => _mode = e.key)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: _busy ? null : _go,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search),
              label: Text(_busy ? 'Searching every table...' : 'Search'),
            ),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 16), child: SelectableText(_error!, style: TextStyle(color: Colors.red.shade400))),
          if (res != null) ...[
            const SizedBox(height: 16),
            Text(
              hits.isEmpty ? 'No matches in ${res.length} table(s).' : '${hits.length} of ${res.length} table(s) have matches',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final r in hits)
              Card(
                elevation: 0,
                color: context.cardBg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: ListTile(
                  leading: Icon(Icons.table_chart_outlined, color: context.accent),
                  title: Text('${r['table']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${DbApi.n(r['count']).toInt()} matching row(s)'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => TableScreen(db: widget.db, table: '${r['table']}', initialSearch: _mode == 'regex' ? '' : _searched),
                    ),
                  ),
                ),
              ),
            if (fails.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Could not search ${fails.length} table(s)', style: TextStyle(color: context.muted)),
              for (final r in fails) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${r['table']}: ${r['error']}', style: TextStyle(color: context.muted, fontSize: 12))),
            ],
          ],
        ],
      ),
    );
  }
}
