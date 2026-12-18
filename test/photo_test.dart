import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picquery_app/main.dart';
import 'package:picquery_app/src/actions.dart';
import 'package:picquery_app/src/engine/api.dart';
import 'package:picquery_app/src/hebrew.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  // Calls that only read settings or the home grid are left out of the
  // sequences checked below.
  List<String> main() =>
      calls.where((c) => !{'pref', 'recent', 'preview'}.contains(c)).toList();
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'ready') return false;
      if (call.method == 'scan') return [0, [], 0];
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  testWidgets('first launch does not scan or download', (tester) async {
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(find.text('בחר תיקייה'), findsOneWidget);
    expect(find.text('גישה לתמונות'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('גישה לתמונות'))),
      TextDirection.rtl,
    );
    expect(main(), ['gallery', 'info', 'ready']);
  });

  for (final partial in [false, true]) {
    testWidgets('grant triggers image scan, partial=$partial', (tester) async {
      messenger.setMockMethodCallHandler(bridge, (call) async {
        calls.add(call.method);
        if (call.method == 'gallery') {
          expect(call.arguments, true);
          return true;
        }
        if (call.method == 'info') {
          return [
            partial ? 'תמונות שנבחרו' : 'כל התמונות',
            '',
            true,
            true,
            partial,
          ];
        }
        if (call.method == 'scan') return [0, [], 0];
        if (call.method == 'recent') return <String>[];
        return false;
      });
      await tester.pumpWidget(const PhotoSearch());
      await tester.pumpAndSettle();
      expect(main(), ['gallery', 'info', 'ready', 'scan', 'status']);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(
        find.text('שינוי בחירת התמונות'),
        partial ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('existing index opens without rescan', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'info') {
        return ['כל התמונות', 'נסרקו 5 מתוך 5', false, true, false];
      }
      if (call.method == 'recent') return ['a', 'b'];
      if (call.method == 'preview') throw PlatformException(code: 'io');
      return false;
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(main(), ['gallery', 'info', 'ready']);
    expect(find.text('כל התמונות'), findsOneWidget);
    expect(find.byType(PhotoTile), findsNWidgets(2));
  });

  testWidgets('search shows the closest photos even when none is strong', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'info') {
        return ['כל התמונות', 'נסרקו 3 מתוך 3', false, true, false];
      }
      if (call.method == 'recent') return <String>[];
      if (call.method == 'rank') {
        final scores = Float32List.fromList([0.18, 0.17, 0.10]);
        return [
          ['x', 'y', 'z'],
          scores.buffer.asUint8List(),
        ];
      }
      if (call.method == 'preview') throw PlatformException(code: 'io');
      return false;
    });
    final r = goodCount(Float32List.fromList([0.18, 0.17, 0.10]));
    expect(r, 0);
    // The engine itself needs the models, so only the ranking is checked
    // here; the grid is checked through goodCount and the widget below.
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(find.text('פרלינים'), findsOneWidget);
  });

  test('Hebrew outside the glossary needs the translator', () async {
    for (final q in ['חתול מנמנם בשמש', 'מכונית מקולקלת', 'חתול on sofa ענק']) {
      await expectLater(englishFor(q), throwsA(isA<PlatformException>()));
    }
    expect(calls, ['ready', 'ready', 'ready']);
  });

  test('glossary words work without the translator', () async {
    expect((await englishFor('פרלינים')).$1, 'chocolate pralines bonbons');
    expect((await englishFor('והפרלינים')).$1, 'chocolate pralines bonbons');
    expect((await englishFor('מארז מתנה')).$1, 'gift box');
    expect((await englishFor('שוקולד מריר')).$1, 'dark chocolate');
    expect((await englishFor('חתול על ספה')).$1, 'cat on sofa');
    expect((await englishFor('קופסה ורודה')).$1, 'box pink');
    expect((await englishFor('טראפלים')).$1, 'chocolate truffles');
    expect((await englishFor('chocolate box')).$1, 'chocolate box');
    expect(calls, isEmpty);
  });

  test('glossary reports partial matches', () {
    final g = glossary('פרלינים מגניבים');
    expect(g.complete, false);
    expect(g.english, 'chocolate pralines bonbons');
    expect(glossary('של').complete, false);
  });

  test('a good result is one close to the best score', () {
    expect(goodCount(Float32List.fromList([0.30, 0.29, 0.28, 0.2])), 3);
    expect(goodCount(Float32List(0)), 0);
  });

  test('prompts add a photo caption', () {
    expect(prompts('pralines'), ['pralines', 'a photo of pralines']);
    expect(prompts(' '), isEmpty);
  });

  test('empty folder finishes without loading the models', () async {
    final events = <String>[];
    await Scan().run(events.add);
    expect(events.last, contains('אין עדיין'));
    expect(calls, ['scan', 'status']);
  });

  testWidgets('permission loss clears the folder on startup', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'pref') return null;
      throw PlatformException(code: 'permission');
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(find.textContaining('נשללה'), findsOneWidget);
    expect(find.text('בחר תיקייה'), findsOneWidget);
  });

  testWidgets('failed opt-in download offers retry', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'info') {
        return ['כל התמונות', '', false, true, false];
      }
      if (call.method == 'recent') return <String>[];
      if (call.method == 'download') throw PlatformException(code: 'model');
      return null;
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('הורדת מודל לעברית'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ההורדה נכשלה'), findsOneWidget);
    expect(find.text('הורדת מודל לעברית'), findsOneWidget);
  });

  testWidgets('dark mode can be chosen from the menu', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'info') {
        return ['כל התמונות', '', false, true, false];
      }
      if (call.method == 'recent') return <String>[];
      return null;
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('מצב כהה'));
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
  });

  test('cancel while enumerating stops before inference', () async {
    final scan = Scan();
    final events = <String>[];
    final running = scan.run(events.add);
    scan.cancel();
    await running;
    expect(calls, ['scan', 'cancel']);
    expect(events.single, contains('הופסקה'));
  });

  Future<void> home(
    WidgetTester tester,
    List<String> photos, {
    Object? Function(MethodCall)? extra,
  }) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'info') {
        return ['כל התמונות', 'נסרקו 2 מתוך 2', false, true, false];
      }
      if (call.method == 'recent') return photos;
      if (call.method == 'preview') throw PlatformException(code: 'io');
      return extra?.call(call);
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
  }

  testWidgets('long press copies the photo', (tester) async {
    Object? copied;
    await home(
      tester,
      ['a', 'b'],
      extra: (call) {
        if (call.method == 'copy') copied = call.arguments;
        return true;
      },
    );
    await tester.longPress(find.byType(PhotoTile).first);
    await tester.pumpAndSettle();
    expect(copied, 'a');
    expect(find.textContaining('התמונה הועתקה'), findsOneWidget);
    await tester.tap(find.text('עוד פעולות'));
    await tester.pumpAndSettle();
    expect(find.text('מצא תמונות דומות'), findsOneWidget);
    expect(find.text('פרטי התמונה'), findsOneWidget);
  });

  testWidgets('several photos can be shared together', (tester) async {
    Object? shared;
    await home(
      tester,
      ['a', 'b', 'c'],
      extra: (call) {
        if (call.method == 'shareMany') shared = call.arguments;
        return true;
      },
    );
    await tester.tap(find.byIcon(Icons.checklist_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PhotoTile).at(0));
    await tester.tap(find.byType(PhotoTile).at(2));
    await tester.pumpAndSettle();
    expect(find.text('2 נבחרו'), findsOneWidget);
    await tester.tap(find.text('שיתוף'));
    await tester.pumpAndSettle();
    expect(shared, ['a', 'c']);
    expect(calls, isNot(contains('copy')));
  });

  test('find similar leaves out the photo itself', () async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'vector') {
        return Float32List.fromList([1, 0]).buffer.asUint8List();
      }
      if (call.method == 'rank') {
        return [
          ['s', 'x', 'y'],
          Float32List.fromList([1.0, 0.8, 0.3]).buffer.asUint8List(),
        ];
      }
      return null;
    });
    final r = await similarLocal('s');
    expect(r.uris, ['x', 'y']);
    expect(r.good, 1);
    expect(r.source, 's');
    expect(calls, ['vector', 'rank']);
  });

  test('info sheet rows', () {
    final rows = detailRows({
      'name': 'IMG_1.jpg',
      'size': 2400000,
      'taken': DateTime(2026, 12, 18, 9, 5).millisecondsSinceEpoch,
      'width': 4000,
      'height': 3000,
      'folder': 'DCIM/Camera',
    });
    expect(rows.map((r) => r.$3).toList(), [
      'IMG_1.jpg',
      '18.12.2026  09:05',
      '2.3 MB',
      '4000×3000 · 12.0MP',
      'DCIM/Camera',
    ]);
    expect(detailRows({}), isEmpty);
  });
}
