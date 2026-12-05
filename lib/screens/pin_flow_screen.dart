import 'package:flutter/material.dart';

import '../core/app_lock.dart';
import '../ui/pin_pad.dart';
import '../ui/theme.dart';

enum PinFlowMode { create, verify }

/// Create: asks for a new 4-digit PIN twice and saves it. Verify: checks the current PIN. Pops true on success.
/// Asks for the PIN (or fingerprint) before a protected action.
/// True when it is not needed or was entered correctly.
Future<bool> confirmPin(BuildContext context, String title) async {
  if (!AppLock.I.enabled) return true;
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => PinFlowScreen(mode: PinFlowMode.verify, title: title, allowBiometric: true),
    ),
  );
  return ok == true;
}

class PinFlowScreen extends StatefulWidget {
  final PinFlowMode mode;
  final String title;
  final bool allowBiometric;
  const PinFlowScreen({super.key, required this.mode, required this.title, this.allowBiometric = false});

  @override
  State<PinFlowScreen> createState() => _PinFlowScreenState();
}

class _PinFlowScreenState extends State<PinFlowScreen> {
  final GlobalKey<PinPadState> _pad = GlobalKey<PinPadState>();
  String? _first;
  String? _error;

  bool get _bio => widget.mode == PinFlowMode.verify && widget.allowBiometric && AppLock.I.biometric;

  @override
  void initState() {
    super.initState();
    if (_bio) WidgetsBinding.instance.addPostFrameCallback((_) => _fingerprint());
  }

  Future<void> _fingerprint() async {
    final ok = await AppLock.I.authenticateBiometric('Confirm it is you');
    if (ok && mounted) Navigator.pop(context, true);
  }

  void _done(String pin) async {
    if (widget.mode == PinFlowMode.verify) {
      final lock = AppLock.I;
      if (lock.secondsBlocked > 0) {
        _pad.currentState?.clear();
        setState(() => _error = 'Too many wrong tries. Wait ${lock.secondsBlocked} seconds.');
        return;
      }
      if (lock.tryVerifyOnly(pin)) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      _pad.currentState?.clear();
      setState(() {
        _error = lock.secondsBlocked > 0
            ? 'Too many wrong tries. Wait ${lock.secondsBlocked} seconds.'
            : 'Wrong PIN. ${5 - lock.failed} tries left.';
      });
      return;
    }
    if (_first == null) {
      _pad.currentState?.clear();
      setState(() {
        _first = pin;
        _error = null;
      });
      return;
    }
    if (pin != _first) {
      _pad.currentState?.clear();
      setState(() {
        _first = null;
        _error = 'The two PINs did not match. Start again.';
      });
      return;
    }
    await AppLock.I.setPin(pin);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final create = widget.mode == PinFlowMode.create;
    final heading = create ? (_first == null ? 'Choose a 4-digit PIN' : 'Enter the PIN again') : 'Enter your current PIN';
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: context.accent),
                const SizedBox(height: 14),
                Text(heading, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                const SizedBox(height: 22),
                PinPad(key: _pad, onComplete: _done, error: _error, onBiometric: _bio ? _fingerprint : null),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
