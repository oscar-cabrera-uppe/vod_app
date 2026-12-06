import 'dart:io';
import 'package:flutter/material.dart';
import '../core/app_theme.dart';
import '../models/app_settings.dart';
import '../services/settings_service.dart';

// scaffold que aplica automaticamente la imagen de fondo guardada si existe
class AppBackgroundScaffold extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;

  const AppBackgroundScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: SettingsService.notifier,
      builder: (context, settings, _) {
        final bgPath = settings.backgroundImagePath;
        final hasBg = bgPath != null && File(bgPath).existsSync();

        return Stack(
          fit: StackFit.expand,
          children: [
            if (hasBg) ...[
              Image.file(
                File(bgPath),
                fit: BoxFit.cover,
              ),
              Container(
                color: Colors.black.withValues(
                  alpha: settings.backgroundOverlayOpacity,
                ),
              ),
            ],
            Scaffold(
              backgroundColor:
                  hasBg ? Colors.transparent : Theme.of(context).scaffoldBackgroundColor,
              appBar: appBar,
              body: body,
              bottomNavigationBar: bottomNavigationBar,
              floatingActionButton: floatingActionButton,
            ),
          ],
        );
      },
    );
  }
}

// selector circular de tonos por defecto para el color de acento
class AccentColorPicker extends StatelessWidget {
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const AccentColorPicker({
    super.key,
    required this.selectedColor,
    required this.onColorSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: AppTheme.defaultAccentColors.map((color) {
        final isSelected = color.toARGB32() == selectedColor.toARGB32();
        return GestureDetector(
          onTap: () => onColorSelected(color),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? Colors.white : Colors.white24,
                width: isSelected ? 3 : 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.5),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: isSelected
                ? Icon(
                    Icons.check,
                    size: 20,
                    color: color.computeLuminance() > 0.5
                        ? Colors.black
                        : Colors.white,
                  )
                : null,
          ),
        );
      }).toList(),
    );
  }
}