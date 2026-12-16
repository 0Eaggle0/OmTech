import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/winter_palette.dart';

/// Декорации лежат под вкладками и не участвуют в жестах и семантике.
class WinterBackdrop extends StatelessWidget {
  const WinterBackdrop({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF17243E), WinterPalette.night, Color(0xFF0D201F)],
        stops: [0, 0.46, 1],
      ),
    ),
    child: _WinterCanvas(),
  );
}

/// Ель и мягко мерцающие игрушки на главной карточке.
class WinterHeroDecoration extends StatelessWidget {
  const WinterHeroDecoration({super.key});

  @override
  Widget build(BuildContext context) => const _WinterCanvas(hero: true);
}

/// Снежинки оседают лёгким инеем, не перекрывая край карточки.
class WinterCardSnow extends StatefulWidget {
  const WinterCardSnow({super.key});

  @override
  State<WinterCardSnow> createState() => _WinterCardSnowState();
}

class _WinterCardSnowState extends State<WinterCardSnow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  late final AppLifecycleListener _lifecycle;
  bool _visible = true;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _visible =
        (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.of(context);
    _sync();
  }

  void _sync() {
    final active =
        _visible &&
        !_reduceMotion &&
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed);
    if (active && _clock.value < 1 && !_clock.isAnimating) {
      _clock.forward();
    } else if (!active && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _CardSnowPainter(
          _reduceMotion ? const AlwaysStoppedAnimation(1.0) : _clock,
        ),
      ),
    ),
  );
}

typedef _FrostGrain = ({
  double x,
  double y,
  double radius,
  double start,
  double flight,
  double sway,
  double opacity,
  bool crystal,
});

class _CardSnowPainter extends CustomPainter {
  _CardSnowPainter(this.clock) : super(repaint: clock);

  final Animation<double> clock;

  static final _grains = _makeGrains();

  static List<_FrostGrain> _makeGrains() {
    final r = math.Random(711);
    final grains = <_FrostGrain>[];
    for (var i = 0; i < 98; i++) {
      // Смещаем каждую крупинку внутри своего участка. Плотность меняется
      // вдоль края: более фактурные места чередуются с чистыми просветами.
      final x = (i + r.nextDouble()) / 98;
      final ripple =
          0.49 +
          0.25 * math.sin(x * _turn * 4.6 + 0.8) +
          0.18 * math.sin(x * _turn * 7.3 - 0.9);
      if (r.nextDouble() > ripple) continue;
      final depth = r.nextDouble();
      final crystal = r.nextDouble() < 0.12;
      grains.add((
        x: x,
        y: 2.1 + depth * depth * (5.2 + 3.1 * ripple),
        radius: crystal ? 0.95 : 0.38 + r.nextDouble() * 0.43,
        start: r.nextDouble() * 0.75,
        flight: 0.10 + r.nextDouble() * 0.13,
        sway: 1.5 + r.nextDouble() * 3.5,
        opacity:
            (crystal ? 0.63 : 0.23 + r.nextDouble() * 0.34) *
            (1 - 0.33 * depth),
        crystal: crystal,
      ));
    }
    return grains;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 23.0;
    final span = size.width - 2 * inset;
    if (span < 32 || size.height < 18) return;
    final paint = Paint();
    final progress = clock.value;
    final count = math.min(_grains.length, (span / 3.2).floor());
    for (var i = 0; i < count; i++) {
      // На узкой карточке оставляем меньше крупинок, сохраняя просветы.
      final grain = _grains[i * _grains.length ~/ count];
      final t = (progress - grain.start) / grain.flight;
      if (t <= 0) continue;
      final fall = math.min(t, 1.0);
      final px = inset + grain.x * span;
      final x = fall == 1
          ? px
          : px + math.sin(math.pi * fall) * grain.sway * (i.isEven ? 1 : -1);
      final y = grain.y - (1 - fall) * 13;
      // Снежинка появляется у края, оседает и больше не движется.
      final fadeIn = ((y - 0.6) / 1.8).clamp(0.0, 1.0);
      if (fadeIn == 0) continue;
      paint.color = (grain.crystal ? WinterPalette.snow : WinterPalette.ink)
          .withValues(alpha: grain.opacity * fadeIn);
      if (grain.crystal) {
        final r = grain.radius;
        final diamond = Path()
          ..moveTo(x, y - r * 1.45)
          ..lineTo(x + r, y)
          ..lineTo(x, y + r * 1.45)
          ..lineTo(x - r, y)
          ..close();
        canvas.drawPath(diamond, paint);
      } else {
        canvas.drawCircle(Offset(x, y), grain.radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CardSnowPainter old) => old.clock != clock;
}

class WinterAvatarRing extends StatelessWidget {
  final Widget child;

  const WinterAvatarRing({super.key, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: WinterPalette.ribbon,
    ),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: WinterPalette.night,
        ),
        child: Padding(padding: const EdgeInsets.all(1.5), child: child),
      ),
    ),
  );
}

class _WinterCanvas extends StatefulWidget {
  const _WinterCanvas({this.hero = false});

  final bool hero;

  @override
  State<_WinterCanvas> createState() => _WinterCanvasState();
}

