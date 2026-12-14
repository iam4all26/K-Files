import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';

/// Link the account to cPanel, so databases and MySQL users are created and managed through cPanel (shared hosting).
class CpanelScreen extends StatefulWidget {
  const CpanelScreen({super.key});

  @override
  State<CpanelScreen> createState() => _CpanelScreenState();
}

class _CpanelScreenState extends State<CpanelScreen> {
  final TextEditingController _host = TextEditingController(text: '127.0.0.1');
  final TextEditingController _user = TextEditingController();
  final TextEditingController _token = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _linked = false;
  String _linkedUser = '';
  String? _error;
  String _grantNote = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _host.dispose();
    _user.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await DbApi.cpStatus();
      if (!mounted) return;
      setState(() {
        _linked = s['configured'] == true;
        _linkedUser = '${s['user'] ?? ''}';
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

  Future<void> _link() async {
    if (_user.text.trim().isEmpty || _token.text.trim().isEmpty) {
      toast(context, 'Enter your cPanel username and API token.');
      return;
    }
    setState(() => _busy = true);
    try {
      final n = await DbApi.cpSave(_host.text.trim(), _user.text.trim(), _token.text.trim());
      if (!mounted) return;
      _token.clear();
      toast(context, 'Linked. $n database(s) found.');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink() async {
    final ok = await confirmDialog(context, 'Unlink cPanel?', 'Databases and users will be managed with plain SQL again.', action: 'Unlink');
    if (!ok || !mounted) return;
    try {
      await DbApi.cpClear();
      if (mounted) setState(() => _grantNote = '');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _grantAll() async {
    setState(() => _busy = true);
    try {
      final r = await DbApi.cpGrantAll();
      if (!mounted) return;
      final bad = (r['failed'] as List? ?? const []).length;
      setState(() => _grantNote = 'Access granted on ${DbApi.n(r['granted']).toInt()} database(s)${bad > 0 ? ', $bad failed' : ''}.');
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('cPanel link')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: SelectableText(_error!, style: TextStyle(color: Colors.red.shade400))),
                if (_linked) ...[
                  Card(
                    elevation: 0,
                    color: context.cardBg,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
                    child: ListTile(
                      leading: const CircleAvatar(backgroundColor: Color(0xFF2E7D32), child: Icon(Icons.check, color: Colors.white)),
                      title: const Text('Linked to cPanel', style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(_linkedUser),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'New databases and MySQL users are created through cPanel, with your account prefix. Use the button below when a database made in cPanel does not show up for your MySQL user.',
                    style: TextStyle(color: context.muted),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _grantAll,
                      icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lock_open),
                      label: const Text('Give my MySQL user access to all databases'),
                    ),
                  ),
                  if (_grantNote.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_grantNote)),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(onPressed: _busy ? null : _unlink, icon: const Icon(Icons.link_off), label: const Text('Unlink cPanel')),
                ] else ...[
                  Text(
                    'On shared hosting your MySQL user usually cannot create databases or users. Link cPanel with an API token and the app does it through cPanel instead.\n\nIn cPanel open Security, then Manage API Tokens, create a token, and paste it here. The token is saved on your server only.',
                    style: TextStyle(color: context.muted),
                  ),
                  const SizedBox(height: 16),
                  TextField(controller: _host, decoration: const InputDecoration(labelText: 'cPanel host (127.0.0.1 works on most hosts)')),
                  const SizedBox(height: 12),
                  TextField(controller: _user, decoration: const InputDecoration(labelText: 'cPanel username')),
                  const SizedBox(height: 12),
                  TextField(controller: _token, obscureText: true, decoration: const InputDecoration(labelText: 'API token')),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _link,
                      icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
                      label: const Text('Link cPanel'),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
