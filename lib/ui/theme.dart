import 'package:flutter/material.dart';

const Color kPurple = Color(0xFF5B21D6);
const Color kPurpleDark = Color(0xFF2E0F7A);
const Color kPurpleSoft = Color(0xFFEFE9FF);
const Color kYellow = Color(0xFFFFC107);

extension AppColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get cardBg => isDark ? const Color(0xFF1B1727) : const Color(0xFFF7F5FF);
  Color get soft => isDark ? const Color(0xFF2B2250) : kPurpleSoft;
  Color get soft2 => isDark ? const Color(0xFF231E36) : const Color(0xFFF4F2FB);
  Color get muted => isDark ? Colors.white60 : Colors.black54;
  Color get accent => isDark ? const Color(0xFFB9A2FF) : kPurple;
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final primary = dark ? const Color(0xFF7B4DFF) : kPurple;
  final accent = dark ? const Color(0xFFB9A2FF) : kPurple;
  final cs = ColorScheme.fromSeed(seedColor: kPurple, brightness: b, primary: primary, secondary: kYellow);
  final panel = dark ? const Color(0xFF1A1626) : Colors.white;
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    fontFamily: 'Inter',
    colorScheme: cs,
    scaffoldBackgroundColor: dark ? const Color(0xFF0F0D17) : Colors.white,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF1B1238) : kPurple,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: const TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF151220) : Colors.white,
      indicatorColor: dark ? const Color(0xFF2B2250) : kPurpleSoft,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? accent : (dark ? Colors.white60 : Colors.black54),
          )),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? accent : (dark ? Colors.white60 : Colors.black54))),
    ),
    dialogTheme: DialogThemeData(backgroundColor: panel),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: panel),
    popupMenuTheme: PopupMenuThemeData(color: panel),
    dividerTheme: DividerThemeData(color: dark ? const Color(0xFF2A2538) : const Color(0xFFE6E3EF), thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      isDense: true,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}
