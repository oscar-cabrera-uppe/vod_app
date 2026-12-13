import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_settings.dart';

class SettingsService {
  static const String _storageKey = 'app_settings_v1';

  static final ValueNotifier<AppSettings> notifier =
      ValueNotifier<AppSettings>(const AppSettings());

  static AppSettings get current => notifier.value;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          notifier.value = AppSettings.fromJson(decoded);
        }
      } catch (_) {
        // mantiene valores por defecto si el json esta danado
      }
    }
  }

  static Future<void> update(AppSettings next) async {
    notifier.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(next.toJson()));
  }

  static void lightHaptic() {
    if (current.enableHaptics) {
      HapticFeedback.lightImpact();
    }
  }

  static Future<void> setThemeId(String themeId) async {
    lightHaptic();
    await update(current.copyWith(themeId: themeId));
  }

  static Future<void> setAccentColor(int colorValue) async {
    lightHaptic();
    await update(current.copyWith(accentColorValue: colorValue));
  }

  static Future<void> setBackgroundImage(String? path) async {
    lightHaptic();
    await update(
      path == null
          ? current.copyWith(clearBackgroundImage: true)
          : current.copyWith(backgroundImagePath: path),
    );
  }

  static Future<void> setBackgroundOverlayOpacity(double opacity) async {
    await update(current.copyWith(backgroundOverlayOpacity: opacity));
  }

  static Future<void> setBackgroundOpacity(double opacity) async {
    await setBackgroundOverlayOpacity(opacity);
  }

  static Future<void> setGridView(bool isGrid) async {
    lightHaptic();
    await update(current.copyWith(isGridView: isGrid));
  }

  static Future<void> setGridColumns(int columns) async {
    lightHaptic();
    await update(current.copyWith(gridColumns: columns.clamp(2, 4)));
  }

  static Future<void> setCatalogLimit(int limit) async {
    await update(current.copyWith(catalogLimit: limit.clamp(20, 200)));
  }

  static Future<void> setEnableFloatingPlayer(bool enabled) async {
    lightHaptic();
    await update(current.copyWith(enableFloatingPlayer: enabled));
  }

  static Future<void> setPreferredLanguage(String lang) async {
    lightHaptic();
    await update(current.copyWith(preferredLanguage: lang));
  }

  static Future<void> setPreferredQuality(String quality) async {
    lightHaptic();
    await update(current.copyWith(preferredQuality: quality));
  }

  static Future<void> setSubtitleFontSize(double size) async {
    await update(current.copyWith(subtitleFontSize: size));
  }

  static Future<void> setSubtitleColor(int colorValue) async {
    lightHaptic();
    await update(current.copyWith(subtitleColorValue: colorValue));
  }

  static Future<void> setEnableHaptics(bool enabled) async {
    await update(current.copyWith(enableHaptics: enabled));
    if (enabled) HapticFeedback.lightImpact();
  }

  static Future<void> setTorrBuffer(int cacheMb, int preloadPercent) async {
    await update(
      current.copyWith(
        torrCacheSizeMb: cacheMb,
        torrPreloadPercent: preloadPercent,
      ),
    );
  }

  // guarda la preferencia de almacenamiento en disco local para torrserver
  static Future<void> setTorrUseDiskCache(bool enabled) async {
    lightHaptic();
    await update(current.copyWith(torrUseDiskCache: enabled));
  }
}