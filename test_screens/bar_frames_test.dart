// Renders frames of the bottom bar while the orb moves between tabs.
// Not part of the normal tests. Run: flutter test test_screens/bar_frames_test.dart --update-goldens
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/obsidian.dart';
import 'package:photosearch/src/shell.dart';

import 'screens_test.dart' show loadFonts;

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => HostState();
}

class HostState extends State<_Host> {
  int index = 0;
  void go(int i) => setState(() => index = i);
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Material(
      color: Obsidian.black,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GlassNavBar(index: index, onTap: go),
      ),
    ),
  );
}

void main() {
  testWidgets('bar frames', (tester) async {
    await tester.runAsync(loadFonts);
    tester.view.physicalSize = const Size(720, 300);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(key: const ValueKey('b'), child: const _Host()),
      ),
    );
    await tester.pumpAndSettle();
    final st = tester.state<HostState>(find.byType(_Host));
    var n = 0;
    Future<void> shot() async {
      await expectLater(find.byKey(const ValueKey('b')), matchesGoldenFile('bar/f${n++}.png'));
    }

    await shot();
    st.go(1);
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(milliseconds: 105));
      await shot();
    }
    await tester.pumpAndSettle();
    st.go(3);
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(milliseconds: 105));
      await shot();
    }
    await tester.pumpAndSettle();
  });
}
