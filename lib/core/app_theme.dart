import 'package:flutter/material.dart';
import '../models/app_settings.dart';

class AppTheme {
  // tonos default disponibles para el color picker de acento
  static const List<Color> defaultAccentColors = [
    Color(0xFF7C4DFF), // morado intenso
    Color(0xFF536DFE), // indigo
    Color(0xFF448AFF), // azul
    Color(0xFF00B8D4), // cian
    Color(0xFF00BFA5), // verde agua
    Color(0xFF69F0AE), // menta
    Color(0xFFFFAB40), // ambar
    Color(0xFFFF6E40), // naranja suave
    Color(0xFFFF4081), // rosa
    Color(0xFFB0BEC5), // plata neutro
  ];

  // nombres visibles de los 3 temas oscuros
  static const Map<String, String> darkThemes = {
    'amoled': 'AMOLED Negro',
    'slate': 'Pizarra Nocturna',
    'graphite': 'Grafito Neutro',
  };

  static ThemeData buildTheme(AppSettings settings) {
    final accent = settings.accentColor;

    Color scaffoldBg;
    Color surfaceBg;
    Color cardBg;

    switch (settings.themeId) {
      case 'slate':
        scaffoldBg = const Color(0xFF0F172A);
        surfaceBg = const Color(0xFF162033);
        cardBg = const Color(0xFF1E293B);
        break;
      case 'graphite':
        scaffoldBg = const Color(0xFF141416);
        surfaceBg = const Color(0xFF1C1C1F);
        cardBg = const Color(0xFF242428);
        break;
      case 'amoled':
      default:
        scaffoldBg = const Color(0xFF000000);
        surfaceBg = const Color(0xFF0B0B0D);
        cardBg = const Color(0xFF141417);
        break;
    }

    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      primary: accent,
      surface: surfaceBg,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg.withValues(alpha: 0.88),
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardBg.withValues(alpha: 0.85),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg.withValues(alpha: 0.8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor:
              accent.computeLuminance() > 0.5 ? Colors.black : Colors.white,
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}