// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'transitions.dart';

enum BackgroundStyle { defaults, oled, midnight }

class Appearance extends ChangeNotifier {
  Appearance(this.prefs) {
    primary = prefs.getInt('appearance_primary') ?? 0xffff8b36;
    accent = prefs.getInt('appearance_accent') ?? 0xff007c91;
    background = BackgroundStyle.values.firstWhere(
      (v) => v.name == prefs.getString('appearance_background'),
      orElse: () => BackgroundStyle.defaults,
    );
  }
  final SharedPreferences prefs;
  late int primary, accent;
  late BackgroundStyle background;
  Future<void> setPrimary(int value) async {
    primary = value;
    notifyListeners();
    await prefs.setInt('appearance_primary', value);
  }

  Future<void> setAccent(int value) async {
    accent = value;
    notifyListeners();
    await prefs.setInt('appearance_accent', value);
  }

  Future<void> setBackground(BackgroundStyle value) async {
    background = value;
    notifyListeners();
    await prefs.setString('appearance_background', value.name);
  }

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final backgroundColor = dark
        ? switch (background) {
            BackgroundStyle.oled => const Color(0xff000000),
            BackgroundStyle.midnight => const Color(0xff0b1421),
            _ => const Color(0xff201916),
          }
        : const Color(0xfffff8ef);
    final base = ColorScheme.fromSeed(
      seedColor: Color(primary),
      brightness: brightness,
      surface: backgroundColor,
    );
    final secondary = ColorScheme.fromSeed(
      seedColor: Color(accent),
      brightness: brightness,
    );
    final colors = base.copyWith(
      secondary: secondary.primary,
      onSecondary: secondary.onPrimary,
      secondaryContainer: secondary.primaryContainer,
      onSecondaryContainer: secondary.onPrimaryContainer,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: KomoraPageTransitions()}),
      scaffoldBackgroundColor: backgroundColor,
      textTheme: Typography.material2021(platform: TargetPlatform.android).black
          .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
