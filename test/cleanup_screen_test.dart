import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/main.dart';
import 'package:photosearch/src/cleanup_logic.dart';
import 'package:photosearch/src/model.dart';
import 'package:photosearch/src/search_tab.dart';
import 'package:photosearch/src/thumbs.dart';

void main() {
  testWidgets('cleanup screen, memories and a time search', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    // The screen's own size too, so that the layout sees an upright phone.
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
          final now = DateTime.now();
          final ago = DateTime(now.year - 1, now.month, now.day, 12).millisecondsSinceEpoch;
          return {
            'ids': Int64List.fromList([1, 2, 3, 4, 5]),
            'dates': Int64List.fromList([now.millisecondsSinceEpoch, now.millisecondsSinceEpoch, 0, ago, ago]),
          };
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
            'faces': Int32List(5),
            'people': ['', '', '', '', ''],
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
    expect(find.textContaining('לפני שנה'), findsOneWidget);

    // A short drag springs back. In Hebrew the next screen lies to the left,
    // so a drag to the right moves to search and one to the left comes back.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.timedDrag(find.byType(Scaffold).first, const Offset(30, 0), const Duration(milliseconds: 400));
    await settle();
    expect(find.byType(SearchTab).hitTestable(), findsNothing);
    await tester.dragFrom(const Offset(120, 600), const Offset(160, 0));
    await settle();
    expect(find.byType(SearchTab).hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(300, 600), const Offset(-160, 0));
    await settle();
    expect(find.byType(SearchTab).hitTestable(), findsNothing);
    expect(find.textContaining('לפני שנה'), findsOneWidget);

    await tester.tap(find.text('ניקוי').hitTestable());
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(model.analyzeError, isNull);
    expect(find.textContaining('5.0 MB'), findsOneWidget);
    await tester.tap(find.text('כפולות ודומות').hitTestable());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    // Each tab has its own marks: here only the extra copy, shown with a delete badge.
    expect(find.textContaining('מחק 1 ·'), findsOneWidget);
    expect(find.byIcon(Icons.delete_rounded), findsOneWidget);
    // Keeping the whole group drops it and its ticked copy, and remembers it.
    await tester.tap(find.text('שמור הכל').hitTestable());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('מחק 1 ·'), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    final kept = calls.lastWhere((c) => c.method == 'setPref' && (c.arguments as Map)['key'] == 'kept');
    expect((kept.arguments as Map)['value'], anyOf('1,2', '2,1'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('ביטול').hitTestable());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('מחק 1 ·'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.text('מחק 1').first);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final firstDelete = calls.where((c) => c.method == 'delete').toList();
    expect(firstDelete, hasLength(1));
    // Only this tab's mark goes, not the screenshot or the greeting marked in other tabs.
    expect(List<int>.from((firstDelete.single.arguments as Map)['ids'] as List), [1]);
    expect(find.textContaining('3.0 MB'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));

    // One by one, on the screenshots tab: swipe the card left to delete it.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.tap(find.text('צילומי מסך').hitTestable());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('אחת-אחת'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('1 מתוך 1'), findsOneWidget);
    expect(find.text('הצעתי למחוק את זו'), findsOneWidget);
    await tester.dragFrom(tester.getCenter(find.byType(Scaffold).last), const Offset(-300, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.textContaining('סימנת 1 למחיקה ו-0 לשמירה'), findsOneWidget);
    // Undo brings the card back; the keep button then keeps it.
    await tester.tap(find.byTooltip('חזרה אחת'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.tap(find.text('לשמור').hitTestable());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.textContaining('סימנת 0 למחיקה ו-1 לשמירה'), findsOneWidget);
    await tester.tap(find.byTooltip('חזרה אחת'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await tester.dragFrom(tester.getCenter(find.byType(Scaffold).last), const Offset(-300, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    final before = calls.where((c) => c.method == 'delete').length;
    await tester.tap(find.text('מחק 1 תמונות').hitTestable());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final del = calls.where((c) => c.method == 'delete').toList();
    expect(del.length, before + 1);
    expect(List<int>.from((del.last.arguments as Map)['ids'] as List).length, 1);
    await tester.pump(const Duration(seconds: 4));

    await tester.tap(find.byType(BackButton));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('חיפוש').hitTestable());
    // The screens slide over; the search screen is in place after the move.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Typing the first letter keeps the field and the keyboard open (1.5.31 lost them).
    await tester.tap(find.byType(TextField).hitTestable());
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'מ');
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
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
    // The search is kept as a recent chip.
    final recent = calls.lastWhere((c) => c.method == 'setPref' && (c.arguments as Map)['key'] == 'recent');
    expect((recent.arguments as Map)['value'], 'ים בקיץ שעבר');
    expect(find.widgetWithText(ActionChip, 'ים בקיץ שעבר'), findsNothing); // hidden while showing results

    // Viewer: a swipe down closes it.
    await tester.tap(find.descendant(of: find.byType(SearchTab), matching: find.byType(PhotoThumb)).last);
    await tester.pump(const Duration(milliseconds: 320)); // Allow the double-tap window to close.
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.textContaining('1 מתוך 1'), findsOneWidget);
    await tester.dragFrom(const Offset(210, 400), const Offset(0, 260));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.textContaining('1 מתוך 1'), findsNothing);
  });
}
