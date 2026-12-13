import 'package:flutter/material.dart';

class AppSettings {
  final String themeId;
  final int accentColorValue;
  final String? backgroundImagePath;
  final double backgroundOverlayOpacity;
  final bool isGridView;
  final int gridColumns;
  final int catalogLimit;
  final bool enableFloatingPlayer;
  final String preferredLanguage;
  final String preferredQuality;
  final double subtitleFontSize;
  final int subtitleColorValue;
  final bool enableHaptics;
  final int torrCacheSizeMb;
  final int torrPreloadPercent;
  final bool torrUseDiskCache;

  const AppSettings({
    this.themeId = 'amoled',
    this.accentColorValue = 0xFF7C4DFF,
    this.backgroundImagePath,
    this.backgroundOverlayOpacity = 0.72,
    this.isGridView = true,
    this.gridColumns = 2,
    this.catalogLimit = 50,
    this.enableFloatingPlayer = true,
    this.preferredLanguage = 'es',
    this.preferredQuality = 'Todas',
    this.subtitleFontSize = 18.0,
    this.subtitleColorValue = 0xFFFFFFFF,
    this.enableHaptics = true,
    this.torrCacheSizeMb = 128,
    this.torrPreloadPercent = 40,
    this.torrUseDiskCache = true,
  });

  Color get accentColor => Color(accentColorValue);
  Color get subtitleColor => Color(subtitleColorValue);
  double get backgroundOpacity => backgroundOverlayOpacity;

  AppSettings copyWith({
    String? themeId,
    int? accentColorValue,
    String? backgroundImagePath,
    bool clearBackgroundImage = false,
    double? backgroundOverlayOpacity,
    bool? isGridView,
    int? gridColumns,
    int? catalogLimit,
    bool? enableFloatingPlayer,
    String? preferredLanguage,
    String? preferredQuality,
    double? subtitleFontSize,
    int? subtitleColorValue,
    bool? enableHaptics,
    int? torrCacheSizeMb,
    int? torrPreloadPercent,
    bool? torrUseDiskCache,
  }) {
    return AppSettings(
      themeId: themeId ?? this.themeId,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      backgroundImagePath: clearBackgroundImage
          ? null
          : (backgroundImagePath ?? this.backgroundImagePath),
      backgroundOverlayOpacity:
          backgroundOverlayOpacity ?? this.backgroundOverlayOpacity,
      isGridView: isGridView ?? this.isGridView,
      gridColumns: gridColumns ?? this.gridColumns,
      catalogLimit: catalogLimit ?? this.catalogLimit,
      enableFloatingPlayer: enableFloatingPlayer ?? this.enableFloatingPlayer,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      subtitleColorValue: subtitleColorValue ?? this.subtitleColorValue,
      enableHaptics: enableHaptics ?? this.enableHaptics,
      torrCacheSizeMb: torrCacheSizeMb ?? this.torrCacheSizeMb,
      torrPreloadPercent: torrPreloadPercent ?? this.torrPreloadPercent,
      torrUseDiskCache: torrUseDiskCache ?? this.torrUseDiskCache,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'themeId': themeId,
      'accentColorValue': accentColorValue,
      'backgroundImagePath': backgroundImagePath,
      'backgroundOverlayOpacity': backgroundOverlayOpacity,
      'isGridView': isGridView,
      'gridColumns': gridColumns,
      'catalogLimit': catalogLimit,
      'enableFloatingPlayer': enableFloatingPlayer,
      'preferredLanguage': preferredLanguage,
      'preferredQuality': preferredQuality,
      'subtitleFontSize': subtitleFontSize,
      'subtitleColorValue': subtitleColorValue,
      'enableHaptics': enableHaptics,
      'torrCacheSizeMb': torrCacheSizeMb,
      'torrPreloadPercent': torrPreloadPercent,
      'torrUseDiskCache': torrUseDiskCache,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawOpacity =
        json['backgroundOverlayOpacity'] ?? json['backgroundOpacity'];

    return AppSettings(
      themeId: json['themeId'] as String? ?? 'amoled',
      accentColorValue:
          (json['accentColorValue'] as num?)?.toInt() ?? 0xFF7C4DFF,
      backgroundImagePath: json['backgroundImagePath'] as String?,
      backgroundOverlayOpacity: (rawOpacity as num?)?.toDouble() ?? 0.72,
      isGridView: json['isGridView'] as bool? ?? true,
      gridColumns: ((json['gridColumns'] as num?)?.toInt() ?? 2).clamp(2, 4),
      catalogLimit:
          ((json['catalogLimit'] as num?)?.toInt() ?? 50).clamp(20, 200),
      enableFloatingPlayer: json['enableFloatingPlayer'] as bool? ?? true,
      preferredLanguage: json['preferredLanguage'] as String? ?? 'es',
      preferredQuality: json['preferredQuality'] as String? ?? 'Todas',
      subtitleFontSize:
          (json['subtitleFontSize'] as num?)?.toDouble() ?? 18.0,
      subtitleColorValue:
          (json['subtitleColorValue'] as num?)?.toInt() ?? 0xFFFFFFFF,
      enableHaptics: json['enableHaptics'] as bool? ?? true,
      torrCacheSizeMb: (json['torrCacheSizeMb'] as num?)?.toInt() ?? 128,
      torrPreloadPercent:
          (json['torrPreloadPercent'] as num?)?.toInt() ?? 40,
      torrUseDiskCache: json['torrUseDiskCache'] as bool? ?? true,
    );
  }
}