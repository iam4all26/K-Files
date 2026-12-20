import 'package:flutter/material.dart';

import '../core/workspace.dart';
import 'cron/cron_screen.dart';
import 'git/git_screen.dart';
import 'domains/domains_screen.dart';
import '../core/api.dart';
import '../core/storage.dart';
import '../main.dart';
import '../ui/kit.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'db/database_manager_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';

class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('Tools'), actions: const [ThemeToggleButton(color: Colors.white)]),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          LiveToolCard(
            icon: Icons.storage_outlined,
            title: 'Database Manager',
            subtitle: 'Databases, tables, SQL and users',
            onTap: () => Workspace.I.open<void>(context, key: 'tool:db', title: 'Database', icon: Icons.storage_outlined, builder: (_) => const DatabaseManagerScreen()),
          ),
          LiveToolCard(
            icon: Icons.event_repeat_outlined,
            title: 'Cron Jobs',
            subtitle: 'Scheduled tasks on your hosting',
            onTap: () => Workspace.I.open<void>(context, key: 'tool:cron', title: 'Cron Jobs', icon: Icons.event_repeat_outlined, builder: (_) => const CronScreen()),
          ),
          LiveToolCard(
            icon: Icons.language,
            title: 'Domains',
            subtitle: 'Domains, subdomains, aliases and redirects',
            onTap: () => Workspace.I.open<void>(context, key: 'tool:domains', title: 'Domains', icon: Icons.language, builder: (_) => const DomainsScreen()),
          ),
          LiveToolCard(
            icon: Icons.merge_type,
            title: 'Git',
            subtitle: 'GitHub repositories, files, commits and branches',
            onTap: () => Workspace.I.open<void>(context, key: 'tool:git', title: 'Git', icon: Icons.merge_type, builder: (_) => const GitScreen()),
          ),
          const ComingSoonCard(icon: Icons.restore_page_outlined, title: 'Restore', subtitle: 'M-Restore'),
          const ComingSoonCard(icon: Icons.fact_check_outlined, title: 'System Check', subtitle: 'Server health'),
        ],
      ),
    );
  }
}

class BackupsScreen extends StatelessWidget {
  const BackupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('Backups'), actions: const [ThemeToggleButton(color: Colors.white)]),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: const [
          ComingSoonCard(icon: Icons.cloud_upload_outlined, title: 'Backups', subtitle: 'Destinations, schedule and history'),
        ],
      ),
    );
  }
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    await ApiClient.I.logout();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (r) => false,
    );
  }

  Future<void> _pickTheme(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Theme'),
        children: [
          for (final o in const [
            [ThemeMode.system, 'System default'],
            [ThemeMode.light, 'Light'],
            [ThemeMode.dark, 'Dark'],
          ])
            ListTile(
              title: Text(o[1] as String),
              trailing: themeMode.value == o[0] ? Icon(Icons.check, color: ctx.accent) : null,
              onTap: () {
                themeMode.value = o[0] as ThemeMode;
                Prefs.saveTheme(o[0] as ThemeMode);
                Navigator.pop(ctx);
              },
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, String sub, VoidCallback onTap, {Color? color, Widget? subWidget}) {
    final c = color ?? context.accent;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.line)),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            child: Row(children: [
              Container(width: 46, height: 46, decoration: BoxDecoration(color: c.withAlpha(32), borderRadius: BorderRadius.circular(14)), child: Icon(icon, color: c, size: 24)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
                  if (subWidget != null) subWidget else if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12.5)),
                ]),
              ),
              Icon(Icons.chevron_right, color: context.muted),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('More'), actions: const [ThemeToggleButton(color: Colors.white)]),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: context.isDark ? const [Color(0xFF3B1F9E), Color(0xFF1C1250)] : const [Color(0xFFEDE7FF), Color(0xFFF7F4FF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: context.line),
            ),
            child: Row(children: [
              const BrandIcon(Icons.layers_rounded, size: 62),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Flexible(child: Text('Kainuwa Panel', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
                    const SizedBox(width: 8),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2), decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(99)), child: Text('v1.0.0', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: context.accent))),
                  ]),
                  const SizedBox(height: 2),
                  Text('Hosting Management App', style: TextStyle(color: context.muted, fontSize: 13)),
                ]),
              ),
            ]),
          ),
          _row(context, Icons.dns_outlined, 'Server', ApiClient.I.base, () {}),
          _row(
            context,
            Icons.palette_outlined,
            'Theme',
            '',
            () => _pickTheme(context),
            subWidget: ValueListenableBuilder<ThemeMode>(
              valueListenable: themeMode,
              builder: (_, m, __) => Text(m == ThemeMode.dark ? 'Dark' : (m == ThemeMode.light ? 'Light' : 'System default'), style: TextStyle(color: context.muted, fontSize: 12.5)),
            ),
          ),
          _row(context, Icons.settings_outlined, 'Settings', 'Downloads, security, and more', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen()))),
          _row(
            context,
            Icons.info_outline,
            'About K-Files',
            'App info, version and credits',
            () => showAboutDialog(context: context, applicationName: 'K-Files', applicationVersion: '1.0.0', applicationLegalese: 'Mobile client for the M-Files server control panel.'),
          ),
          _row(context, Icons.logout, 'Sign out', '', () => _logout(context), color: const Color(0xFFE11D48)),
        ],
      ),
    );
  }
}
