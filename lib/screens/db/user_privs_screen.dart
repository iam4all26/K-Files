import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

/// What one MySQL user may do in each database.
class UserPrivsScreen extends StatefulWidget {
  final String user;
  final String host;
  const UserPrivsScreen({super.key, required this.user, required this.host});

  @override
  State<UserPrivsScreen> createState() => _UserPrivsScreenState();
}

class _UserPrivsScreenState extends State<UserPrivsScreen> {
  static const String _all = 'ALL PRIVILEGES';
  static const Set<String> _system = {'information_schema', 'performance_schema', 'mysql', 'sys'};

  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<String> _privs = [];
  List<String> _dbs = [];
  final Map<String, Set<String>> _cur = {};
  final Map<String, Set<String>> _orig = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final privs = await DbApi.privilegeNames();
      final granted = await DbApi.userPrivs(widget.user, widget.host);
      var names = <String>[];
      try {
        names = [for (final d in await DbApi.databases()) '${d['name']}'];
      } catch (_) {}
      if (!mounted) return;
      final all = <String>{...names.where((n) => !_system.contains(n.toLowerCase())), ...granted.keys}.toList()..sort();
      setState(() {
        _privs = privs;
        _dbs = all;
        _cur.clear();
        _orig.clear();
        for (final d in all) {
          final g = (granted[d] ?? const <String>[]).toSet();
          _cur[d] = Set<String>.of(g);
          _orig[d] = Set<String>.of(g);
        }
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

  bool _changed(String d) {
    final a = _cur[d] ?? <String>{};
    final b = _orig[d] ?? <String>{};
    return a.length != b.length || !a.containsAll(b);
  }

  String _summary(String d) {
    final s = _cur[d] ?? <String>{};
    if (s.contains(_all)) return 'All privileges';
    if (s.isEmpty) return 'No access';
    return '${s.length} privilege(s)';
  }

  void _setAll(String d, bool on) => setState(() => _cur[d] = on ? {_all} : <String>{});

  void _toggle(String d, String p, bool on) => setState(() {
        final s = _cur[d] ?? <String>{};
        if (s.contains(_all)) {
          s
            ..clear()
            ..addAll(_privs);
        }
        if (on) {
          s.add(p);
        } else {
          s.remove(p);
        }
        _cur[d] = s;
      });

  Future<void> _save() async {
    final map = <String, List<String>>{
      for (final d in _dbs)
        if (_changed(d)) d: (_cur[d] ?? <String>{}).toList(),
    };
    if (map.isEmpty) {
      toast(context, 'Nothing changed.');
      return;
    }
    final ok = await confirmDialog(context, 'Save privileges?', 'Changes will be applied to ${map.length} database(s) for ${widget.user}.', action: 'Save');
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await DbApi.userPrivsSet(widget.user, widget.host, map);
      if (!mounted) return;
      toast(context, 'Privileges saved');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _dbs.any(_changed);
    return Scaffold(
      appBar: AppBar(
        title: Text('Privileges: ${widget.user}', overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: (_saving || !dirty) ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text('Save', style: TextStyle(color: dirty ? Colors.white : Colors.white54, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  children: [
                    if (_dbs.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No databases'))),
                    for (final d in _dbs)
                      Card(
                        elevation: 0,
                        color: context.cardBg,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          leading: Icon(Icons.storage_outlined, color: _changed(d) ? kYellow : context.accent),
                          title: Text(d, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('${_summary(d)}${_changed(d) ? '  -  changed' : ''}'),
                          children: [
                            SwitchListTile(
                              dense: true,
                              title: const Text('All privileges'),
                              value: (_cur[d] ?? <String>{}).contains(_all),
                              onChanged: (v) => _setAll(d, v),
                            ),
                            for (final p in _privs)
                              CheckboxListTile(
                                dense: true,
                                controlAffinity: ListTileControlAffinity.leading,
                                title: Text(p),
                                value: (_cur[d] ?? <String>{}).contains(_all) || (_cur[d] ?? <String>{}).contains(p),
                                onChanged: (v) => _toggle(d, p, v == true),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }
}
