import 'package:flutter/material.dart';

import '../core/workspace.dart';
import 'cron/cron_screen.dart';
import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'db/database_manager_screen.dart';
import 'editor_screen.dart';
import '../ui/dialogs.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenFiles;
  const HomeScreen({super.key, required this.onOpenFiles});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic> _stats = ApiClient.I.lastStats;
  bool _online = ApiClient.I.lastStats.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  bool _noting = false;
  static const String _noteDir = 'custom txt';

  /// Makes an empty note in the "custom txt" folder at the root and opens it in the editor.
  Future<void> _quickNote() async {
    if (_noting) return;
    setState(() => _noting = true);
    try {
      try {
        await ApiClient.I.mkdir('.', _noteDir);
      } on ApiException catch (e) {
        if (e.auth) rethrow; // any other failure is most likely "already exists"; creating the file tells if not
      }
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final name = 'note_${n.year}-${two(n.month)}-${two(n.day)}_${two(n.hour)}-${two(n.minute)}-${two(n.second)}.txt';
      await ApiClient.I.mkfile(_noteDir, name);
      var entry = FileEntry(name: name, path: '$_noteDir/$name', ext: 'txt');
      try {
        final l = await ApiClient.I.list(_noteDir);
        for (final x in l.entries) {
          if (x.name == name) entry = x;
        }
      } catch (_) {}
      if (!mounted) return;
      final e = entry;
      Workspace.I
          .open<void>(context, key: 'edit:${e.path}', title: e.name, icon: Icons.edit_note_outlined, builder: (_) => EditorScreen(entry: e, partial: false))
          .then((_) => _dropIfEmpty(e));
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _noting = false);
    }
  }

  /// A note that was never written to is removed, so empty notes do not pile up.
  Future<void> _dropIfEmpty(FileEntry e) async {
    try {
      final l = await ApiClient.I.list(_noteDir);
      for (final x in l.entries) {
        if (x.name == e.name && x.size == 0) await ApiClient.I.deleteForever([x.path]);
      }
    } catch (_) {}
  }

  Future<void> _refresh() async {
    try {
      final s = await ApiClient.I.loadStats();
      if (mounted) {
        setState(() {
          _stats = s;
          _online = s.isNotEmpty;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _online = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final used = (_stats['used'] as num?)?.toDouble();
    final limit = (_stats['limit'] as num?)?.toDouble();
    final frac = (used != null && limit != null && limit > 0) ? (used / limit).clamp(0.0, 1.0).toDouble() : null;
    final host = Uri.tryParse(ApiClient.I.base)?.host ?? ApiClient.I.base;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _noting ? null : _quickNote,
        icon: _noting
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.note_add_outlined),
        label: const Text('Quick note'),
      ),
      body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 18, 20, 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [kPurple, kPurpleDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset('assets/icon/app_icon.png', width: 56, height: 56),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Welcome back', style: TextStyle(color: Colors.white70, fontSize: 14)),
                      Text(host, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Row(children: [
                        Icon(Icons.circle, size: 10, color: _online ? Colors.greenAccent : Colors.redAccent),
                        const SizedBox(width: 6),
                        Text(_online ? 'Server: Online' : 'Server: Not reachable', style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  elevation: 0,
                  color: context.cardBg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const Icon(Icons.storage, color: kPurple),
                          const SizedBox(width: 10),
                          const Text('Disk Usage', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                          const Spacer(),
                          if (frac != null) Text('${(frac * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ]),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(value: frac, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                        const SizedBox(height: 8),
                        Text(
                          used == null
                              ? 'Not available'
                              : (limit != null && limit > 0 ? '${fmtBytes(used)} of ${fmtBytes(limit)} used' : '${fmtBytes(used)} used'),
                          style: TextStyle(color: context.muted),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  color: kPurple,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    onTap: widget.onOpenFiles,
                    leading: const Icon(Icons.folder, color: kYellow, size: 34),
                    title: const Text('File Manager', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Browse, upload, download, zip and edit', style: TextStyle(color: Colors.white70)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  color: const Color(0xFF0F766E),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    onTap: () => Workspace.I.open<void>(context, key: 'tool:db', title: 'Database', icon: Icons.storage_outlined, builder: (_) => const DatabaseManagerScreen()),
                    leading: const Icon(Icons.storage, color: Color(0xFF5EEAD4), size: 34),
                    title: const Text('Database Manager', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Tables, SQL, import and export', style: TextStyle(color: Colors.white70)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  color: const Color(0xFFC2410C),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    onTap: () => Workspace.I.open<void>(context, key: 'tool:cron', title: 'Cron Jobs', icon: Icons.event_repeat_outlined, builder: (_) => const CronScreen()),
                    leading: const Icon(Icons.event_repeat, color: Color(0xFFFDBA74), size: 34),
                    title: const Text('Cron Jobs', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Schedule tasks and scripts to run automatically', style: TextStyle(color: Colors.white70)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Other tools', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 8),
                const ComingSoonCard(icon: Icons.language, title: 'Domains', subtitle: 'M-Domains'),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}
