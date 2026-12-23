import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/grid.dart';
import 'package:photosearch/src/model.dart';

void main() {
  testWidgets('long press and drag selects every photo the finger passes', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('photosearch'),
      (call) async => null,
    );
    await tester.binding.setSurfaceSize(const Size(360, 700));
    // The screen's own size too, so that the layout sees an upright phone.
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    model.columns = 3;
    final ids = List<int>.generate(12, (i) => i + 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (context, _) => CustomScrollView(slivers: photoGrid(context, ids)),
            ),
          ),
        ),
      ),
    );
    final tiles = find.byType(PhotoTile);
    final first = tester.getCenter(tiles.at(0));
    final sixth = tester.getCenter(tiles.at(5));
    final g = await tester.startGesture(first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(model.selecting, isTrue);
    expect(model.selected, {1});
    await g.moveTo(Offset.lerp(first, sixth, 0.5)!);
    await tester.pump();
    await g.moveTo(sixth);
    await tester.pump();
    expect(model.selected, {1, 2, 3, 4, 5, 6});
    // Back again unselects what the finger left.
    await g.moveTo(tester.getCenter(tiles.at(2)));
    await tester.pump();
    expect(model.selected, {1, 2, 3});
    await g.up();
    await tester.pump();
    // A tap while selecting toggles.
    await tester.tap(tiles.at(7));
    await tester.pump();
    expect(model.selected, {1, 2, 3, 8});
    model.endSelecting();
    model.columns = null;
  });
}
