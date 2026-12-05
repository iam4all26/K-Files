import 'package:flutter/material.dart';

import '../core/app_lock.dart';
import '../core/storage.dart';
import '../main.dart';
import '../ui/dialogs.dart';
import '../ui/theme.dart';
import 'pin_flow_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _public = false;
  bool _loaded = false;
  bool _bioAvailable = false;

  @override
  void initState() {
    super.initState();
    AppLock.I.biometricAvailable().then((v) {
      if (mounted) setState(() => _bioAvailable = v);
    });
    Prefs.publicDownload().then((v) {
      if (mounted) setState(() { _public = v; _loaded = true; });
    });
  }

  Future<void> _toggleLock(bool on) async {
    if (on) {
      final ok = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => const PinFlowScreen(mode: PinFlowMode.create, title: 'Set app lock')));
      if (ok == true && mounted) toast(context, 'App lock is on');
    } else {
      final ok = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => const PinFlowScreen(mode: PinFlowMode.verify, title: 'Turn off app lock')));
      if (ok == true) {
        await AppLock.I.disable();
        if (mounted) toast(context, 'App lock is off');
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _changePin() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => const PinFlowScreen(mode: PinFlowMode.verify, title: 'Change PIN')));
    if (ok != true || !mounted) return;
    final saved = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => const PinFlowScreen(mode: PinFlowMode.create, title: 'New PIN')));
    if (saved == true && mounted) toast(context, 'PIN changed');
  }

  Future<void> _toggleBio(bool on) async {
    if (on) {
      final ok = await AppLock.I.authenticateBiometric('Confirm your fingerprint to turn this on');
      if (!ok) {
        if (mounted) toast(context, 'Fingerprint was not confirmed.');
        return;
      }
    }
    await AppLock.I.setBiometric(on);
    if (mounted) setState(() {});
  }

  Future<void> _pickTimeout() async {
    const opts = [[0, 'Immediately'], [30, 'After 30 seconds'], [60, 'After 1 minute'], [300, 'After 5 minutes']];
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Lock the app'),
        children: [
          for (final o in opts)
            ListTile(
              title: Text(o[1] as String),
              trailing: AppLock.I.timeoutSeconds == o[0] ? Icon(Icons.check, color: ctx.accent) : null,
              onTap: () async {
                await AppLock.I.setTimeout(o[0] as int);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  String get _timeoutLabel {
    final s = AppLock.I.timeoutSeconds;
    return s == 0 ? 'Immediately' : (s < 60 ? 'After $s seconds' : 'After ${s ~/ 60} minute${s >= 120 ? 's' : ''}');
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
            secondary: Icon(Icons.lock_outline, color: context.accent),
            title: const Text('App lock'),
            subtitle: const Text('Ask for a 4-digit PIN when the app opens'),
            value: AppLock.I.enabled,
            onChanged: _toggleLock,
          ),
          if (AppLock.I.enabled) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: const Text('Change PIN'),
              onTap: _changePin,
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: const Text('Unlock with fingerprint'),
              subtitle: Text(_bioAvailable ? 'The PIN still works too' : 'No fingerprint is set up on this phone'),
              value: AppLock.I.biometric,
              onChanged: _bioAvailable ? _toggleBio : null,
            ),
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: const Text('Lock the app'),
              subtitle: Text(_timeoutLabel),
              onTap: _pickTimeout,
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: const Text('Ask for PIN to open Trash'),
              subtitle: const Text('Every time you enter the Trash. It closes when you leave or the app goes to the background.'),
              value: AppLock.I.protectTrash,
              onChanged: (v) async {
                await AppLock.I.setProtectTrash(v);
                if (mounted) setState(() {});
              },
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              title: const Text('Ask for PIN to unlock folders'),
              subtitle: const Text('Needed before a locked folder can be unlocked.'),
              value: AppLock.I.protectUnlock,
              onChanged: (v) async {
                await AppLock.I.setProtectUnlock(v);
                if (mounted) setState(() {});
              },
            ),
          ],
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
