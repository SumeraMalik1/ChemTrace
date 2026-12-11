import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Colours from the approved ChemTrace design.
class C {
  static const teal = Color(0xFF0F766E);
  static const tealDark = Color(0xFF0B4F49);
  static const tealText = Color(0xFF0B5E57);
  static const tealSoft = Color(0xFFE6F3F0);
  static const tealLine = Color(0xFFB9DDD5);
  static const ink = Color(0xFF13201C);
  static const ink2 = Color(0xFF1B2420);
  static const muted = Color(0xFF46514C);
  static const faint = Color(0xFF6A746F);
  static const line = Color(0xFFDCE0DB);
  static const line2 = Color(0xFFECEFEA);
  static const field = Color(0xFFC6CCC7);
  static const bg = Color(0xFFF5F6F3);
  static const bgTable = Color(0xFFF8F9F7);
  static const header = Color(0xFF13201C);
  static const header2 = Color(0xFF1F2E29);
  static const headerLine = Color(0xFF34443E);
  static const headerMuted = Color(0xFFA7B3AE);
  static const amber = Color(0xFFB45309);
  static const red = Color(0xFF9A2A20);
  static const warnBg = Color(0xFFFFF7ED);
  static const warnLine = Color(0xFFE8A35C);
}

/// Chip colour pairs (background, text).
class Tone {
  const Tone(this.bg, this.fg, [this.strong]);
  final Color bg;
  final Color fg;
  final Color? strong;
  static const orange = Tone(Color(0xFFFCEBD5), Color(0xFF6B2E05), Color(0xFFB45309));
  static const blue = Tone(Color(0xFFDCE6FB), Color(0xFF1E3A8A), Color(0xFF1D4ED8));
  static const green = Tone(Color(0xFFE5F3EC), Color(0xFF1E6B35), Color(0xFF2F8F4E));
  static const purple = Tone(Color(0xFFEFE7FA), Color(0xFF5B2B91));
  static const grey = Tone(Color(0xFFECEFEA), Color(0xFF3C4742));
  static const red = Tone(Color(0xFFFBE5E3), Color(0xFF9A2A20));
  static const teal = Tone(Color(0xFFE6F3F0), Color(0xFF0B4F49));
  static const docBlue = Tone(Color(0xFFE2EAFB), Color(0xFF1E3A8A));

  /// With mentor, At laboratory, Results ready.
  static const stages = [orange, blue, green];
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: C.teal, primary: C.teal, surface: Colors.white),
    scaffoldBackgroundColor: C.bg,
    fontFamily: Platform.isWindows ? 'Segoe UI' : null,
  );
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: c, width: w),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: border(C.field),
      enabledBorder: border(C.field),
      focusedBorder: border(C.teal, 2),
      hintStyle: const TextStyle(color: C.faint, fontSize: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.teal,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontFamily: 'Segoe UI', fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.tealText,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        side: const BorderSide(color: C.teal, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontFamily: 'Segoe UI', fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.ink,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontFamily: 'Segoe UI', fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      actionTextColor: const Color(0xFF9FE3D6),
      width: Platform.isAndroid ? null : 560,
    ),
    dividerColor: C.line2,
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 400)),
  );
}

const h1 = TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: C.ink, letterSpacing: -.2);
const h2 = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink);
const body = TextStyle(fontSize: 14, color: C.ink);
const small = TextStyle(fontSize: 13, color: C.muted);
const tiny = TextStyle(fontSize: 12, color: C.muted);
const label = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink);
