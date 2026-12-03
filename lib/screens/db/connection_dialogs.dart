import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';

/// Form to save a MySQL connection on the server. Returns true when a connection was saved.
Future<bool> showConnectionForm(BuildContext context) async {
  final name = TextEditingController(text: 'MySQL');
  final host = TextEditingController(text: 'localhost');
  final port = TextEditingController(text: '3306');
  final user = TextEditingController();
  final pass = TextEditingController();
  String status = '';
  bool ok = false;
  bool busy = false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        Map<String, String> fields() => {
              'name': name.text.trim(),
              'host': host.text.trim(),
              'port': port.text.trim(),
              'user': user.text.trim(),
              'pass': pass.text,
            };
        Future<void> test() async {
          setS(() {
            busy = true;
            status = 'Testing...';
            ok = false;
          });
          try {
            final v = await DbApi.connTest(fields());
            setS(() {
              status = 'Connected. MySQL $v';
              ok = true;
            });
          } catch (e) {
            setS(() {
              status = '$e';
              ok = false;
            });
          } finally {
            setS(() => busy = false);
          }
        }

        Future<void> save() async {
          setS(() => busy = true);
          try {
            final id = await DbApi.connSave(fields());
            await DbApi.selectConn(id);
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            setS(() {
              status = '$e';
              ok = false;
              busy = false;
            });
          }
        }

        return AlertDialog(
          title: const Text('Add MySQL connection'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(flex: 3, child: TextField(controller: host, autocorrect: false, decoration: const InputDecoration(labelText: 'Host'))),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: TextField(controller: port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port'))),
                ]),
                const SizedBox(height: 10),
                TextField(controller: user, autocorrect: false, decoration: const InputDecoration(labelText: 'MySQL username', hintText: 'for example kainuwa_admin')),
                const SizedBox(height: 10),
                TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
                if (status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(status, style: TextStyle(color: ok ? const Color(0xFF2E7D32) : Colors.red.shade400, fontSize: 13)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: busy ? null : test, child: const Text('Test')),
            FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
          ],
        );
      },
    ),
  );
  return saved == true;
}

/// Lists saved connections: choose one, add another or delete one. Returns true when something changed.
Future<bool> showConnectionManager(BuildContext context) async {
  var changed = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('MySQL connections', style: TextStyle(fontWeight: FontWeight.w600))),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in DbApi.conns)
                      ListTile(
                        leading: Icon(DbApi.conn == '${c['id']}' ? Icons.radio_button_checked : Icons.radio_button_off, color: ctx.accent),
                        title: Text('${c['name']}'),
                        subtitle: Text('${c['user']}@${c['host']}:${c['port']}'),
                        trailing: c['fixed'] == true
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  final yes = await confirmDialog(ctx, 'Delete connection', 'The saved credentials for "${c['name']}" will be removed.', action: 'Delete', danger: true);
                                  if (!yes) return;
                                  try {
                                    await DbApi.connDelete('${c['id']}');
                                    await DbApi.ensureConnection(force: true);
                                    changed = true;
                                    setS(() {});
                                  } catch (e) {
                                    if (ctx.mounted) await showError(ctx, e);
                                  }
                                },
                              ),
                        onTap: () async {
                          await DbApi.selectConn('${c['id']}');
                          changed = true;
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    ListTile(
                      leading: Icon(Icons.add, color: ctx.accent),
                      title: const Text('Add connection'),
                      onTap: () async {
                        final added = await showConnectionForm(ctx);
                        if (added) {
                          await DbApi.ensureConnection(force: true);
                          changed = true;
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return changed;
}
