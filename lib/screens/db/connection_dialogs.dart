import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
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
          title: const Row(children: [Icon(Icons.dns_outlined), SizedBox(width: 10), Expanded(child: Text('Add MySQL connection', style: TextStyle(fontWeight: FontWeight.w800)))]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', prefixIcon: Icon(Icons.label_outline))),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(flex: 3, child: TextField(controller: host, autocorrect: false, decoration: const InputDecoration(labelText: 'Host'))),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: TextField(controller: port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Port'))),
                ]),
                const SizedBox(height: 10),
                TextField(controller: user, autocorrect: false, decoration: const InputDecoration(labelText: 'MySQL username', hintText: 'for example kainuwa_admin', prefixIcon: Icon(Icons.person_outline))),
                const SizedBox(height: 10),
                TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline))),
                if (status.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: ok ? const Color(0x2616A34A) : const Color(0x26EF4444), borderRadius: BorderRadius.circular(12)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(ok ? Icons.check_circle : Icons.error_outline, size: 18, color: ok ? const Color(0xFF16A34A) : Colors.red.shade400),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status, style: TextStyle(color: ok ? const Color(0xFF15803D) : Colors.red.shade400, fontSize: 13))),
                    ]),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            OutlinedButton(onPressed: busy ? null : test, child: const Text('Test')),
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
    showDragHandle: true,
    backgroundColor: context.panel,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 10), child: Align(alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.dns_outlined), SizedBox(width: 10), Text('MySQL connections', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))]))),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in DbApi.conns)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        decoration: BoxDecoration(color: DbApi.conn == '${c['id']}' ? ctx.soft : ctx.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: DbApi.conn == '${c['id']}' ? ctx.accent : ctx.line)),
                        child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
                      )),
                    Container(
                      margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(18)),
                      child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      leading: const Icon(Icons.add, color: Colors.white),
                      title: const Text('Add connection', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      onTap: () async {
                        final added = await showConnectionForm(ctx);
                        if (added) {
                          await DbApi.ensureConnection(force: true);
                          changed = true;
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                    )),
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
