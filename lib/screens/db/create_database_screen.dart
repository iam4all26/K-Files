import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import 'structure_editor.dart' show PickField, pickOne;

/// Name and collation for a new database. Pops {name, coll}; the manager does the creating.
class CreateDatabaseScreen extends StatefulWidget {
  const CreateDatabaseScreen({super.key});

  @override
  State<CreateDatabaseScreen> createState() => _CreateDatabaseScreenState();
}

class _CreateDatabaseScreenState extends State<CreateDatabaseScreen> {
  final TextEditingController _name = TextEditingController();
  List<String> _colls = [];
  String _coll = '';

  @override
  void initState() {
    super.initState();
    _loadColls();
  }

  Future<void> _loadColls() async {
    try {
      final ch = await DbApi.charsets();
      if (mounted) setState(() => _colls = [for (final x in (ch['collations'] as List? ?? const [])) '${(x as Map)['n']}']);
    } catch (_) {}
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final n = _name.text.trim();
    if (n.isEmpty) {
      toast(context, 'Enter a database name.');
      return;
    }
    Navigator.pop(context, <String, String>{'name': n, 'coll': _coll});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('Create Database')),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [context.soft, context.bg], begin: Alignment.topCenter, end: Alignment.bottomCenter)),
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                Icon(Icons.storage_rounded, size: 108, color: context.accent),
                Positioned(
                  right: -8,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle),
                    child: const Icon(Icons.add, color: Colors.white, size: 28),
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              const Text('Create a new database', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Add a new MySQL database to your server.', textAlign: TextAlign.center, style: TextStyle(color: context.muted)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(children: [
              TextField(
                controller: _name,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Database name', hintText: 'e.g. kainuwa_app', prefixIcon: Icon(Icons.storage_outlined)),
              ),
              const SizedBox(height: 16),
              PickField(
                label: 'Collation',
                value: _coll.isEmpty ? 'Server default' : _coll,
                onTap: () async {
                  final r = await pickOne(context, 'Collation', [const MapEntry('', 'Server default'), for (final c in _colls) MapEntry(c, c)], _coll);
                  if (r != null) setState(() => _coll = r);
                },
              ),
              const SizedBox(height: 28),
              Row(children: [
                Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: const StadiumBorder()), onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: GradientButton(label: 'Create Database', icon: Icons.check, onPressed: _create)),
              ]),
            ]),
          ),
        ],
      ),
    );
  }
}
