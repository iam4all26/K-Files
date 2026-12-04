import 'package:flutter/material.dart';

import '../core/storage.dart';
import '../main.dart';
import '../ui/theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _public = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Prefs.publicDownload().then((v) {
      if (mounted) setState(() { _public = v; _loaded = true; });
    });
  }

  Future<void> _pickTheme() async {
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
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mode = themeMode.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(Icons.palette_outlined, color: context.accent),
            title: const Text('Theme'),
            subtitle: Text(mode == ThemeMode.dark ? 'Dark' : (mode == ThemeMode.light ? 'Light' : 'System default')),
            onTap: _pickTheme,
          ),
          const Divider(height: 1),
          SwitchListTile(
            secondary: Icon(Icons.download_for_offline_outlined, color: context.accent),
            title: const Text('Save downloads to the Downloads folder'),
            subtitle: const Text('Also puts a copy of every download in Downloads/KFiles on your phone, visible in any file manager. Needs Android 10 or newer and the media save add-on. Off by default.'),
            value: _public,
            onChanged: !_loaded
                ? null
                : (v) {
                    setState(() => _public = v);
                    Prefs.savePublicDownload(v);
                  },
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Without this switch, downloads stay in the app. After each download you can still open it, share it, or save it to any folder.',
              style: TextStyle(color: context.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
