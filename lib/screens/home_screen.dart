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
import 'settings_screen.dart';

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
  int _fetchedAt = 0;
  String _typeRange = 'd30';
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


  // ---------- time: always the phone's own clock, so it matches your watch ----------
  String _when(int ts) {
    if (ts <= 0) return '-';
    final w = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return '${_p2(w.day)} ${_mon[w.month - 1]}, ${_p2(w.hour)}:${_p2(w.minute)}';
  }

  String _day(int ts) {
    final w = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return '${_p2(w.day)} ${_mon[w.month - 1]}';
  }

  String _whenDb(String m) {
    if (m.isEmpty) return '-';
    final t = DateTime.tryParse('${m.replaceFirst(' ', 'T')}Z');
    return t == null ? '-' : _when(t.millisecondsSinceEpoch ~/ 1000);
  }

  int get _elapsedMs => DateTime.now().millisecondsSinceEpoch - _fetchedAt;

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

  List<String> _alerts() {
    final d = _d;
    if (d == null) return const [];
    final a = <String>[];
    if (d.diskLimit > 0 && d.diskUsed / d.diskLimit > 0.9) a.add('Disk is ${(d.diskUsed / d.diskLimit * 100).round()}% full');
    if (!d.dbOk) a.add('MySQL is not connected');
    if (d.php.isNotEmpty && !d.phpOk) a.add('PHP ${d.php} is outdated');
    if ((d.load ?? 0) > 85) a.add('Server load is high (${d.load}%)');
    if (d.ramTotal != null && d.ramTotal! > 0 && (d.ramUsed ?? 0) / d.ramTotal! > 0.9) a.add('RAM is almost full');
    return a;
  }

  void _bell() {
    final a = _alerts();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Notifications', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (a.isEmpty)
              const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.check_circle, color: Color(0xFF22C55E)), title: Text('All good'), subtitle: Text('No warnings from your server.'))
            else
              for (final t in a) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B)), title: Text(t)),
          ]),
        ),
      ),
    );
  }

  // ---------- small building blocks ----------
  Color get _line => context.line;

  Widget _panel({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(14), VoidCallback? onTap}) => Container(
        decoration: BoxDecoration(
          color: context.panel,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _line),
          boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(context.isDark ? 0 : 18), blurRadius: 14, offset: const Offset(0, 5))],
        ),
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(22), onTap: onTap, child: Padding(padding: padding, child: child))),
      );

  Widget _title(IconData icon, String text, {Widget? trailing}) => Row(children: [
        Icon(icon, color: context.accent, size: 22),
        const SizedBox(width: 9),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        if (trailing != null) trailing,
      ]);

  Widget _pill(String text, bool ok) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: ok ? const Color(0xFF16A34A) : const Color(0xFFDC2626), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
      );

  // ---------- header + welcome card ----------
  Widget _welcome() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Colors.white.withAlpha(34), Colors.white.withAlpha(12)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withAlpha(60)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_user.isEmpty ? 'Welcome back' : 'Welcome back, $_user', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, height: 1.15)),
              const SizedBox(height: 6),
              const Text('Manage your files, databases, domains and server from one place.', style: TextStyle(color: Color(0xFFE4DAFF), fontSize: 12.5, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 66,
            height: 62,
            child: Stack(clipBehavior: Clip.none, children: [
              const Positioned(left: 0, top: 0, child: Icon(Icons.dns_rounded, size: 56, color: Color(0xFFD8CCFF))),
              Positioned(
                right: -2,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle),
                  child: const Icon(Icons.cloud, color: Colors.white, size: 18),
                ),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        ValueListenableBuilder<int>(
          valueListenable: _tick,
          builder: (_, __, ___) {
            final w = DateTime.now();
            final h12 = w.hour % 12 == 0 ? 12 : w.hour % 12;
            final d = _d;
            final up = d?.uptime == null ? null : d!.uptime! + _elapsedMs ~/ 1000;
            final off = _failed && d == null;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.calendar_today_outlined, color: Color(0xFFE4DAFF), size: 18),
                const SizedBox(width: 7),
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${_wd[w.weekday - 1]}, ${_p2(w.day)} ${_mon[w.month - 1]} ${w.year}', style: const TextStyle(color: Colors.white, fontSize: 14)))),
                Container(width: 1, height: 24, color: Colors.white24),
                const SizedBox(width: 9),
                const Icon(Icons.access_time, color: Color(0xFFE4DAFF), size: 20),
                const SizedBox(width: 5),
                Text('${_p2(h12)}:${_p2(w.minute)} ${w.hour < 12 ? 'AM' : 'PM'}', style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: off ? const Color(0x44DC2626) : const Color(0x4422C55E), borderRadius: BorderRadius.circular(99)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle, size: 11, color: off ? const Color(0xFFFF8A8F) : const Color(0xFF4ADE80)),
                    const SizedBox(width: 7),
                    Text(off ? 'Could not load' : 'Server Online', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(up == null ? 'Uptime: -' : 'Uptime: ${up ~/ 86400} days, ${up % 86400 ~/ 3600} hours, ${up % 3600 ~/ 60} minutes', maxLines: 2, style: const TextStyle(color: Color(0xFFE4DAFF), fontSize: 12.5))),
              ]),
            ]);
          },
        ),
      ]),
    );
  }

  Widget _top() {
    final alerts = _alerts();
    return Container(
      padding: EdgeInsets.fromLTRB(10, MediaQuery.of(context).padding.top + 8, 10, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: context.isDark ? const [Color(0xFF2A1670), Color(0xFF0D0A1F)] : const [Color(0xFF7A2BF0), Color(0xFF5B21D6)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: Column(children: [
        Row(children: [
          Builder(builder: (ctx) => IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.menu, color: Colors.white, size: 27), onPressed: () => Scaffold.of(ctx).openDrawer())),
          const BrandIcon(Icons.dns_rounded, size: 40),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Kainuwa Panel', maxLines: 1, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Hosting Control Panel', maxLines: 1, style: TextStyle(color: Color(0xFFE4DAFF), fontSize: 12.5))),
            ]),
          ),
          const ThemeToggleButton(color: Colors.white),
          Stack(children: [
            IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.notifications_none, color: Colors.white, size: 27), onPressed: _bell),
            if (alerts.isNotEmpty) Positioned(right: 8, top: 8, child: Container(width: 11, height: 11, decoration: BoxDecoration(color: const Color(0xFFFF4D6D), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)))),
          ]),
        ]),
        const SizedBox(height: 10),
        _welcome(),
      ]),
    );
  }

  Widget _drawer() {
    Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
          leading: Icon(icon, color: context.accent),
          title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );
    return Drawer(
      backgroundColor: context.panel,
      child: ListView(padding: EdgeInsets.zero, children: [
        Container(
          padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 20, 20, 20),
          decoration: BoxDecoration(gradient: LinearGradient(colors: context.heroColors, begin: Alignment.topLeft, end: Alignment.bottomRight)),
          child: Row(children: [
            const BrandIcon(Icons.dns_rounded, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Kainuwa Panel', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                Text(_user.isEmpty ? 'Hosting Control Panel' : _user, style: const TextStyle(color: Color(0xFFE4DAFF), fontSize: 13)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        item(Icons.folder_outlined, 'Files', widget.onOpenFiles),
        item(Icons.storage, 'Databases', _openDb),
        item(Icons.language, 'Domains', _openDomains),
        item(Icons.schedule, 'Cron Jobs', _openCron),
        item(Icons.cloud_upload_outlined, 'Backups', () => widget.onOpenTab(3)),
        const Divider(),
        item(Icons.settings_outlined, 'Settings', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen()))),
        ListTile(leading: const ThemeToggleButton(), title: const Text('Theme (System / Light / Dark)', style: TextStyle(fontWeight: FontWeight.w600))),
      ]),
    );
  }

  // ---------- stat tiles: five cards, all exactly the same size ----------
  Widget _tile(double w, IconData icon, List<Color> grad, String value, String label, String sub, VoidCallback onTap, {bool subGreen = false}) {
    return SizedBox(
      width: w,
      height: 136,
      child: _panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(gradient: LinearGradient(colors: grad, begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: Colors.white, size: 21),
            ),
            const Spacer(),
            Icon(Icons.chevron_right, size: 20, color: context.muted),
          ]),
          const Spacer(),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.1))),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12, fontWeight: FontWeight.w600)),
          SizedBox(
            height: 30,
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: subGreen ? const Color(0xFF16A34A) : context.muted, fontSize: 10, height: 1.25, fontWeight: subGreen ? FontWeight.w700 : FontWeight.w500)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _statsGrid() {
    final d = _d;
    const dots = '...';
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 16) / 3;
      return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
        _tile(w, Icons.folder_outlined, const [Color(0xFF8B5CF6), Color(0xFF6D28D9)], d == null ? dots : (d.hasFiles ? _num(d.filesTotal) : '-'), 'Files',
            d != null && d.hasFiles ? '+${_num(d.filesNew30)} this month${d.filesPartial ? ' (partial)' : ''}' : '', widget.onOpenFiles, subGreen: true),
        _tile(w, Icons.storage, const [Color(0xFF3B82F6), Color(0xFF1D4ED8)], d == null ? dots : (d.dbOk ? _num(d.dbCount) : '-'), 'Databases', d == null ? '' : (d.dbOk ? '${_sz(d.dbBytes)} total' : 'Not connected'), _openDb),
        _tile(w, Icons.language, const [Color(0xFF8B5CF6), Color(0xFF7C3AED)], d == null ? dots : (d.domains != null ? _num(d.domains!) : '-'), 'Domains', d == null ? '' : (d.domains != null ? d.domainsMain : 'cPanel not linked'), _openDomains),
        _tile(w, Icons.schedule, const [Color(0xFF22C55E), Color(0xFF15803D)], d == null ? dots : (d.cron != null ? _num(d.cron!) : '-'), 'Cron Jobs', d == null ? '' : (d.cron != null ? 'scheduled tasks' : 'cPanel not linked'), _openCron),
        _tile(w, Icons.cloud_upload, const [Color(0xFFFBBF24), Color(0xFFF59E0B)], d == null ? dots : (d.backups != null ? _num(d.backups!) : '-'), 'Backups',
            d == null || d.backups == null ? '' : (d.backupsLast > 0 ? 'Last: ${_day(d.backupsLast)}' : 'No backup yet'), () => widget.onOpenTab(3)),
        _tile(w, Icons.pie_chart_rounded, const [Color(0xFFEC4899), Color(0xFFBE185D)], d == null ? dots : (d.diskLimit > 0 ? '${(d.diskUsed / d.diskLimit * 100).round()}%' : '-'), 'Disk Used',
            d == null || d.diskLimit <= 0 ? '' : '${_sz(d.diskUsed)} / ${_sz(d.diskLimit)}', widget.onOpenFiles),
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
      final segs = <(String, int, Color)>[('Files', f, _cBlue), ('Databases', db, _cAmber), ('Others', oth, _cViolet), ('Free Space', free, const Color(0xFFB8BCD0))];
      total = '${_sz(d.diskLimit)} Total';
      body = Column(children: [
        Row(children: [
          SizedBox(
            width: 124,
            height: 124,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(size: const Size(124, 124), painter: _DonutPainter([for (final s in segs) (s.$2 / tot, s.$3)], context.soft)),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${(used / d.diskLimit * 100).round()}%', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.1)),
                Text('Used', style: TextStyle(color: context.muted, fontSize: 13)),
              ]),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(children: [
              for (var i = 0; i < segs.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(border: i == segs.length - 1 ? null : Border(bottom: BorderSide(color: _line))),
                  child: Row(children: [
                    Container(width: 13, height: 13, decoration: BoxDecoration(color: segs[i].$3, shape: BoxShape.circle)),
                    const SizedBox(width: 9),
                    Expanded(child: Text(segs[i].$1, style: TextStyle(color: context.muted, fontSize: 13.5))),
                    Text(_sz(segs[i].$2), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  ]),
                ),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Icon(Icons.storage_rounded, color: context.accent, size: 22),
            const SizedBox(width: 10),
            Text('${_sz(used)} / ${_sz(d.diskLimit)} Used', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ]),
        ),
      ]);
    }
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(Icons.album_outlined, 'Disk Usage', trailing: total == null ? null : Text(total, style: TextStyle(color: context.muted, fontSize: 13.5))),
        const SizedBox(height: 14),
        body,
      ]),
    );
  }

  // ---------- file types (back on the page, in the new style) ----------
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
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(
          Icons.bar_chart_rounded,
          'File Types',
          trailing: PopupMenuButton<String>(
            initialValue: _typeRange,
            onSelected: (v) => setState(() => _typeRange = v),
            itemBuilder: (_) => const [PopupMenuItem(value: 'd30', child: Text('Last 30 Days')), PopupMenuItem(value: 'all', child: Text('All time'))],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_typeRange == 'all' ? 'All time' : 'Last 30 Days', style: TextStyle(color: context.muted, fontSize: 12.5)),
                Icon(Icons.arrow_drop_down, size: 18, color: context.muted),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 14),
        body,
      ]),
    );
  }

  // ---------- server status ----------
  Widget _gauge(IconData icon, String label, String value, double pct, Color color, {String sub = ''}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 26, color: context.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: context.muted, fontSize: 12.5)),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.1))),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          Container(
            height: 8,
            decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(9)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: (pct / 100).clamp(0.0, 1.0).toDouble(), child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)))),
          ),
          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 10.5))),
        ]),
      ),
    );
  }

  Widget _serverCard() {
    final d = _d;
    if (d == null) {
      return _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_title(Icons.monitor_heart_outlined, 'Server Status'), const SizedBox(height: 12), Text('Loading...', style: TextStyle(color: context.muted))]));
    }
    final ramPct = d.ramTotal != null && d.ramTotal! > 0 ? (d.ramUsed ?? 0) / d.ramTotal! * 100 : 0.0;
    final diskPct = d.diskLimit > 0 ? d.diskUsed / d.diskLimit * 100 : 0.0;
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(Icons.monitor_heart_outlined, 'Server Status', trailing: _pill('Online', true)),
        const SizedBox(height: 14),
        IntrinsicHeight(
          child: Row(children: [
            _gauge(Icons.speed, 'Load', d.load == null ? '-' : '${d.load}%', (d.load ?? 0).toDouble(), const Color(0xFFF59E0B)),
            VerticalDivider(color: _line, width: 1),
            _gauge(Icons.memory, 'RAM', d.ramTotal == null ? '-' : '${ramPct.round()}%', ramPct, _cViolet, sub: d.ramTotal == null ? '' : '${_sz(d.ramUsed ?? 0)} / ${_sz(d.ramTotal!)}'),
            VerticalDivider(color: _line, width: 1),
            _gauge(Icons.storage_rounded, 'Disk', d.diskLimit > 0 ? '${diskPct.round()}%' : '-', diskPct, const Color(0xFF22C55E), sub: d.diskLimit > 0 ? '${_sz(d.diskUsed)} / ${_sz(d.diskLimit)}' : ''),
          ]),
        ),
        const SizedBox(height: 14),
        const SizedBox(height: 4),
        _detail(Icons.storage, 'MySQL', pill: _pill(d.dbOk ? 'Connected' : 'Not connected', d.dbOk)),
        _detail(Icons.code, 'PHP Version', value: d.php, pill: _pill(d.phpOk ? 'Supported' : 'Outdated', d.phpOk)),
        _detail(Icons.computer, 'System', value: d.os),
        _detail(Icons.schedule, 'Uptime', value: d.uptime == null ? '-' : '${d.uptime! ~/ 86400} days, ${d.uptime! % 86400 ~/ 3600} hours', last: true),
      ]),
    );
  }

  Widget _detail(IconData icon, String label, {String? value, Widget? pill, bool last = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: _line))),
      child: Row(children: [
        Icon(icon, size: 19, color: context.muted),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 13.5)),
        const SizedBox(width: 10),
        if (value != null) Expanded(child: Text(value, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))) else const Spacer(),
        if (pill != null) ...[const SizedBox(width: 8), pill],
      ]),
    );
  }

  // ---------- recent lists (side by side) ----------
  Widget _miniCard(IconData icon, String title, VoidCallback onAll, List<Widget> rows, String empty) {
    return Expanded(
      child: _panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: context.accent, size: 20),
            const SizedBox(width: 6),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(onTap: onAll, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('View All >', style: TextStyle(color: context.accent, fontSize: 12.5, fontWeight: FontWeight.w700)))),
          ),
          if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(empty, style: TextStyle(color: context.muted, fontSize: 12.5))) else ...rows,
        ]),
      ),
    );
  }

  Widget _miniRow(IconData icon, String name, String sub, {VoidCallback? onTap, PopupMenuButton<String>? menu}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Container(width: 30, height: 30, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(9)), child: Icon(icon, size: 17, color: context.accent)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 10.8)),
            ]),
          ),
          if (menu != null) menu else const SizedBox(width: 8),
        ]),
      ),
    );
  }

  Widget _recents() {
    final d = _d;
    final files = <Widget>[];
    final dbs = <Widget>[];
    if (d != null) {
      for (final f in d.recent) {
        files.add(_miniRow(
          Icons.description_outlined,
          f.name,
          '${_sz(f.size)} - ${_when(f.mtime)}',
          onTap: () => _fileAction(f, 'open'),
          menu: PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            iconSize: 18,
            icon: Icon(Icons.more_vert, size: 18, color: context.muted),
            onSelected: (v) => _fileAction(f, v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'open', child: Text('Open')),
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'download', child: Text('Download')),
              PopupMenuItem(value: 'folder', child: Text('Open folder')),
            ],
          ),
        ));
      }
      for (final b in d.recentDbs) {
        dbs.add(_miniRow(
          Icons.storage_outlined,
          b.name,
          '${_num(b.tables)} tables - ${_sz(b.size)} - ${_whenDb(b.modified)}',
          onTap: () => Workspace.I.open<void>(context, key: 'db:${b.name}', title: b.name, icon: Icons.storage_outlined, builder: (_) => TablesScreen(db: b.name)),
          menu: PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            iconSize: 18,
            icon: Icon(Icons.more_vert, size: 18, color: context.muted),
            onSelected: (_) => Workspace.I.open<void>(context, key: 'db:${b.name}', title: b.name, icon: Icons.storage_outlined, builder: (_) => TablesScreen(db: b.name)),
            itemBuilder: (_) => const [PopupMenuItem(value: 'open', child: Text('Open tables'))],
          ),
        ));
      }
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _miniCard(Icons.description_outlined, 'Recent Files', widget.onOpenFiles, files, d == null ? 'Loading...' : 'No files found.'),
      const SizedBox(width: 10),
      _miniCard(Icons.storage, 'Recent Databases', _openDb, dbs, d == null ? 'Loading...' : (d.dbOk ? 'No databases yet.' : 'Database not connected. Open Database Manager to check the connection.')),
    ]);
  }

  // ---------- quick actions ----------
  Widget _quick() {
    Widget tile(IconData icon, String label, List<Color> grad, VoidCallback onTap, {Color fg = Colors.white}) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 62,
              decoration: BoxDecoration(gradient: LinearGradient(colors: grad, begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: fg, size: 24),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 11)))),
              ]),
            ),
          ),
        ),
      );
    }

    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(Icons.bolt, 'Quick Actions'),
        const SizedBox(height: 12),
        Row(children: [
          tile(Icons.folder_outlined, 'Files', const [Color(0xFF8B5CF6), Color(0xFF5B21D6)], widget.onOpenFiles),
          tile(Icons.storage, 'Database', const [Color(0xFF3B82F6), Color(0xFF1D4ED8)], () => _openDb(create: true)),
          tile(Icons.language, 'Domain', const [Color(0xFF22C55E), Color(0xFF15803D)], () => _openDomains(add: true)),
          tile(Icons.schedule, 'Cron Job', const [Color(0xFFFBBF24), Color(0xFFF59E0B)], () => _openCron(create: true)),
          tile(Icons.cloud_upload, 'Backup', const [Color(0xFFFB7185), Color(0xFFE11D48)], () => widget.onOpenTab(3)),
          tile(Icons.settings, 'System', const [Color(0xFFE3DCFF), Color(0xFFD1C4FF)], () => _soon('System Check'), fg: const Color(0xFF5B21D6)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return _scaffold(gap);
  }

  Widget _scaffold(Widget gap) {
    return Scaffold(
      backgroundColor: context.bg,
      drawer: _drawer(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _noting ? null : _quickNote,
        icon: _noting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.note_add_outlined),
        label: const Text('Quick note'),
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(fresh: true),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _top(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 96),
              child: Column(children: [_statsGrid(), gap, _diskCard(), gap, _typesCard(), gap, _serverCard(), gap, _recents(), gap, _quick()]),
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
    final stroke = size.width * 6 / 42;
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
