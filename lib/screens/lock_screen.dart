import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/app_lock.dart';
import '../main.dart';
import '../ui/pin_pad.dart';
import '../ui/theme.dart';
import 'login_screen.dart';

/// Wraps the whole app. Draws the lock screen over it when the lock is on, and hides the content in the app switcher.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  AppLifecycleState _state = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock.I.addListener(_changed);
  }

  @override
  void dispose() {
    AppLock.I.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) AppLock.I.onPaused();
    if (s == AppLifecycleState.resumed) AppLock.I.onResumed();
    if (mounted) setState(() => _state = s);
  }

  @override
  Widget build(BuildContext context) {
    final lock = AppLock.I;
    final cover = lock.enabled && !lock.busy && _state != AppLifecycleState.resumed;
    return Stack(
      children: [
        widget.child,
        if (lock.locked) const Positioned.fill(child: LockScreen()),
        if (cover && !lock.locked)
          Positioned.fill(
            child: Container(
              color: kPurpleDark,
              child: Center(child: ClipRRect(borderRadius: BorderRadius.circular(28), child: Image.asset('assets/icon/app_icon.png', width: 110, height: 110))),
            ),
          ),
      ],
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final GlobalKey<PinPadState> _pad = GlobalKey<PinPadState>();
  String? _error;
  bool _confirmForgot = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (AppLock.I.secondsBlocked > 0) {
        setState(() {});
      } else if (_error != null && _error!.startsWith('Too many')) {
        setState(() => _error = null);
      }
    });
    if (AppLock.I.biometric) WidgetsBinding.instance.addPostFrameCallback((_) => _fingerprint());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _fingerprint() async {
    final ok = await AppLock.I.authenticateBiometric('Unlock K-Files');
    if (ok) AppLock.I.unlock();
  }

  void _submit(String pin) {
    final lock = AppLock.I;
    if (lock.secondsBlocked > 0) {
      _pad.currentState?.clear();
      return;
    }
    if (lock.tryPin(pin)) return;
    _pad.currentState?.clear();
    setState(() {
      _error = lock.secondsBlocked > 0 ? 'Too many wrong tries. Wait ${lock.secondsBlocked} seconds.' : 'Wrong PIN. ${5 - lock.failed} tries left.';
    });
  }

  // The lock screen sits above the app's navigator, so dialogs would be hidden behind it. This is an inline panel instead.
  Future<void> _signOut() async {
    await ApiClient.I.logout();
    await AppLock.I.disable();
    resetAuthGuard();
    navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => const LoginScreen()), (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    final lock = AppLock.I;
    final blocked = lock.secondsBlocked;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset('assets/icon/app_icon.png', width: 84, height: 84)),
                const SizedBox(height: 16),
                const Text('Enter your PIN', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('K-Files is locked', style: TextStyle(color: context.muted)),
                const SizedBox(height: 22),
                if (_confirmForgot)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(children: [
                      const Text('Forgot your PIN?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Text(
                        'Signing out removes the app lock and your saved sign-in from this phone. Then you sign in again with your server password.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.muted),
                      ),
                      const SizedBox(height: 18),
                      Row(children: [
                        Expanded(child: OutlinedButton(onPressed: () => setState(() => _confirmForgot = false), child: const Text('Back'))),
                        const SizedBox(width: 10),
                        Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700), onPressed: _signOut, child: const Text('Sign out'))),
                      ]),
                    ]),
                  )
                else
                IgnorePointer(
                  ignoring: blocked > 0,
                  child: Opacity(
                    opacity: blocked > 0 ? 0.4 : 1,
                    child: PinPad(
                      key: _pad,
                      onComplete: _submit,
                      error: blocked > 0 ? 'Too many wrong tries. Wait $blocked seconds.' : _error,
                      onBiometric: lock.biometric ? _fingerprint : null,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (!_confirmForgot) TextButton(onPressed: () => setState(() => _confirmForgot = true), child: const Text('Forgot PIN?')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
