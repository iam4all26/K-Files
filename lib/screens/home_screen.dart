import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/home_api.dart';
import '../core/models.dart';
import '../core/storage.dart';
import '../core/workspace.dart';
import '../ui/dialogs.dart';
import '../ui/kit.dart';
import '../ui/theme.dart';
import 'cron/cron_screen.dart';
import 'db/database_manager_screen.dart';
import 'db/tables_screen.dart';
import 'domains/domains_screen.dart';
import 'editor_screen.dart';

/// The dashboard. Same sections, colours and order as the website homepage.
class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenFiles;
  final ValueChanged<int> onOpenTab; // bottom navigation tab
  final ValueChanged<String> onOpenFolder;
  final ValueChanged<FileEntry> onOpenFile;
  final ValueChanged<FileEntry> onDownloadFile;
  const HomeScreen({
    super.key,
    required this.onOpenFiles,
    required this.onOpenTab,
    required this.onOpenFolder,
    required this.onOpenFile,
    required this.onDownloadFile,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// colours from the website's home.css
const Color _cBlue = Color(0xFF2F6BFF);
const Color _cAmber = Color(0xFFF59E0B);
const Color _cViolet = Color(0xFF7351FF);
const Color _cPink = Color(0xFFEC4899);
const Color _cGreen = Color(0xFF12B886);
const Color _cGrey = Color(0xFF9AA0B8);
const Color _cBrand = Color(0xFF5B3DE0);

String _num(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return n < 0 ? '-$b' : '$b';
}

String _sz(num b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = b.toDouble();
  while (v >= 1024 && i < 4) {
    v /= 1024;
    i++;
  }
  return '${i > 1 ? v.toStringAsFixed(1) : v.round()} ${u[i]}';
}

const List<String> _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const List<String> _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String _p2(int n) => n < 10 ? '0$n' : '$n';

class _HomeScreenState extends State<HomeScreen> {
  HomeData? _d;
  bool _failed = false;
  String _user = '';
  String _typeRange = 'd30';
  int _fetchedAt = 0;
  Timer? _timer;
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    Prefs.user.then((u) {
      if (mounted) setState(() => _user = u);
    });
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick.value++);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tick.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool fresh = false}) async {
    try {
      final d = await HomeData.fetch(fresh: fresh);
      if (mounted) {
        setState(() {
          _d = d;
          _failed = false;
          _fetchedAt = DateTime.now().millisecondsSinceEpoch;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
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


  // ---------- server clock ----------
  int get _elapsedMs => DateTime.now().millisecondsSinceEpoch - _fetchedAt;

  DateTime _wall(int unixSeconds) {
    final off = _d?.offset;
    if (off == null) return DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
    return DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000, isUtc: true).add(Duration(seconds: off));
  }

  DateTime _serverNow() {
    final d = _d;
    if (d == null) return DateTime.now();
    return _wall(d.now + _elapsedMs ~/ 1000);
  }

  String _when(int ts) {
    if (ts <= 0) return '-';
    final w = _wall(ts);
    return '${_p2(w.day)} ${_mon[w.month - 1]} ${w.year}, ${_p2(w.hour)}:${_p2(w.minute)}';
  }

  String _whenDb(String m) {
    if (m.isEmpty) return '-';
    final t = DateTime.tryParse('${m.replaceFirst(' ', 'T')}Z');
    return t == null ? '-' : _when(t.millisecondsSinceEpoch ~/ 1000);
  }

  // ---------- actions ----------
  void _soon(String what) => toast(context, '$what is coming soon.');

  void _openDb({bool create = false}) => Workspace.I.open<void>(context,
      key: 'tool:db', title: 'Database', icon: Icons.storage_outlined, builder: (_) => DatabaseManagerScreen(createOnOpen: create));

  void _openCron({bool create = false}) => Workspace.I.open<void>(context,
      key: 'tool:cron', title: 'Cron Jobs', icon: Icons.event_repeat_outlined, builder: (_) => CronScreen(newJob: create));

  void _openDomains({bool add = false}) => Workspace.I.open<void>(context,
      key: 'tool:domains', title: 'Domains', icon: Icons.language, builder: (_) => DomainsScreen(addOnOpen: add));

  FileEntry _entry(HomeFile f) {
    final i = f.name.lastIndexOf('.');
    return FileEntry(name: f.name, path: f.path, ext: i > 0 ? f.name.substring(i + 1).toLowerCase() : '', size: f.size, mtime: f.mtime);
  }

  void _fileAction(HomeFile f, String v) {
    final e = _entry(f);
    if (v == 'open') widget.onOpenFile(e);
    if (v == 'edit') {
      Workspace.I.open<void>(context, key: 'edit:${e.path}', title: e.name, icon: Icons.edit_note_outlined, builder: (_) => EditorScreen(entry: e, partial: e.size > 5242880));
    }
    if (v == 'download') widget.onDownloadFile(e);
    if (v == 'folder') widget.onOpenFolder(f.path.contains('/') ? f.path.substring(0, f.path.lastIndexOf('/')) : '.');
  }

  // ---------- building blocks ----------
  Color get _line => Theme.of(context).dividerColor;

  Widget _card({required IconData icon, required String title, Widget? trailing, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(color: context.cardBg, border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, color: context.accent, size: 19),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            if (trailing != null) trailing,
          ]),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _viewAll(VoidCallback onTap) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 12), visualDensity: VisualDensity.compact),
        child: const Text('View All', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      );

  Widget _meter(double pct) {
    final p = pct.clamp(0, 100).toDouble();
    final color = p > 90 ? const Color(0xFFEF4444) : (p > 75 ? _cAmber : const Color(0xFF22C55E));
    return Container(
      width: 70,
      height: 7,
      decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(9)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: p / 100, child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)))),
    );
  }

  Widget _pill(String text, bool ok) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
        decoration: BoxDecoration(color: ok ? const Color(0x2917B583) : const Color(0x26E5484D), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ok ? const Color(0xFF0E8A63) : const Color(0xFFC0262B))),
      );

  // ---------- hero ----------
  Widget _hero() {
    final d = _d;
    return Container(
      padding: EdgeInsets.fromLTRB(18, MediaQuery.of(context).padding.top + 16, 18, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF120F3D), Color(0xFF1B1560), Color(0xFF241A7A)], stops: [0, 0.6, 1], begin: Alignment.centerLeft, end: Alignment.centerRight),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF8D5CFF), Color(0xFF5B3DE0)], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(16)),
              child: const Icon(Icons.layers, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_user.isEmpty ? 'Welcome back' : 'Welcome back, $_user', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('Manage your files, databases, domains and server from one place.', style: TextStyle(color: Color(0xFFC3C8F0), fontSize: 13)),
              ]),
            ),
            const ThemeToggleButton(color: Colors.white),
          ]),
          const SizedBox(height: 16),
          ValueListenableBuilder<int>(
            valueListenable: _tick,
            builder: (_, __, ___) {
              final w = _serverNow();
              final h12 = w.hour % 12 == 0 ? 12 : w.hour % 12;
              final up = d?.uptime == null ? null : d!.uptime! + _elapsedMs ~/ 1000;
              final off = _failed && d == null;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_wd[w.weekday - 1]}, ${_p2(w.day)} ${_mon[w.month - 1]} ${w.year}', style: const TextStyle(color: Color(0xFFC3C8F0), fontSize: 13)),
                Text('${_p2(h12)}:${_p2(w.minute)} ${w.hour < 12 ? 'AM' : 'PM'}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: 2),
                Row(children: [
                  Icon(Icons.circle, size: 9, color: off ? const Color(0xFFFF8A8F) : const Color(0xFF38E1A0)),
                  const SizedBox(width: 6),
                  Text(off ? 'Could not load data' : 'Server Online', style: TextStyle(color: off ? const Color(0xFFFF8A8F) : const Color(0xFF38E1A0), fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
                const SizedBox(height: 2),
                Text(up == null ? 'Uptime: -' : 'Uptime: ${up ~/ 86400} days, ${up % 86400 ~/ 3600} hours, ${up % 3600 ~/ 60} minutes', style: const TextStyle(color: Color(0xFFC3C8F0), fontSize: 12)),
              ]);
            },
          ),
        ],
      ),
    );
  }

  // ---------- stats ----------
  Widget _stat(double w, IconData icon, Color color, String label, String value, String sub, VoidCallback onTap) {
    return SizedBox(
      width: w,
      child: Material(
        color: context.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(width: 46, height: 46, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: Colors.white, size: 21)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontWeight: FontWeight.w600, fontSize: 12.5)),
                  Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.2)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 11)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _statsGrid() {
    final d = _d;
    const dots = '...';
    final err = d != null && d.dbError.isNotEmpty ? (d.dbError.length > 60 ? d.dbError.substring(0, 60) : d.dbError) : 'Not connected';
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 12) / 2;
      return Wrap(spacing: 12, runSpacing: 12, children: [
        _stat(w, Icons.folder_outlined, _cBrand, 'Total Files', d == null ? dots : (d.hasFiles ? _num(d.filesTotal) : '-'),
            d != null && d.hasFiles ? '+${_num(d.filesNew30)} changed this month${d.filesPartial ? ' (partial scan)' : ''}' : '', widget.onOpenFiles),
        _stat(w, Icons.storage, _cBlue, 'Databases', d == null ? dots : (d.dbOk ? _num(d.dbCount) : '-'), d == null ? '' : (d.dbOk ? '${_sz(d.dbBytes)} total' : err), _openDb),
        _stat(w, Icons.language, const Color(0xFF6C4CF0), 'Domains', d == null ? dots : (d.domains != null ? _num(d.domains!) : '-'), d == null ? '' : (d.domains != null ? d.domainsMain : 'cPanel not linked'), _openDomains),
        _stat(w, Icons.schedule, _cGreen, 'Cron Jobs', d == null ? dots : (d.cron != null ? _num(d.cron!) : '-'), d == null ? '' : (d.cron != null ? 'scheduled tasks' : 'cPanel not linked'), _openCron),
        _stat(w, Icons.cloud_upload, const Color(0xFFF5A300), 'Backups', d == null ? dots : (d.backups != null ? _num(d.backups!) : '-'),
            d == null || d.backups == null ? '' : (d.backupsLast > 0 ? 'Last: ${_when(d.backupsLast)}' : 'No backup yet'), () => widget.onOpenTab(3)),
      ]);
    });
  }

  // ---------- disk usage ----------
  Widget _diskCard() {
    final d = _d;
    Widget body;
    String? total;
    if (d == null) {
      body = Text('Loading...', style: TextStyle(color: context.muted));
    } else if (d.diskLimit <= 0) {
      body = Text('Disk information is not available.', style: TextStyle(color: context.muted));
    } else {
      final used = d.diskUsed;
      final f = d.filesBytes;
      final db = d.dbOk ? d.dbBytes : 0;
      final oth = math.max(0, used - f - db);
      final sum = f + db + oth;
      final free = math.max(0, d.diskLimit - sum);
      final tot = (sum + free) == 0 ? 1 : (sum + free);
      final segs = <(String, int, Color)>[('Files', f, _cBlue), ('Databases', db, _cAmber), ('Others', oth, _cViolet), ('Free Space', free, const Color(0xFFE3E6F2))];
      total = '${_sz(d.diskLimit)} Total';
      body = Column(children: [
        Row(children: [
          SizedBox(
            width: 128,
            height: 128,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(size: const Size(128, 128), painter: _DonutPainter([for (final s in segs) (s.$2 / tot, s.$3)], context.soft)),
              Text('${(used / d.diskLimit * 100).round()}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(children: [
              for (final s in segs)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Container(width: 11, height: 11, decoration: BoxDecoration(color: s.$3, shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(s.$1, style: TextStyle(color: context.muted, fontSize: 13))),
                    Text(_sz(s.$2), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ]),
                ),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        Text('${_sz(used)} / ${_sz(d.diskLimit)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        Text('Used', style: TextStyle(color: context.muted, fontSize: 13)),
      ]);
    }
    return _card(icon: Icons.description_outlined, title: 'Disk Usage', trailing: total == null ? null : Text(total, style: TextStyle(color: context.muted, fontSize: 13)), child: body);
  }

  // ---------- file types ----------
  static const List<(String, String, Color)> _types = [
    ('images', 'Images', _cBlue),
    ('docs', 'Documents', _cAmber),
    ('code', 'Code', _cViolet),
    ('media', 'Media', _cPink),
    ('archives', 'Archives', _cGreen),
    ('other', 'Others', _cGrey),
  ];

  Widget _typesCard() {
    final d = _d;
    Widget body;
    if (d == null || !d.hasFiles) {
      body = Text(d == null ? 'Loading...' : 'No data', style: TextStyle(color: context.muted));
    } else {
      final t = _typeRange == 'all' ? d.typesAll : d.typesD30;
      final mx = _types.map((y) => t[y.$1] ?? 0).fold<int>(0, math.max);
      var top = math.max(4, (mx / 4).ceil()).toDouble();
      final p = math.pow(10, (math.log(top) / math.ln10).floor()).toDouble();
      final m = top / p;
      top = (m <= 1 ? 1 : (m <= 2 ? 2 : (m <= 5 ? 5 : 10))) * p;
      final maxV = top * 4;
      body = Column(children: [
        SizedBox(
          height: 170,
          child: CustomPaint(
            painter: _GridPainter(top, context.muted, _line),
            child: Padding(
              padding: const EdgeInsets.only(left: 38),
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final y in _types)
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        widthFactor: 0.62,
                        heightFactor: (((t[y.$1] ?? 0) / maxV)).clamp(0.012, 1.0).toDouble(),
                        child: Container(decoration: BoxDecoration(color: y.$3, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 38),
          child: Row(children: [
            for (final y in _types)
              Expanded(
                child: Column(children: [
                  Text(y.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 10.5)),
                  Text(_num(t[y.$1] ?? 0), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                ]),
              ),
          ]),
        ),
      ]);
    }
    return _card(
      icon: Icons.description_outlined,
      title: 'File Types',
      trailing: PopupMenuButton<String>(
        initialValue: _typeRange,
        onSelected: (v) => setState(() => _typeRange = v),
        itemBuilder: (_) => const [PopupMenuItem(value: 'd30', child: Text('Last 30 Days')), PopupMenuItem(value: 'all', child: Text('All time'))],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_typeRange == 'all' ? 'All time' : 'Last 30 Days', style: TextStyle(color: context.muted, fontSize: 12.5)),
            Icon(Icons.arrow_drop_down, size: 18, color: context.muted),
          ]),
        ),
      ),
      child: body,
    );
  }

  // ---------- server status ----------
  Widget _ssRow(IconData icon, String label, {Widget? meter, String? value, Widget? pill, bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: _line))),
      child: Row(children: [
        Icon(icon, size: 18, color: context.muted),
        const SizedBox(width: 10),
        meter != null || value == null || value.length < 18 ? Expanded(child: Text(label, style: const TextStyle(fontSize: 13.5))) : Text(label, style: const TextStyle(fontSize: 13.5)),
        if (meter != null) ...[meter, const SizedBox(width: 8)],
        if (value != null)
          meter != null || value.length < 18
              ? Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))
              : Expanded(child: Text(value, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
        if (pill != null) ...[const SizedBox(width: 8), pill],
      ]),
    );
  }

  Widget _serverCard() {
    final d = _d;
    if (d == null) return _card(icon: Icons.monitor_heart_outlined, title: 'Server Status', child: Text('Loading...', style: TextStyle(color: context.muted)));
    final up = d.uptime;
    return _card(
      icon: Icons.monitor_heart_outlined,
      title: 'Server Status',
      trailing: _pill('Online', true),
      child: Column(children: [
        _ssRow(Icons.graphic_eq, 'Server Load', meter: d.load == null ? null : _meter(d.load!.toDouble()), value: d.load == null ? '-' : '${d.load}%'),
        _ssRow(Icons.memory, 'RAM Usage',
            meter: d.ramTotal == null || d.ramTotal == 0 ? null : _meter(d.ramUsed! / d.ramTotal! * 100),
            value: d.ramTotal == null ? '-' : '${_sz(d.ramUsed ?? 0)} / ${_sz(d.ramTotal!)}'),
        _ssRow(Icons.dns_outlined, 'Disk Usage',
            meter: d.diskLimit > 0 ? _meter(d.diskUsed / d.diskLimit * 100) : null, value: d.diskLimit > 0 ? '${_sz(d.diskUsed)} / ${_sz(d.diskLimit)}' : '-'),
        _ssRow(Icons.storage, 'MySQL', pill: _pill(d.dbOk ? 'Connected' : 'Not connected', d.dbOk)),
        _ssRow(Icons.code, 'PHP Version', value: d.php, pill: _pill(d.phpOk ? 'Supported' : 'Outdated', d.phpOk)),
        _ssRow(Icons.computer, 'System', value: d.os),
        _ssRow(Icons.schedule, 'Uptime', value: up == null ? '-' : '${up ~/ 86400} days, ${up % 86400 ~/ 3600} hours', last: true),
      ]),
    );
  }

  // ---------- recent lists ----------
  Widget _recentFilesCard() {
    final d = _d;
    Widget body;
    if (d == null) {
      body = Text('Loading...', style: TextStyle(color: context.muted));
    } else if (d.recent.isEmpty) {
      body = Center(child: Text('No files found.', style: TextStyle(color: context.muted)));
    } else {
      body = Column(children: [
        for (var i = 0; i < d.recent.length; i++)
          InkWell(
            onTap: () => _fileAction(d.recent[i], 'open'),
            child: Container(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
              decoration: BoxDecoration(border: i == d.recent.length - 1 ? null : Border(bottom: BorderSide(color: _line))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.recent[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                    Text('${_sz(d.recent[i].size)}  -  ${_when(d.recent[i].mtime)}', style: TextStyle(color: context.muted, fontSize: 12)),
                  ]),
                ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, size: 20, color: context.muted),
                  onSelected: (v) => _fileAction(d.recent[i], v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'open', child: Text('Open')),
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'download', child: Text('Download')),
                    PopupMenuItem(value: 'folder', child: Text('Open folder')),
                  ],
                ),
              ]),
            ),
          ),
      ]);
    }
    return _card(icon: Icons.description_outlined, title: 'Recent Files', trailing: _viewAll(widget.onOpenFiles), child: body);
  }

  Widget _recentDbCard() {
    final d = _d;
    Widget body;
    if (d == null) {
      body = Text('Loading...', style: TextStyle(color: context.muted));
    } else if (!d.dbOk) {
      body = Center(child: Text('Database not connected. Open Database Manager to check the connection.', textAlign: TextAlign.center, style: TextStyle(color: context.muted)));
    } else if (d.recentDbs.isEmpty) {
      body = Center(child: Text('No databases yet.', style: TextStyle(color: context.muted)));
    } else {
      body = Column(children: [
        for (var i = 0; i < d.recentDbs.length; i++)
          InkWell(
            onTap: () {
              final name = d.recentDbs[i].name;
              Workspace.I.open<void>(context, key: 'db:$name', title: name, icon: Icons.storage_outlined, builder: (_) => TablesScreen(db: name));
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(border: i == d.recentDbs.length - 1 ? null : Border(bottom: BorderSide(color: _line))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.recentDbs[i].name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text('${_num(d.recentDbs[i].tables)} tables  -  ${_sz(d.recentDbs[i].size)}  -  ${_whenDb(d.recentDbs[i].modified)}', style: TextStyle(color: context.muted, fontSize: 12)),
              ]),
            ),
          ),
      ]);
    }
    return _card(icon: Icons.storage, title: 'Recent Databases', trailing: _viewAll(_openDb), child: body);
  }

  // ---------- quick actions ----------
  Widget _quickCard() {
    Widget tile(double w, IconData icon, String label, Color bg, Color fg, VoidCallback onTap) {
      return SizedBox(
        width: w,
        height: 92,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: fg, size: 24),
              const SizedBox(height: 9),
              Text(label, textAlign: TextAlign.center, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
      );
    }

    return _card(
      icon: Icons.bolt,
      title: 'Quick Actions',
      child: LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          tile(w, Icons.folder_outlined, 'File Manager', _cBrand, Colors.white, widget.onOpenFiles),
          tile(w, Icons.storage, 'Create Database', _cBlue, Colors.white, () => _openDb(create: true)),
          tile(w, Icons.language, 'Add Domain', const Color(0xFF16B36E), Colors.white, () => _openDomains(add: true)),
          tile(w, Icons.schedule, 'New Cron Job', const Color(0xFFFBC400), const Color(0xFF1C1C28), () => _openCron(create: true)),
          tile(w, Icons.cloud_upload, 'Backup Now', const Color(0xFFFFD6DC), const Color(0xFFD6263F), () => widget.onOpenTab(3)),
          tile(w, Icons.settings, 'System Check', const Color(0xFFE3DCFF), _cBrand, () => _soon('System Check')),
        ]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _noting ? null : _quickNote,
        icon: _noting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.note_add_outlined),
        label: const Text('Quick note'),
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(fresh: true),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _hero(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 96),
              child: Column(children: [
                _statsGrid(),
                gap,
                _diskCard(),
                gap,
                _typesCard(),
                gap,
                _serverCard(),
                gap,
                _recentFilesCard(),
                gap,
                _recentDbCard(),
                gap,
                _quickCard(),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> segs;
  final Color track;
  _DonutPainter(this.segs, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 5 / 42;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    var acc = -math.pi / 2;
    for (final s in segs) {
      if (s.$1 <= 0) continue;
      final sweep = s.$1 * math.pi * 2;
      canvas.drawArc(
        rect,
        acc,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = s.$2,
      );
      acc += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.segs != segs || old.track != track;
}

class _GridPainter extends CustomPainter {
  final double top;
  final Color text;
  final Color line;
  _GridPainter(this.top, this.text, this.line);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height - i / 4 * size.height;
      final yy = i == 0 ? size.height - 0.5 : (i == 4 ? 0.5 : y);
      canvas.drawLine(Offset(34, yy), Offset(size.width, yy), paint);
      final tp = TextPainter(
        text: TextSpan(text: _num((top * i).round()), style: TextStyle(color: text, fontSize: 10.5)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(30 - tp.width, math.max(0, math.min(size.height - tp.height, yy - tp.height / 2))));
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) => old.top != top || old.text != text || old.line != line;
}
