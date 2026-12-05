import 'package:flutter/material.dart';

import '../core/app_lock.dart';
import '../ui/pin_pad.dart';
import '../ui/theme.dart';

enum PinFlowMode { create, verify }

/// Create: asks for a new 4-digit PIN twice and saves it. Verify: checks the current PIN. Pops true on success.
class PinFlowScreen extends StatefulWidget {
  final PinFlowMode mode;
  final String title;
  const PinFlowScreen({super.key, required this.mode, required this.title});

  @override
  State<PinFlowScreen> createState() => _PinFlowScreenState();
}

class _PinFlowScreenState extends State<PinFlowScreen> {
  final GlobalKey<PinPadState> _pad = GlobalKey<PinPadState>();
  String? _first;
  String? _error;
  int _tries = 0;

  void _done(String pin) async {
    if (widget.mode == PinFlowMode.verify) {
      if (AppLock.I.verify(pin)) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      _tries++;
      _pad.currentState?.clear();
      setState(() => _error = _tries >= 5 ? 'Too many wrong tries.' : 'Wrong PIN. Try again.');
      if (_tries >= 5 && mounted) Navigator.pop(context, false);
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
                PinPad(key: _pad, onComplete: _done, error: _error),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
