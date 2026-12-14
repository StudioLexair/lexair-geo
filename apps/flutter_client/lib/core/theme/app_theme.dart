import 'package:flutter/material.dart';

import 'app_preferences.dart';

/// Identidad visual LEXAIR GEO: GIS de escritorio sobrio, azul petróleo
/// con acento cobre discreto (Studio Lexair). Tipografía del sistema para
/// no depender de fuentes descargadas.
class LexairColors {
  static const ink = Color(0xFF14232E);
  static const panel = Color(0xFFF4F6F8);
  static const sidebar = Color(0xFF102A38);
  static const sidebarActive = Color(0xFF1E4A5F);
  static const primary = Color(0xFF0F6C81);
  static const accent = Color(0xFFC07A3A);
  static const barra = Color(0xFF0F2E21); // verde oscuro de la barra de título
  static const border = Color(0xFFDDE2E7);
  static const field = Color(0xFFF0F3F6);
  static const groupA = Color(0xFF1565C0);
  static const groupB = Color(0xFFC62828);
  static const groupAB = Color(0xFF6A1B9A);
  static const ok = Color(0xFF2E7D32);
  static const warn = Color(0xFFEF8F00);
  static const danger = Color(0xFFC62828);
  static const muted = Color(0xFF5F6B76);
}

ThemeData buildLexairTheme({
  Color accent = LexairColors.primary,
  UiDensity density = UiDensity.compact,
}) {
  final comfortable = density == UiDensity.comfortable;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    primary: accent,
    secondary: accent == LexairColors.accent ? LexairColors.primary : LexairColors.accent,
    surface: Colors.white,
  );
  const fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
    borderSide: BorderSide(color: LexairColors.border),
  );
  return ThemeData(
    useMaterial3: true,
    // Fuente empaquetada: idéntica en Windows y Web y sin descargas externas.
    fontFamily: 'NotoSans',
    colorScheme: scheme,
    scaffoldBackgroundColor: LexairColors.panel,
    visualDensity: comfortable ? VisualDensity.standard : VisualDensity.compact,
    dividerTheme: const DividerThemeData(color: LexairColors.border, space: 1),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: LexairColors.border),
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textTheme: const TextTheme(
      titleMedium: TextStyle(fontWeight: FontWeight.w600, color: LexairColors.ink),
      titleSmall: TextStyle(fontWeight: FontWeight.w600, color: LexairColors.ink),
      bodySmall: TextStyle(color: LexairColors.muted),
    ),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 400)),
  );
}
