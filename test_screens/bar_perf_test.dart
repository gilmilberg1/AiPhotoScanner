// Cost of one frame of the bottom bar while its orb moves. Not a normal test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/shell.dart';

void main() {
  testWidgets('bar frames cost', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final pos = ValueNotifier<double>(0);
    final anim = _Listen(pos);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            color: Colors.black,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: GlassNavBar(index: 0, onTap: (_) {}, position: anim),
            ),
          ),
        ),
      ),
    );
    final times = <int>[];
    for (var i = 1; i <= 60; i++) {
      pos.value = i / 20;
      final sw = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 16));
      times.add(sw.elapsedMicroseconds);
    }
    times.sort();
    // ignore: avoid_print
    print('BAR avg=${times.reduce((a, b) => a + b) / times.length / 1000}ms p90=${times[54] / 1000}ms');
  });
}

class _Listen extends Animation<double> with AnimationWithParentMixin<double> {
  _Listen(this.v);
  final ValueNotifier<double> v;
  @override
  Animation<double> get parent => const AlwaysStoppedAnimation(0);
  @override
  void addListener(VoidCallback listener) => v.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => v.removeListener(listener);
  @override
  double get value => v.value;
}
