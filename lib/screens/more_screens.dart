import 'package:flutter/material.dart';

import '../core/workspace.dart';
import 'cron/cron_screen.dart';
import 'domains/domains_screen.dart';
import '../core/api.dart';
import '../core/storage.dart';
import '../main.dart';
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
      appBar: AppBar(title: const Text('Tools')),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
          const ComingSoonCard(icon: Icons.merge_type, title: 'Git', subtitle: 'M-Git'),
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
      appBar: AppBar(title: const Text('Backups')),
      body: ListView(
        padding: const EdgeInsets.all(16),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.dns_outlined, color: kPurple),
            title: const Text('Server'),
            subtitle: Text(ApiClient.I.base),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.palette_outlined, color: context.accent),
            title: const Text('Theme'),
            subtitle: ValueListenableBuilder<ThemeMode>(
              valueListenable: themeMode,
              builder: (_, m, __) => Text(m == ThemeMode.dark ? 'Dark' : (m == ThemeMode.light ? 'Light' : 'System default')),
            ),
            onTap: () => _pickTheme(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.settings_outlined, color: context.accent),
            title: const Text('Settings'),
            subtitle: const Text('Downloads, theme'),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout, color: kPurple),
            title: const Text('Sign out'),
            onTap: () => _logout(context),
          ),
          const Divider(height: 1),
          AboutListTile(
            icon: Icon(Icons.info_outline, color: context.accent),
            applicationName: 'K-Files',
            applicationVersion: '1.0.0',
            applicationLegalese: 'Mobile client for the M-Files server control panel.',
          ),
        ],
      ),
    );
  }
}
