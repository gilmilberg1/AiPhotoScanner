import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/viewer.dart';

double scaleNow(WidgetTester tester) =>
    tester.widget<Transform>(find.byKey(const ValueKey('zoom-2'))).transform.storage[0];

/// Two fingers, [from] apart, spread (or squeezed) to [to] apart, around the
/// middle of the screen, sideways like a real pinch.
Future<void> pinch(WidgetTester tester, double from, double to, {int steps = 12}) async {
  final c = tester.getCenter(find.byKey(const ValueKey('zoom-2')));
  final a = await tester.startGesture(c - Offset(from / 2, 0), pointer: 1);
  await tester.pump(const Duration(milliseconds: 16));
  final b = await tester.startGesture(c + Offset(from / 2, 0), pointer: 2);
  await tester.pump(const Duration(milliseconds: 16));
  for (var i = 1; i <= steps; i++) {
    final d = from + (to - from) * i / steps;
    await a.moveTo(c - Offset(d / 2, 0));
    await b.moveTo(c + Offset(d / 2, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pump(const Duration(milliseconds: 400));
}

// A real 4x3 PNG, so the photo has a size.
final png = Uint8List.fromList(const [
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  4,
  0,
  0,
  0,
  3,
  8,
  2,
  0,
  0,
  0,
  59,
  150,
  57,
  145,
  0,
  0,
  0,
  16,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  248,
  207,
  192,
  0,
  71,
  12,
  56,
  57,
  0,
  245,
  49,
  11,
  245,
  53,
  123,
  251,
  130,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
]);

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('photosearch'),
      (call) async => call.method == 'image' || call.method == 'thumb' ? png : null,
    );
  });

  testWidgets('pinch out enlarges the open photo, pinch in shrinks it back', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Viewer(ids: [1, 2, 3], index: 1)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(scaleNow(tester), closeTo(1, .01));
    await pinch(tester, 80, 260);
    final big = scaleNow(tester);
    expect(big, greaterThan(1.8), reason: 'pinch out should zoom in');
    await pinch(tester, 260, 80);
    expect(scaleNow(tester), lessThan(big * .7), reason: 'pinch in should zoom back out');
  });

  for (final (name, still, from, to, wobble) in [
    ('one finger sideways', const Offset(120, 400), const Offset(200, 400), const Offset(330, 400), Offset.zero),
    ('one finger up', const Offset(180, 480), const Offset(180, 400), const Offset(180, 220), Offset.zero),
    ('wobble first', const Offset(120, 420), const Offset(220, 380), const Offset(340, 300), const Offset(24, 0)),
  ]) {
    testWidgets('pinch: $name', (tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: Viewer(ids: [1, 2, 3], index: 1)));
      await tester.pump(const Duration(milliseconds: 300));
      await onesided(tester, still, from, to, wobble: wobble);
      expect(scaleNow(tester), greaterThan(1.3), reason: name);
    });
  }

  testWidgets('one finger still swipes between photos, and zoomed it moves the photo', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Viewer(ids: [1, 2, 3], index: 1)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.timedDrag(
      find.byKey(const ValueKey('zoom-2')),
      const Offset(-220, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zoom-3')), findsOneWidget);
    await tester.timedDrag(
      find.byKey(const ValueKey('zoom-3')),
      const Offset(220, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('zoom-2')), findsOneWidget);
    await pinch(tester, 80, 260);
    final before = tester.widget<Transform>(find.byKey(const ValueKey('zoom-2'))).transform.getTranslation();
    await tester.timedDrag(
      find.byKey(const ValueKey('zoom-2')),
      const Offset(-120, -80),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    final after = tester.widget<Transform>(find.byKey(const ValueKey('zoom-2'))).transform.getTranslation();
    expect(after.x, lessThan(before.x - 40), reason: 'a zoomed photo moves with one finger');
    expect(find.byKey(const ValueKey('zoom-2')), findsOneWidget, reason: 'and the page stays');
  });

  testWidgets('pinching in past full size closes the photo, a little less springs back', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const Viewer(ids: [1, 2, 3], index: 1)),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await pinch(tester, 260, 220);
    await tester.pumpAndSettle();
    expect(find.byType(Viewer), findsOneWidget, reason: 'a small pinch in springs back');
    expect(scaleNow(tester), closeTo(1, .01));
    await pinch(tester, 260, 120);
    await tester.pumpAndSettle();
    expect(find.byType(Viewer), findsNothing, reason: 'pinched small and let go closes the photo');
  });
}

/// Like a thumb and finger: one finger stays, the other moves, sideways or
/// up and down, with a little wobble first, as real fingers do.
Future<void> onesided(WidgetTester tester, Offset still, Offset from, Offset to, {Offset wobble = Offset.zero}) async {
  final a = await tester.startGesture(still, pointer: 11);
  await tester.pump(const Duration(milliseconds: 16));
  if (wobble != Offset.zero) {
    for (var i = 1; i <= 4; i++) {
      await a.moveTo(still + wobble * (i / 4));
      await tester.pump(const Duration(milliseconds: 16));
    }
  }
  final b = await tester.startGesture(from, pointer: 12);
  await tester.pump(const Duration(milliseconds: 16));
  for (var i = 1; i <= 12; i++) {
    await b.moveTo(Offset.lerp(from, to, i / 12)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pump(const Duration(milliseconds: 400));
}