class _WinterCanvasState extends State<_WinterCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  late final AppLifecycleListener _lifecycle;
  bool _isVisible = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(minutes: 1),
    );
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncAnimation());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _isVisible =
        (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.of(context);
    _syncAnimation();
  }

  void _syncAnimation() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final animate =
        _isVisible &&
        !_reduceMotion &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (animate && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!animate && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = _reduceMotion ? const AlwaysStoppedAnimation(0.0) : _clock;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: widget.hero
              ? _TreePainter(clock)
              : _SnowPainter(clock, MediaQuery.viewPaddingOf(context).top),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

const _turn = 2 * math.pi;

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.clock, this.topInset) : super(repaint: clock);

  final Animation<double> clock;
  final double topInset;
  static final _flakes = _makeFlakes();

  static List<({double x, double y, double depth, int speed})> _makeFlakes() {
    final random = math.Random(2026);
    return List.generate(84, (_) {
      final depth = random.nextDouble();
      return (
        x: random.nextDouble(),
        y: random.nextDouble(),
        depth: depth,
        speed: (2 + depth * 5).round(),
      );
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final paint = Paint();
    final flakeCount = (size.width * size.height / 5000).round().clamp(24, 84);
    for (var i = 0; i < flakeCount; i++) {
      final flake = _flakes[i];
      final depth = flake.depth;
      final x =
          flake.x * size.width +
          math.sin(_turn * (t * 4 + flake.y)) * (4 + depth * 15);
      final y = ((flake.y + t * flake.speed) % 1) * (size.height + 16) - 8;
      paint.color = (i.isEven ? WinterPalette.snow : WinterPalette.frost)
          .withValues(alpha: 0.18 + depth * 0.46);
      final radius = 0.65 + depth * 1.65;
      if (i % 8 == 0) {
        _drawFlake(canvas, Offset(x, y), radius + 1.2, paint);
      } else {
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
    }

    final top = topInset + 2;
    double wireAt(double x) =>
        top + 1 + 7 * math.pow(math.sin(x * math.pi * 3), 2).toDouble();
    final wire = Path()..moveTo(0, wireAt(0));
    for (var i = 1; i <= 60; i++) {
      final x = i / 60;
      wire.lineTo(x * size.width, wireAt(x));
    }
    paint
      ..color = WinterPalette.frost.withValues(alpha: 0.26)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawPath(wire, paint);
    paint.style = PaintingStyle.fill;

    const bulbs = [
      WinterPalette.gold,
      WinterPalette.cranberry,
      WinterPalette.pine,
      WinterPalette.frost,
    ];
    final count = (size.width / 45).round().clamp(6, 22);
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) / count;
      final center = Offset(x * size.width, wireAt(x) + 4);
      final color = bulbs[i % bulbs.length];
      final glow = 0.5 + 0.5 * math.sin(_turn * (t * 12 + i * 0.23));
      _drawLight(canvas, center, color, 2.65, glow, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.clock != clock || oldDelegate.topInset != topInset;
}

void _drawFlake(Canvas canvas, Offset center, double radius, Paint paint) {
  paint
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 0.8;
  for (var arm = 0; arm < 3; arm++) {
    final angle = arm * math.pi / 3;
    final delta = Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawLine(center - delta, center + delta, paint);
  }
}

void _drawLight(
  Canvas canvas,
  Offset center,
  Color color,
  double radius,
  double glow,
  Paint paint,
) {
  final halo = radius * (2.25 + glow * 0.6);
  paint.shader = RadialGradient(
    colors: [
      color.withValues(alpha: 0.18 + 0.33 * glow),
      color.withValues(alpha: 0),
    ],
  ).createShader(Rect.fromCircle(center: center, radius: halo));
  canvas.drawCircle(center, halo, paint);
  paint
    ..shader = null
    ..color = color.withValues(alpha: 0.58 + glow * 0.42);
  canvas.drawCircle(center, radius, paint);
}

class _TreePainter extends CustomPainter {
  _TreePainter(this.clock) : super(repaint: clock);

  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final extent = math.min(
      110.0,
      math.min(size.width * 0.34, size.height * 0.72),
    );
    canvas.save();
    canvas.translate(size.width - extent - 7, size.height - extent - 4);
    canvas.scale(extent / 64);
    final tree = Path()
      ..moveTo(32, 6)
      ..lineTo(18, 26)
      ..lineTo(25, 26)
      ..lineTo(14, 42)
      ..lineTo(22, 42)
      ..lineTo(10, 56)
      ..lineTo(54, 56)
      ..lineTo(42, 42)
      ..lineTo(50, 42)
      ..lineTo(39, 26)
      ..lineTo(46, 26)
      ..close();
    paint.color = WinterPalette.snow.withValues(alpha: 0.13);
    canvas.drawPath(tree, paint);
    final phase = _turn * clock.value * 16;
    _drawLight(
      canvas,
      const Offset(32, 7),
      WinterPalette.gold,
      2.8,
      0.5 + 0.5 * math.sin(phase),
      paint,
    );
    _drawLight(
      canvas,
      const Offset(29, 31),
      WinterPalette.cranberry,
      1.6,
      0.5 + 0.5 * math.sin(phase + 2),
      paint,
    );
    _drawLight(
      canvas,
      const Offset(39, 45),
      WinterPalette.frost,
      1.8,
      0.5 + 0.5 * math.sin(phase + 4),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TreePainter oldDelegate) =>
      oldDelegate.clock != clock;
}
