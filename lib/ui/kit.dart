import 'package:flutter/material.dart';

import '../core/storage.dart';
import '../main.dart' show themeMode;
import 'dialogs.dart';
import 'theme.dart';

/// Sun / moon / auto icon that cycles System -> Light -> Dark. Put it in any header for one-tap theme switching.
class ThemeToggleButton extends StatelessWidget {
  final Color? color;
  const ThemeToggleButton({super.key, this.color});

  static String _name(ThemeMode m) => m == ThemeMode.dark ? 'Dark' : (m == ThemeMode.light ? 'Light' : 'System');

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, m, _) {
        final icon = m == ThemeMode.dark ? Icons.dark_mode_outlined : (m == ThemeMode.light ? Icons.light_mode_outlined : Icons.brightness_auto_outlined);
        return IconButton(
          tooltip: 'Theme: ${_name(m)} (tap to change)',
          icon: Icon(icon, color: color),
          onPressed: () {
            final next = m == ThemeMode.system ? ThemeMode.light : (m == ThemeMode.light ? ThemeMode.dark : ThemeMode.system);
            themeMode.value = next;
            Prefs.saveTheme(next);
            toast(context, 'Theme: ${_name(next)}');
          },
        );
      },
    );
  }
}

/// Rounded square with the brand gradient and a white icon.
class BrandIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  const BrandIcon(this.icon, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(size * 0.32), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(70), blurRadius: 12, offset: const Offset(0, 5))]),
        child: Icon(icon, color: Colors.white, size: size * 0.52),
      );
}

/// The little "php" tile used for PHP scripts.
class PhpBadge extends StatelessWidget {
  final double size;
  const PhpBadge({super.key, this.size = 46});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: context.isDark ? const Color(0xFF2E2468) : const Color(0xFFEDE7FF), borderRadius: BorderRadius.circular(size * 0.3)),
        child: Text('php', style: TextStyle(fontWeight: FontWeight.w800, fontStyle: FontStyle.italic, fontSize: size * 0.34, color: context.isDark ? const Color(0xFFC4B5FD) : const Color(0xFF5B21D6))),
      );
}

/// "1  What should run?" style heading.
class StepHeader extends StatelessWidget {
  final int number;
  final String title;
  const StepHeader(this.number, this.title, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 22, 0, 12),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle),
            child: Text('$number', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        ]),
      );
}

/// A rounded panel with a hairline border (cards, summaries, list items).
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: color ?? context.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.line)),
      child: child,
    );
    if (onTap == null) return box;
    return Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: box));
  }
}

/// Full-width gradient button.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  const GradientButton({super.key, required this.label, this.icon, required this.onPressed, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled || busy ? 1 : 0.5,
      child: Container(
        height: 54,
        decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(80), blurRadius: 16, offset: const Offset(0, 6))]),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, color: Colors.white, size: 22), const SizedBox(width: 10)],
                      Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16.5)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Header with the hero gradient, rounded bottom, status-bar aware. Children go inside the padding.
class HeroHeader extends StatelessWidget {
  final Widget child;
  final double bottom;
  const HeroHeader({super.key, required this.child, this.bottom = 22});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 6, 8, bottom),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: context.heroColors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
        ),
        child: child,
      );
}

/// Several rows inside one rounded panel, with hairlines between them.
class RowGroup extends StatelessWidget {
  final List<Widget> children;
  const RowGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.line)),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 14, endIndent: 14, color: context.line),
            children[i],
          ],
        ]),
      );
}

/// Icon, title, optional small text and a switch, for settings lists.
class SwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SwitchRow({super.key, required this.icon, required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        child: Row(children: [
          Icon(icon, color: context.accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                if (subtitle != null) Text(subtitle!, style: TextStyle(color: context.muted, fontSize: 11.5)),
              ]),
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ]),
      );
}

/// A box with a dashed rounded border (drop zones).
class DashedBox extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const DashedBox({super.key, required this.child, this.padding = const EdgeInsets.all(20)});

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DashPainter(context.accent.withAlpha(150)),
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(color: context.soft2, borderRadius: BorderRadius.circular(22)),
          child: child,
        ),
      );
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}

/// Floating "New ..." button with the brand gradient.
class GradientFab extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  const GradientFab({super.key, required this.label, required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(99), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(90), blurRadius: 16, offset: const Offset(0, 6))]),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: Colors.white), const SizedBox(width: 8), Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))]),
            ),
          ),
        ),
      );
}
