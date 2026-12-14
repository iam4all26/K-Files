import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

/// Scans the chosen tables for passwords, emails, tokens and similar data, and lets the person choose what to hide in the export.
/// Pops {mode, rules, count, tables} for the export options, or nothing when cancelled.
class MaskReviewScreen extends StatefulWidget {
  final String db;
  final List<String> tables;
  final Map<String, dynamic>? initial;
  const MaskReviewScreen({super.key, required this.db, required this.tables, this.initial});

  @override
  State<MaskReviewScreen> createState() => _MaskReviewScreenState();
}

class _MaskReviewScreenState extends State<MaskReviewScreen> {
  bool _loading = true;
  String? _error;
  bool _limited = false;
  Map<String, String> _labels = {};
  List<Map<String, dynamic>> _tables = [];
  final Map<String, Set<String>> _cols = {};
  final Set<String> _kv = {};
  String _mode = 'stars';

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DbApi.exportScan(widget.db, widget.tables);
      final list = (r['tables'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final labels = (r['labels'] is Map) ? Map<String, dynamic>.from(r['labels'] as Map).map((k, v) => MapEntry(k, '$v')) : <String, String>{};
      // restore an earlier choice, otherwise tick what looks sensitive
      final prevRules = (widget.initial?['rules'] is Map) ? Map<String, dynamic>.from(widget.initial!['rules'] as Map) : null;
      if (widget.initial?['mode'] is String) _mode = widget.initial!['mode'] as String;
      for (final t in list) {
        final name = '${t['name']}';
        final set = <String>{};
        final cols = (t['cols'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        if (prevRules != null) {
          final pr = prevRules[name];
          if (pr is Map && pr['cols'] is Map) set.addAll((pr['cols'] as Map).keys.map((k) => '$k'));
          if (pr is Map && pr['kv'] != null) _kv.add(name);
        } else {
          for (final c in cols) {
            if (c['ok'] == true && '${c['kind'] ?? ''}'.isNotEmpty) set.add('${c['name']}');
          }
          if (t['kv'] != null) _kv.add(name);
        }
        _cols[name] = set;
      }
      list.sort((a, b) {
        int score(Map<String, dynamic> t) => (_cols['${t['name']}']?.length ?? 0) + (_kv.contains('${t['name']}') ? 1 : 0);
        final d = score(b).compareTo(score(a));
        return d != 0 ? d : '${a['name']}'.compareTo('${b['name']}');
      });
      if (!mounted) return;
      setState(() {
        _tables = list;
        _labels = labels;
        _limited = r['limited'] == true;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : '$e'; });
    }
  }

  int get _count => _cols.values.fold<int>(0, (a, s) => a + s.length) + _kv.length;

  void _use() {
    final rules = <String, dynamic>{};
    for (final t in _tables) {
      final name = '${t['name']}';
      final kinds = <String, String>{};
      for (final c in (t['cols'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(c as Map);
        final cn = '${m['name']}';
        if (_cols[name]?.contains(cn) ?? false) {
          final k = '${m['kind'] ?? ''}';
          kinds[cn] = k.isEmpty ? 'secret' : k;
        }
      }
      final kv = _kv.contains(name) && t['kv'] is Map ? Map<String, dynamic>.from(t['kv'] as Map) : null;
      if (kinds.isNotEmpty || kv != null) {
        rules[name] = {'cols': kinds, if (kv != null) 'kv': {'k': '${kv['k']}', 'v': '${kv['v']}'}};
      }
    }
    Navigator.pop(context, {'mode': _mode, 'rules': rules, 'count': _count, 'tables': widget.tables});
  }

  Widget _tableTile(Map<String, dynamic> t) {
    final name = '${t['name']}';
    final cols = (t['cols'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).where((c) => c['ok'] == true).toList();
    cols.sort((a, b) {
      final fa = '${a['kind'] ?? ''}'.isNotEmpty ? 0 : 1;
      final fb = '${b['kind'] ?? ''}'.isNotEmpty ? 0 : 1;
      return fa.compareTo(fb);
    });
    final kv = t['kv'] is Map ? Map<String, dynamic>.from(t['kv'] as Map) : null;
    final flagged = cols.where((c) => '${c['kind'] ?? ''}'.isNotEmpty).length + (kv != null ? 1 : 0);
    final chosen = (_cols[name]?.length ?? 0) + (_kv.contains(name) ? 1 : 0);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: chosen > 0 ? context.accent : context.line)),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      leading: Icon(Icons.table_rows_outlined, color: context.accent),
      initiallyExpanded: flagged > 0,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(flagged == 0 ? 'Nothing looks sensitive' : '$chosen hidden, $flagged flagged', style: TextStyle(color: chosen > 0 ? context.accent : context.muted, fontSize: 12)),
      children: [
        for (final c in cols)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _cols[name]?.contains('${c['name']}') ?? false,
            onChanged: (v) => setState(() {
              final s = _cols.putIfAbsent(name, () => <String>{});
              if (v == true) {
                s.add('${c['name']}');
              } else {
                s.remove('${c['name']}');
              }
            }),
            title: Text('${c['name']}   ${c['type']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: '${c['kind'] ?? ''}'.isEmpty
                ? const Text('Not flagged', style: TextStyle(fontSize: 12))
                : Text('${_labels['${c['kind']}'] ?? c['kind']}: ${c['why']}${c['n'] != null ? '  -  ${c['n']} values' : ''}', style: const TextStyle(fontSize: 12)),
          ),
        if (kv != null)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _kv.contains(name),
            onChanged: (v) => setState(() {
              if (v == true) {
                _kv.add(name);
              } else {
                _kv.remove(name);
              }
            }),
            title: Text('Hide the value of ${kv['hits']} sensitive setting(s)'),
            subtitle: Text('Settings table (${kv['k']} / ${kv['v']}). For example: ${((kv['examples'] as List?) ?? const []).join(', ')}', style: const TextStyle(fontSize: 12)),
          ),
      ],
    ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Row(children: [Icon(Icons.visibility_off_outlined, size: 22), SizedBox(width: 10), Text('Hide sensitive data')])),
      body: _loading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('Looking for passwords, emails, phone numbers and tokens...', textAlign: TextAlign.center),
                ]),
              ),
            )
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _scan)
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('How to hide', style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Wrap(spacing: 8, children: [
                          for (final m in const [['stars', 'Stars'], ['hidden', 'Hidden'], ['partial', 'Partial']])
                            ChoiceChip(label: Text(m[1]), selected: _mode == m[0], onSelected: (_) => setState(() => _mode = m[0])),
                        ]),
                        const SizedBox(height: 6),
                        Text(
                          _mode == 'stars'
                              ? 'Values become ********'
                              : (_mode == 'hidden' ? 'Values become [hidden]' : 'Emails and phone numbers keep a few letters (j***@g***.com); everything else becomes ********'),
                          style: TextStyle(color: context.muted, fontSize: 12),
                        ),
                        if (_limited)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('The scan stopped early to save time. Check the tables below yourself.', style: TextStyle(color: Colors.orange.shade700, fontSize: 12)),
                          ),
                      ])),
                    ),
                    Expanded(child: ListView(children: [for (final t in _tables) _tableTile(t)])),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        child: Row(children: [
                          Expanded(child: Text('$_count column(s) will be hidden', style: TextStyle(color: context.muted, fontWeight: FontWeight.w600))),
                          SizedBox(width: 170, child: GradientButton(label: 'Use this', icon: Icons.check, onPressed: _use)),
                        ]),
                      ),
                    ),
                  ],
                ),
    );
  }
}
