import 'package:flutter/material.dart';

import '../core/app_lock.dart';
import '../core/storage.dart';
import '../main.dart';
import '../ui/dialogs.dart';
import '../ui/kit.dart';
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

  Widget _head(IconData icon, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: context.accent, size: 20)),
          const SizedBox(width: 10),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _navRow(IconData icon, String title, String sub, VoidCallback onTap, {Widget? trailing}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(children: [
            Icon(icon, color: context.accent, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(color: context.muted, fontSize: 11.5)),
              ]),
            ),
            trailing ?? Icon(Icons.chevron_right, color: context.muted),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final mode = themeMode.value;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('Settings'), actions: const [ThemeToggleButton(color: Colors.white)]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
        children: [
          _head(Icons.palette_outlined, 'Appearance'),
          RowGroup(children: [
            _navRow(
              Icons.light_mode_outlined,
              'Theme',
              '',
              _pickTheme,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(mode == ThemeMode.dark ? 'Dark' : (mode == ThemeMode.light ? 'Light' : 'System default'), style: TextStyle(color: context.muted, fontSize: 13)),
                Icon(Icons.keyboard_arrow_down, color: context.muted),
              ]),
            ),
          ]),
          _head(Icons.shield_outlined, 'Security'),
          RowGroup(children: [
            SwitchRow(icon: Icons.lock_outline, title: 'App lock', subtitle: 'Ask for a 4-digit PIN when the app opens', value: AppLock.I.enabled, onChanged: _toggleLock),
            if (AppLock.I.enabled) ...[
              _navRow(Icons.vpn_key_outlined, 'Change PIN', '', _changePin),
              SwitchRow(
                icon: Icons.fingerprint,
                title: 'Unlock with fingerprint',
                subtitle: _bioAvailable ? 'The PIN still works too' : 'No fingerprint is set up on this phone',
                value: AppLock.I.biometric,
                onChanged: _bioAvailable ? _toggleBio : null,
              ),
              _navRow(Icons.schedule, 'Lock the app', _timeoutLabel, _pickTimeout),
              SwitchRow(
                icon: Icons.delete_outline,
                title: 'Ask for PIN to open Trash',
                subtitle: 'Every time you enter the Trash. It closes when you leave or the app goes to the background.',
                value: AppLock.I.protectTrash,
                onChanged: (v) async {
                  await AppLock.I.setProtectTrash(v);
                  if (mounted) setState(() {});
                },
              ),
              SwitchRow(
                icon: Icons.folder_outlined,
                title: 'Ask for PIN to unlock folders',
                subtitle: 'Needed before a locked folder can be unlocked.',
                value: AppLock.I.protectUnlock,
                onChanged: (v) async {
                  await AppLock.I.setProtectUnlock(v);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ]),
          _head(Icons.download_outlined, 'Downloads'),
          RowGroup(children: [
            SwitchRow(
              icon: Icons.download_for_offline_outlined,
              title: 'Save downloads to the Downloads folder',
              subtitle: 'Also puts a copy of every download in Downloads/KFiles on your phone, visible in any file manager. Needs Android 10 or newer and the media save add-on. Off by default.',
              value: _public,
              onChanged: !_loaded
                  ? null
                  : (v) {
                      setState(() => _public = v);
                      Prefs.savePublicDownload(v);
                    },
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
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
