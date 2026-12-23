import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/grid.dart';
import 'package:photosearch/src/model.dart';
import 'package:photosearch/src/people.dart';

void main() {
  test('a chosen profile photo replaces the automatic one, and only for that person', () {
    const auto = PeopleSummary(
      [
        PersonInfo(id: 'p1', name: 'הלל', count: 2, cover: FaceRef(1, [0.1, 0.1, 0.2, 0.2]), photos: [1, 2]),
        PersonInfo(id: 'p2', name: 'מיטל', count: 1, cover: FaceRef(3, [0.1, 0.1, 0.2, 0.2]), photos: [3]),
      ],
      [],
      [],
    );
    final s = auto.withCovers({
      'p1': const FaceRef(2, [0.4, 0.4, 0.6, 0.6]),
    });
    expect(s.byId('p1')!.cover.photo, 2);
    expect(s.byId('p2')!.cover.photo, 3);
    expect(s.byId('p1')!.photos, [1, 2]);
  });

  testWidgets('the choice is saved, survives a new read of people, and can go back to automatic', (tester) async {
    final prefs = <String, String>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('photosearch'), (c) async {
      if (c.method == 'getPref') return prefs[c.arguments['key']];
      if (c.method == 'setPref') prefs[c.arguments['key']] = c.arguments['value'];
      if (c.method == 'people') {
        return {
          'people': [
            {
              'id': 'p1',
              'name': 'הלל',
              'count': 2,
              'cover': {
                'photo': 1,
                'box': [0.1, 0.1, 0.2, 0.2],
              },
              'photos': [1, 2],
            },
          ],
        };
      }
      return null;
    });
    model.access = 'all';
    await model.loadPeople();
    expect(model.people.byId('p1')!.cover.photo, 1);
    await model.setCover('p1', const FaceRef(2, [0.4, 0.4, 0.6, 0.6]));
    expect(model.people.byId('p1')!.cover.photo, 2);
    expect((jsonDecode(prefs['people.covers.v1']!) as Map)['p1']['photo'], 2);
    // A rescan reads the people again: the choice stays.
    await model.loadPeople();
    expect(model.people.byId('p1')!.cover.photo, 2);
    await model.setCover('p1', null);
    expect(model.people.byId('p1')!.cover.photo, 1);
    expect(model.hasOwnCover('p1'), isFalse);
  });

  testWidgets('letting go of a long-pressed photo on a drop target hands it over and undoes the choosing', (
    tester,
  ) async {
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
    int? dropped;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Stack(
              children: [
                ListenableBuilder(
                  listenable: model,
                  builder: (context, _) => CustomScrollView(
                    slivers: [
                      const SliverToBoxAdapter(child: SizedBox(height: 200)),
                      ...photoGrid(context, ids),
                    ],
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: DragSelect.dragging,
                  builder: (context, on, _) => Positioned(
                    top: 40,
                    left: 130,
                    child: IgnorePointer(
                      ignoring: !on,
                      child: PhotoDropZone(
                        onDrop: (p) => dropped = p,
                        builder: (context, over) =>
                            SizedBox.square(dimension: 100, child: Text(over ? 'over' : 'zone')),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final tiles = find.byType(PhotoTile);
    final g = await tester.startGesture(tester.getCenter(tiles.at(4)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(DragSelect.dragging.value, isTrue);
    expect(model.selected, {5});
    await g.moveTo(tester.getCenter(tiles.at(1)));
    await tester.pump();
    await g.moveTo(const Offset(180, 90));
    await tester.pump();
    expect(find.text('over'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(dropped, 5);
    expect(model.selecting, isFalse);
    expect(DragSelect.dragging.value, isFalse);
    model.columns = null;
  });
}
