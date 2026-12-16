import 'package:flutter/material.dart';
import '../services/app_prefs.dart';

/// Хранит оформление и режим классической темы независимо друг от друга.
class ThemeController extends ChangeNotifier {
  static const _prefsKey = 'theme_mode';
  static const _winterKey = 'winter_theme_enabled';

  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;

  bool _winterEnabled = true;
  bool get winterEnabled => _winterEnabled;
  ThemeMode get effectiveMode => _winterEnabled ? ThemeMode.dark : _mode;

  /// Загружает сохранённый режим. Вызывать до runApp.
  Future<void> load() async {
    final prefs = appPrefs;
    final stored = await prefs.getString(_prefsKey);
    _mode = _fromString(stored);
    _winterEnabled = await prefs.getBool(_winterKey) ?? true;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    final prefs = appPrefs;
    await prefs.setString(_prefsKey, mode.name);
  }

  Future<void> setWinterEnabled(bool enabled) async {
    if (enabled == _winterEnabled) return;
    _winterEnabled = enabled;
    notifyListeners();
    await appPrefs.setBool(_winterKey, enabled);
  }

  static ThemeMode _fromString(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }
}
