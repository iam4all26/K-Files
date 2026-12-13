import 'package:flutter/material.dart';

const Color kPurple = Color(0xFF5B21D6);
const Color kPurpleDark = Color(0xFF2E0F7A);
const Color kPurpleSoft = Color(0xFFEFE9FF);
const Color kYellow = Color(0xFFFFC107);

const LinearGradient kBrandGradient = LinearGradient(colors: [Color(0xFF8B5CF6), Color(0xFF6D28D9)], begin: Alignment.topLeft, end: Alignment.bottomRight);

extension AppColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get cardBg => isDark ? const Color(0xFF1A1433) : Colors.white;
  Color get soft => isDark ? const Color(0xFF2A2150) : kPurpleSoft;
  Color get soft2 => isDark ? const Color(0xFF211A3D) : const Color(0xFFF4F2FB);
  Color get muted => isDark ? Colors.white60 : Colors.black54;
  Color get accent => isDark ? const Color(0xFFB9A2FF) : kPurple;

  /// Page background, panel (card) fill and hairline border of the modern look.
  Color get bg => isDark ? const Color(0xFF0D0A1F) : const Color(0xFFF7F6FC);
  Color get panel => isDark ? const Color(0xFF1A1433) : Colors.white;
  Color get line => isDark ? const Color(0xFF2D2552) : const Color(0xFFE6E1F6);

  /// Gradient used by hero headers (dark: deep violet, light: brand purple).
  List<Color> get heroColors => isDark ? const [Color(0xFF1E1250), Color(0xFF0D0A1F)] : const [Color(0xFF7C3AED), Color(0xFF5B21D6)];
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
    scaffoldBackgroundColor: dark ? const Color(0xFF0D0A1F) : const Color(0xFFF7F6FC),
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
    cardTheme: CardThemeData(color: dark ? const Color(0xFF1A1433) : Colors.white, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: dark ? const Color(0xFF2D2552) : const Color(0xFFE0DAF3)),
      selectedColor: dark ? const Color(0xFF3B2A7A) : kPurpleSoft,
      backgroundColor: dark ? const Color(0xFF1A1433) : Colors.white,
      labelStyle: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13, color: dark ? Colors.white : const Color(0xFF241C45)),
      secondaryLabelStyle: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 13, color: dark ? const Color(0xFFE4DAFF) : const Color(0xFF5B21D6)),
      checkmarkColor: dark ? const Color(0xFFE4DAFF) : const Color(0xFF5B21D6),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: Colors.white,
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: dark ? const Color(0xFF16112B) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: dark ? const Color(0xFF2D2552) : const Color(0xFFDDD6F3))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: dark ? const Color(0xFF2D2552) : const Color(0xFFDDD6F3))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: accent, width: 1.6)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: accent,
        side: BorderSide(color: dark ? const Color(0xFF3A2F68) : const Color(0xFFD5CBF3)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}
