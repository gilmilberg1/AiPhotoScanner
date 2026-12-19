import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/main.dart';
import 'package:photosearch/src/cleanup_logic.dart';
import 'package:photosearch/src/model.dart';

void main() {
  testWidgets('cleanup screen, memories and a time search', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    final calls = <MethodCall>[];
    final kinds = kindPrompts.keys.toList();
    Float32List chances(List<String> top) {
      final out = Float32List(top.length * kinds.length);
      for (var r = 0; r < top.length; r++) {
        for (var k = 0; k < kinds.length; k++) {
          out[r * kinds.length + k] = kinds[k] == top[r] ? 0.9 : 0.01;
        }
      }
      return out;
    }

    final t0 = DateTime(2025, 1, 1).millisecondsSinceEpoch;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('photosearch/scan'),
      (call) async => null,
    );
    const ch = MethodChannel('photosearch');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'access':
          return 'full';
        case 'photos':
          return Int64List.fromList([1, 2, 3, 4, 5]);
        case 'scanState':
          return {'running': false, 'total': 5, 'done': 5, 'indexed': 5, 'location': true};
        case 'memories':
          return Int64List.fromList([4, 5]);
        case 'getPref':
          return (call.arguments as Map)['key'] == 'freed' ? '${5 << 20}' : null;
        case 'analyze':
          return {
            'ids': Int64List.fromList([1, 2, 3, 4, 5]),
            'kinds': kinds,
            'chances': chances(['photo', 'photo', 'photo', 'receipt', 'greeting']),
            'dates': Int64List.fromList([t0, t0 + 1000, t0 - 86400000 * 90, t0, t0]),
            'sizes': Int64List.fromList([3 << 20, 3 << 20, 1 << 20, 2 << 20, 100000]),
            'widths': Int32List.fromList([4000, 4000, 1080, 3000, 800]),
            'heights': Int32List.fromList([3000, 3000, 2400, 4000, 800]),
            'paths': [
              'dcim/camera/',
              'dcim/camera/',
              'pictures/screenshots/',
              'dcim/camera/',
              'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
            ],
            'names': ['a.jpg', 'b.jpg', 'screenshot_1.png', 'c.jpg', 'd.jpg'],
            'stats': Float32List.fromList([
              0.5,
              0.2,
              100,
              0,
              0.5,
              0.2,
              300,
              0,
              0.8,
              0.3,
              900,
              0,
              0.7,
              0.2,
              400,
              0,
              0.6,
              0.2,
              400,
              0,
            ]),
            'places': Float32List(10),
            'pairs': Int32List.fromList([0, 1, 9700]),
            'unscanned': 0,
          };
        case 'delete':
          return {
            'deleted': Int64List.fromList([1]),
            'bytes': 3 << 20,
          };
        case 'searchText':
          return {
            'ids': Int64List.fromList([2]),
            'scores': Float32List.fromList([0.3]),
          };
        case 'translate':
          return 'sea';
        default:
          return null;
      }
    });
    await tester.pumpWidget(const PhotoSearchApp());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('ביום הזה בשנים קודמות'), findsOneWidget);
    expect(find.textContaining('פינית 5.0 MB'), findsOneWidget);

    await tester.tap(find.textContaining('ניקוי הגלריה'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(model.analyzeError, isNull);
    expect(find.textContaining('כפולות ודומות (1)'), findsOneWidget);
    expect(find.text('לשמור'), findsOneWidget);
    // The extra copy, the old screenshot and the greeting are ticked; the receipt is not.
    expect(find.textContaining('מחק 3 תמונות'), findsOneWidget);
    // Keeping the whole group drops it and its ticked copy, and remembers it.
    await tester.tap(find.text('לשמור את כולן'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('מחק 2 תמונות'), findsOneWidget);
    expect(find.text('לשמור'), findsNothing);
    final kept = calls.lastWhere((c) => c.method == 'setPref' && (c.arguments as Map)['key'] == 'kept');
    expect((kept.arguments as Map)['value'], anyOf('1,2', '2,1'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('ביטול'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('מחק 3 תמונות'), findsOneWidget);
    expect(find.text('לשמור'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.textContaining('מחק 3 תמונות'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls.where((c) => c.method == 'delete'), hasLength(1));
    expect(find.textContaining('פינית 3.0 MB'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));

    await tester.tap(find.byType(BackButton));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.enterText(find.byType(TextField), 'ים בקיץ שעבר');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final search = calls.lastWhere((c) => c.method == 'searchText');
    final filter = (search.arguments as Map)['filter'] as Map;
    expect((filter['ranges'] as List).length, 2);
    expect(find.textContaining('קיץ'), findsWidgets);
  });
}
