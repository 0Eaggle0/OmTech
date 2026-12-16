import 'package:campus2_0/controllers/theme_controller.dart';
import 'package:campus2_0/services/app_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test(
    'New Year is the default, without overwriting the classic mode',
    () async {
      await appPrefs.setString('theme_mode', ThemeMode.light.name);
      final controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.winterEnabled, isTrue);
      expect(controller.effectiveMode, ThemeMode.dark);
      expect(controller.mode, ThemeMode.light);

      await controller.setWinterEnabled(false);
      expect(controller.effectiveMode, ThemeMode.light);

      final restored = ThemeController();
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.winterEnabled, isFalse);
      expect(restored.effectiveMode, ThemeMode.light);

      await restored.setWinterEnabled(true);
      final restarted = ThemeController();
      addTearDown(restarted.dispose);
      await restarted.load();
      expect(restarted.winterEnabled, isTrue);
      expect(restarted.mode, ThemeMode.light);
    },
  );
}
