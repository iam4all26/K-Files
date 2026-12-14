import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import '../../ui/kit.dart';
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
        final nameC = TextEditingController();
        final pwC = TextEditingController();
        final hostC = TextEditingController(text: 'localhost');
        var newDb = false;
        var show = false;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: const Text('Add user'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: nameC, autofocus: true, decoration: const InputDecoration(labelText: 'Username')),
                    if (_mode != 'cpanel') ...[
                      const SizedBox(height: 12),
                      TextField(controller: hostC, decoration: const InputDecoration(labelText: 'Host (localhost, % for any)')),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: pwC,
                      obscureText: !show,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(icon: Icon(show ? Icons.visibility_off : Icons.visibility), onPressed: () => set(() => show = !show)),
                      ),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('Also create a database with the same name and give this user full access'),
                      value: newDb,
                      onChanged: (v) => set(() => newDb = v == true),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
              ],
            ),
          ),
        );
        final name = nameC.text.trim();
        final pw = pwC.text;
        final host = _mode == 'cpanel' ? 'localhost' : (hostC.text.trim().isEmpty ? 'localhost' : hostC.text.trim());
        nameC.dispose();
        pwC.dispose();
        hostC.dispose();
        if (ok != true) return;
        if (name.isEmpty || pw.isEmpty) {
          if (mounted) toast(context, 'Enter a username and a password.');
          return;
        }
        final created = await DbApi.userCreate(name, host, pw);
        var note = 'User "$created" created';
        if (newDb) {
          try {
            final dbn = await DbApi.createDb(created);
            await DbApi.userPrivsSet(created, host, {dbn: ['ALL PRIVILEGES']});
            note += ' with database "$dbn"';
          } catch (e) {
            if (mounted) await showError(context, 'The user was created, but the database step failed: ${e is ApiException ? e.message : e}');
          }
        }
        if (mounted) toast(context, note);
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

  PopupMenuItem<String> _mi(String v, IconData icon, String text) => PopupMenuItem(value: v, child: Row(children: [Icon(icon, size: 20, color: context.accent), const SizedBox(width: 12), Text(text)]));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Row(children: [Icon(Icons.group_outlined, size: 24), SizedBox(width: 10), Text('MySQL Users')]), actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)]),
      floatingActionButton: Container(
        decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(99), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(90), blurRadius: 16, offset: const Offset(0, 6))]),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: _add,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.person_add_alt, color: Colors.white), SizedBox(width: 8), Text('Add User', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))]),
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        Icon(Icons.info_outline, color: context.accent),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_mode == 'cpanel' ? 'Users are managed through cPanel.' : 'Users are managed with SQL.', style: const TextStyle(fontWeight: FontWeight.w600))),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    if (_users.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No users'))),
                    for (final u in _users)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                          leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: context.soft, shape: BoxShape.circle), child: Icon(Icons.person, color: context.accent)),
                          title: Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('Host: ${u['host']}  -  ${(u['dbs'] as List?)?.length ?? 0} database(s)'),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'privs') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => UserPrivsScreen(user: '${u['name']}', host: '${u['host']}'))).then((_) => _load());
                              if (v == 'pw') _password(u);
                              if (v == 'del') _delete(u);
                            },
                            itemBuilder: (_) => [
                              _mi('privs', Icons.vpn_key_outlined, 'Privileges...'),
                              _mi('pw', Icons.lock_outline, 'Change password'),
                              _mi('del', Icons.delete_outline, 'Delete'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
