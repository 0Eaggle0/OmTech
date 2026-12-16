import 'package:campus2_0/widgets/winter_decorations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _cardSize = Size(360, 120);

Widget _card({bool disableAnimations = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: disableAnimations),
  child: Center(
    child: SizedBox.fromSize(size: _cardSize, child: const WinterCardSnow()),
  ),
);

List<Rect> _particles(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byType(WinterCardSnow),
    matching: find.byType(CustomPaint),
  );
  final canvas = TestRecordingCanvas();
  tester.widget<CustomPaint>(finder).painter!.paint(canvas, _cardSize);
  return canvas.invocations.map((record) {
    final args = record.invocation.positionalArguments;
    return switch (record.invocation.memberName) {
      #drawCircle => Rect.fromCircle(
        center: args[0] as Offset,
        radius: args[1] as double,
      ),
      #drawPath => (args[0] as Path).getBounds(),
      _ => throw StateError('Unexpected draw call: $record'),
    };
  }).toList();
}

void main() {
  testWidgets('Иней оседает отдельными крупинками и остаётся на карточке', (
    tester,
  ) async {
    await tester.pumpWidget(_card());
    expect(_particles(tester), isEmpty);
    await tester.pump(const Duration(seconds: 4));
    final falling = _particles(tester);
    expect(falling, isNotEmpty);
    await tester.pump(const Duration(seconds: 4));
    final settled = _particles(tester);
    expect(settled.length, greaterThan(falling.length));
    expect(settled.every((p) => p.width < 3 && p.bottom < 13), isTrue);
    expect(settled.any((p) => p.center.dx < 120), isTrue);
    expect(settled.any((p) => p.center.dx > 120 && p.center.dx < 240), isTrue);
    expect(settled.any((p) => p.center.dx > 240), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(_particles(tester), settled);
  });

  testWidgets('Без анимаций иней сразу виден и не движется', (tester) async {
    await tester.pumpWidget(_card(disableAnimations: true));
    final settled = _particles(tester);
    expect(settled, isNotEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(_particles(tester), settled);
  });
}
