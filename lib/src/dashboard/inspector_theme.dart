// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/api_event.dart';

/// Color tokens for the In-App API Inspector UI (isolated from host app theme).
@immutable
class InspectorPalette {
  const InspectorPalette({
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.success,
    required this.warning,
    required this.error,
    required this.purple,
    required this.teal,
    required this.codeBackground,
  });

  final bool isDark;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color success;
  final Color warning;
  final Color error;
  final Color purple;
  final Color teal;
  final Color codeBackground;

  static const InspectorPalette dark = InspectorPalette(
    isDark: true,
    background: Color(0xFF0D1117),
    surface: Color(0xFF161B22),
    surfaceElevated: Color(0xFF21262D),
    border: Color(0xFF30363D),
    textPrimary: Color(0xFFF0F6FC),
    textSecondary: Color(0xFFC9D1D9),
    textMuted: Color(0xFF8B949E),
    accent: Color(0xFF58A6FF),
    success: Color(0xFF3FB950),
    warning: Color(0xFFD29922),
    error: Color(0xFFF85149),
    purple: Color(0xFFBC8CFF),
    teal: Color(0xFF39C5CF),
    codeBackground: Color(0xFF0B0F14),
  );

  static const InspectorPalette light = InspectorPalette(
    isDark: false,
    background: Color(0xFFF6F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF0F3F6),
    border: Color(0xFFD0D7DE),
    textPrimary: Color(0xFF1F2328),
    textSecondary: Color(0xFF424A53),
    textMuted: Color(0xFF656D76),
    accent: Color(0xFF0969DA),
    success: Color(0xFF1A7F37),
    warning: Color(0xFF9A6700),
    error: Color(0xFFCF222E),
    purple: Color(0xFF8250DF),
    teal: Color(0xFF0E7490),
    codeBackground: Color(0xFFF3F5F7),
  );

  static InspectorPalette of(bool darkMode) => darkMode ? dark : light;

  static final ThemeData _cachedDarkTheme = dark._createThemeData();
  static final ThemeData _cachedLightTheme = light._createThemeData();

  static const TextStyle monoStyle = TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: <String>[
      'SF Mono',
      'JetBrains Mono',
      'Menlo',
      'Consolas',
      'Courier New',
    ],
  );

  Color methodColor(String method) {
    switch (method.toUpperCase()) {
      case 'GET':
        return accent;
      case 'POST':
        return purple;
      case 'PUT':
        return warning;
      case 'PATCH':
        return teal;
      case 'DELETE':
        return error;
      default:
        return textMuted;
    }
  }

  Color statusColor(ApiEvent event) {
    if (event.isPending) return accent;
    if (event.isCancelled) return warning;
    if (event.isError) return error;
    final code = event.statusCode;
    if (code == null) return success;
    if (code >= 200 && code < 300) return success;
    if (code >= 300 && code < 400) return teal;
    if (code >= 400 && code < 500) return warning;
    return error;
  }

  ThemeData toThemeData() => isDark ? _cachedDarkTheme : _cachedLightTheme;

  ThemeData _createThemeData() {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      cardColor: surface,
      dividerColor: border,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: accent,
        onPrimary: isDark ? const Color(0xFF0D1117) : Colors.white,
        secondary: purple,
        onSecondary: Colors.white,
        error: error,
        onError: Colors.white,
        surface: surface,
        onSurface: textPrimary,
      ),
      textTheme: TextTheme(
        bodyMedium: TextStyle(color: textPrimary, fontSize: 13),
        bodySmall: TextStyle(color: textSecondary, fontSize: 12),
        titleMedium: TextStyle(
          color: textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceElevated,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        hintStyle: TextStyle(color: textMuted, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
    );
  }
}
