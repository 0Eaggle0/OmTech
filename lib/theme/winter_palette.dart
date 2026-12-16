import 'package:flutter/material.dart';

/// Цвета и градиенты из новогодних макетов Stitch.
abstract final class WinterPalette {
  static const night = Color(0xFF0B101B);
  static const deepNight = Color(0xFF070A12);
  static const card = Color(0xFF121826);
  static const raised = Color(0xFF1E273B);
  static const high = Color(0xFF27324A);
  static const line = Color(0xFF2C3850);
  static const muted = Color(0xFFA8B5CC);
  static const ink = Color(0xFFE6ECF8);
  static const snow = Color(0xFFF0F6FF);
  static const frost = Color(0xFF7EC8E3);
  static const gold = Color(0xFFF5C451);
  static const onGold = Color(0xFF2A1B00);
  static const cranberry = Color(0xFFE04F5F);
  static const pine = Color(0xFF2E9E6B);
  static const primary = Color(0xFFA9C7FF);
  static const blue = Color(0xFF2F74CE);
  static const pineDeep = Color(0xFF006C44);
  static const berryDeep = Color(0xFF922D44);

  static const hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF20518C), raised, Color(0xFF105038)],
    stops: [0, 0.53, 1],
  );

  static const ribbon = SweepGradient(
    colors: [cranberry, gold, pine, frost, cranberry],
  );

  static const storyRings = <List<Color>>[
    [cranberry, gold, pine],
    [frost, blue],
    [pine, gold],
    [blue, cranberry],
  ];

  static const workAccents = [frost, gold, cranberry, pine];

  static LinearGradient tile(Color color) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [color, raised],
  );
}
