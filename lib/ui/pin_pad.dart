import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Four dots and a number keypad. Calls [onComplete] with the 4 digits; the owner calls clear() afterwards if needed.
class PinPad extends StatefulWidget {
  final ValueChanged<String> onComplete;
  final VoidCallback? onBiometric;
  final String? error;
  const PinPad({super.key, required this.onComplete, this.onBiometric, this.error});

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> {
  String _pin = '';

  void clear() => setState(() => _pin = '');

  void _add(String d) {
    if (_pin.length >= 4) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (_pin.length == 4) {
      final done = _pin;
      Future<void>.delayed(const Duration(milliseconds: 120), () => widget.onComplete(done));
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Widget _key(String label, {VoidCallback? onTap, IconData? icon}) {
    return SizedBox(
      width: 78,
      height: 66,
      child: InkResponse(
        radius: 40,
        onTap: onTap,
        child: Center(
          child: icon != null ? Icon(icon, size: 26, color: context.accent) : Text(label, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w500)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 9),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _pin.length ? context.accent : Colors.transparent,
                  border: Border.all(color: context.accent, width: 2),
                ),
              ),
          ],
        ),
        SizedBox(
          height: 36,
          child: Center(child: widget.error == null ? null : Text(widget.error!, style: TextStyle(color: Colors.red.shade400, fontSize: 13))),
        ),
        for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) _key(d, onTap: () => _add(d))]),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            widget.onBiometric != null ? _key('', icon: Icons.fingerprint, onTap: widget.onBiometric) : const SizedBox(width: 78, height: 66),
            _key('0', onTap: () => _add('0')),
            _key('', icon: Icons.backspace_outlined, onTap: _back),
          ],
        ),
      ],
    );
  }
}
