import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';
import 'user_privs_screen.dart';

class MysqlUsersScreen extends StatefulWidget {
  const MysqlUsersScreen({super.key});

  @override
  State<MysqlUsersScreen> createState() => _MysqlUsersScreenState();
}

class _MysqlUsersScreenState extends State<MysqlUsersScreen> {
  List<Map<String, dynamic>> _users = [];
  String _mode = '';
  bool _loading = true;
  String? _error;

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
      final r = await DbApi.usersList();
      if (!mounted) return;
      setState(() {
        _mode = '${r['mode'] ?? ''}';
        _users = (r['data'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : '$e'; });
    }
  }

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _add() => _guard(() async {
        final name = await promptText(context, 'Add user', label: 'Username', action: 'Next');
        if (name == null || name.isEmpty) return;
        if (!mounted) return;
        final pw = await promptText(context, 'Password for $name', label: 'Password', action: 'Create');
        if (pw == null || pw.isEmpty) return;
        await DbApi.userCreate(name, 'localhost', pw);
        await _load();
      });

  Future<void> _password(Map<String, dynamic> u) => _guard(() async {
        final pw = await promptText(context, 'New password for ${u['name']}', label: 'Password', action: 'Change');
        if (pw == null || pw.isEmpty) return;
        await DbApi.userPassword('${u['name']}', '${u['host']}', pw);
        if (mounted) toast(context, 'Password changed');
      });

  Future<void> _delete(Map<String, dynamic> u) => _guard(() async {
        final ok = await confirmDialog(context, 'Delete user', 'Delete MySQL user "${u['name']}"? Applications using it will stop working.', action: 'Delete', danger: true);
        if (!ok) return;
        await DbApi.userDelete('${u['name']}', '${u['host']}');
        await _load();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MySQL Users'), actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add User')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_mode == 'cpanel' ? 'Users are managed through cPanel.' : 'Users are managed with SQL.', style: TextStyle(color: context.muted)),
                    ),
                    if (_users.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No users'))),
                    for (final u in _users)
                      Card(
                        elevation: 0,
                        color: context.cardBg,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        child: ListTile(
                          leading: CircleAvatar(backgroundColor: context.soft, child: Icon(Icons.person, color: context.accent)),
                          title: Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text('Host: ${u['host']}  -  ${(u['dbs'] as List?)?.length ?? 0} database(s)'),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'privs') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => UserPrivsScreen(user: '${u['name']}', host: '${u['host']}'))).then((_) => _load());
                              if (v == 'pw') _password(u);
                              if (v == 'del') _delete(u);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'privs', child: Text('Privileges...')),
                              PopupMenuItem(value: 'pw', child: Text('Change password')),
                              PopupMenuItem(value: 'del', child: Text('Delete')),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
