import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// One theme is data: five roles and a brightness. A fifth theme is a new
/// entry in [palettes], never a new screen.
class AppPalette {
  final String id;
  final String nameEn;
  final String nameAr;
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color primary;
  final Color accent;
  final Color warning;

  const AppPalette({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.primary,
    required this.accent,
    required this.warning,
  });

  bool get isDark => brightness == Brightness.dark;

  String name(String languageCode) => languageCode == 'ar' ? nameAr : nameEn;

  Color get text => isDark ? const Color(0xFFE8EDF3) : const Color(0xFF10161D);
  Color get muted =>
      isDark ? const Color(0xFF9AA6B4) : const Color(0xFF5A6774);
  Color get border => isDark ? const Color(0xFF2B333D) : const Color(0xFFDDE3EA);
  Color get surfaceAlt =>
      isDark ? const Color(0xFF20262E) : Color.alphaBlend(primary.withValues(alpha: 0.04), surface);

  ThemeData toThemeData() {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: Colors.white,
      secondary: accent,
      onSecondary: Colors.white,
      error: warning,
      onError: Colors.white,
      surface: surface,
      onSurface: text,
      surfaceContainerHighest: surfaceAlt,
      onSurfaceVariant: muted,
      outline: border,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      // The bar carries the reason a month was not built, and the default put
      // light grey on white: the one sentence the head needed was the one he
      // could not read.
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF112E32),
        contentTextStyle: const TextStyle(
            fontFamily: 'Tajawal', color: Colors.white, fontSize: 15, height: 1.4),
        actionTextColor: accent,
        behavior: SnackBarBehavior.floating,
      ),
      fontFamily: 'Tajawal',
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: text,
          letterSpacing: 0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          textStyle: const TextStyle(
              fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: const TextStyle(
              fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accent, width: 2),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceAlt,
        side: BorderSide(color: border),
        labelStyle: TextStyle(fontFamily: 'Tajawal', color: text, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      textTheme: TextTheme(
        displaySmall: TextStyle(
            fontFamily: 'Tajawal', fontSize: 30, fontWeight: FontWeight.w700, color: text),
        headlineSmall: TextStyle(
            fontFamily: 'Tajawal', fontSize: 22, fontWeight: FontWeight.w700, color: text),
        titleMedium: TextStyle(
            fontFamily: 'Tajawal', fontSize: 17, fontWeight: FontWeight.w700, color: text),
        bodyLarge: TextStyle(fontFamily: 'Tajawal', fontSize: 16, color: text),
        bodyMedium: TextStyle(fontFamily: 'Tajawal', fontSize: 14, color: text),
        bodySmall: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: muted),
        labelLarge: TextStyle(
            fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w700, color: text),
      ),
    );
  }
}

const List<AppPalette> palettes = [
  AppPalette(
    id: 'clinical_navy',
    nameEn: 'Clinical Navy',
    nameAr: 'كحلي إكلينيكي',
    brightness: Brightness.light,
    background: Color(0xFFF2F6FA),
    surface: Color(0xFFFFFFFF),
    primary: Color(0xFF123A5E),
    accent: Color(0xFF0E8A8A),
    warning: Color(0xFFA34A0B),
  ),
  AppPalette(
    id: 'slate_amber',
    nameEn: 'Slate and Amber',
    nameAr: 'رمادي وعنبري',
    brightness: Brightness.light,
    background: Color(0xFFF7F5F2),
    surface: Color(0xFFFFFFFF),
    primary: Color(0xFF334155),
    accent: Color(0xFFB4620E),
    warning: Color(0xFF9E2B25),
  ),
  AppPalette(
    id: 'green_bone',
    nameEn: 'Deep Green and Bone',
    nameAr: 'أخضر غامق وعاجي',
    brightness: Brightness.light,
    background: Color(0xFFF1F0E6),
    surface: Color(0xFFFCFBF5),
    primary: Color(0xFF1E4D3B),
    accent: Color(0xFFB06A24),
    warning: Color(0xFF96271F),
  ),
  AppPalette(
    id: 'charcoal_blue',
    nameEn: 'Charcoal and Electric Blue',
    nameAr: 'فحمي وأزرق كهربي',
    brightness: Brightness.dark,
    background: Color(0xFF12161B),
    surface: Color(0xFF1A1F26),
    primary: Color(0xFF2F6BFF),
    accent: Color(0xFF22D3EE),
    warning: Color(0xFFF0A32A),
  ),
];

AppPalette paletteById(String id) =>
    palettes.firstWhere((p) => p.id == id, orElse: () => palettes.first);

/// The app's scroll behaviour: a mouse drags as a finger does.
///
/// Flutter's default leaves PointerDeviceKind.mouse out of dragDevices on the
/// web and on desktop, so a table that scrolls sideways only answers a
/// trackpad, a scrollbar or a finger - and a mouse drag moves nothing at all.
/// His decision of 26 December 2026: «نفس الشغل على الموبايل هو اللي على الويب»
/// - the same work on the phone is the work on the web - so the mouse is in the
/// set. Touch, stylus and trackpad stay in it, and a vertical list still scrolls
/// by mouse drag as well.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.mouse,
      };
}
