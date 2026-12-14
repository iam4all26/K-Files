import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

/// Running MySQL connections and queries, with a button to stop one.
class ProcessListScreen extends StatefulWidget {
  const ProcessListScreen({super.key});

  @override
  State<ProcessListScreen> createState() => _ProcessListScreenState();
}

class _ProcessListScreenState extends State<ProcessListScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;
  bool _auto = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final r = await DbApi.processList();
      if (!mounted) return;
      setState(() {
        _rows = [for (final x in r) if ('${x['Info']}'.trim().toUpperCase() != 'SHOW FULL PROCESSLIST') x];
        _loading = false;
        _error = null;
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

  void _setAuto(bool v) {
    setState(() => _auto = v);
    _timer?.cancel();
    if (v) _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load(quiet: true));
  }

  Future<void> _kill(Map<String, dynamic> r) async {
    final id = DbApi.n(r['Id']).toInt();
    final ok = await confirmDialog(context, 'Stop process $id?', 'The connection of "${r['User']}" will be closed and its query stopped.', action: 'Stop', danger: true);
    if (!ok || !mounted) return;
    try {
      await DbApi.kill(id);
      await _load(quiet: true);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MySQL processes'),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => _load()),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : Column(
                  children: [
                    SwitchListTile(dense: true, title: const Text('Refresh every 5 seconds'), value: _auto, onChanged: _setAuto),
                    Expanded(
                      child: _rows.isEmpty
                          ? const Center(child: Text('No other processes running'))
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                              children: [
                                for (final r in _rows)
                                  Card(
                                    elevation: 0,
                                    color: context.cardBg,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text('#${r['Id']}  ${r['User']}  -  ${r['db'] ?? 'no database'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                                Text('${r['Command']}  -  ${r['Time']} s${'${r['State'] ?? ''}'.isNotEmpty ? '  -  ${r['State']}' : ''}', style: TextStyle(color: context.muted, fontSize: 12)),
                                                if (r['Info'] != null && '${r['Info']}'.trim().isNotEmpty)
                                                  Padding(
                                                    padding: const EdgeInsets.only(top: 6),
                                                    child: Text('${r['Info']}', maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11)),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          IconButton(tooltip: 'Stop', icon: Icon(Icons.stop_circle_outlined, color: Colors.red.shade400), onPressed: () => _kill(r)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
    );
  }
}
