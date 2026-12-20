// Renders the main screens with made-up pictures, to look at the design.
// Not part of the normal tests. Run:
//   python3 tool/screen_images.py build/screen_images
//   flutter test test_screens --update-goldens
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/main.dart';
import 'package:photosearch/src/cleanup_logic.dart';
import 'package:photosearch/src/thumbs.dart';

const dir = 'build/screen_images';
Uint8List pic(String name) => File('$dir/$name.jpg').readAsBytesSync();

Future<void> loadFonts() async {
  final heebo = FontLoader('Heebo');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    heebo.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Heebo-$w.ttf').readAsBytesSync())));
  }
  await heebo.load();
  final flutterRoot = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytesSync(),
        ),
      ),
    );
  await icons.load();
}

Map face(int photo) => {
  'photo': photo,
  'box': [0.27, 0.15, 0.73, 0.75],
};

void main() {
  testWidgets('light', (tester) => run(tester, '', Brightness.light));
  testWidgets('dark', (tester) => run(tester, 'dark-', Brightness.dark));
}

Future<void> run(WidgetTester tester, String prefix, Brightness brightness, {bool short = false}) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.runAsync(loadFonts);
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final kinds = kindPrompts.keys.toList();
  const n = 30;
  String top(int id) => switch (id) {
    >= 20 && <= 22 => 'screenshot',
    23 || 24 => 'receipt',
    25 || 26 => 'greeting',
    27 => 'blurry',
    28 => 'dark',
    _ => 'photo',
  };
  final chances = Float32List(n * kinds.length);
  for (var r = 0; r < n; r++) {
    for (var k = 0; k < kinds.length; k++) {
      chances[r * kinds.length + k] = kinds[k] == top(r + 1) ? 0.9 : 0.01;
    }
  }
  final now = DateTime.now();
  final dates = [for (var i = 1; i <= n; i++) now.subtract(Duration(days: (i ~/ 4) * 3, hours: i)).millisecondsSinceEpoch];
  final ids = [for (var i = 1; i <= n; i++) i];
  String path(int id) => switch (id) {
    >= 20 && <= 22 => 'pictures/screenshots/',
    25 || 26 || 13 => 'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
    _ => 'dcim/camera/',
  };
  final stats = Float32List(n * 4);
  for (var r = 0; r < n; r++) {
    stats.setAll(r * 4, [0.5, 0.25, 400, 0.05]);
  }
  stats.setAll(26 * 4, [0.5, 0.2, 20, 0.05]); // 27 blurry
  stats.setAll(27 * 4, [0.04, 0.05, 30, 0.95]); // 28 dark
  String person(int id) => id >= 11 && id <= 13
      ? 'p1'
      : id >= 14 && id <= 16
      ? 'p2'
      : '';

  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('photosearch/scan'),
    (call) async => null,
  );
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('photosearch'), (call) async {
    final a = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'access':
        return 'full';
      case 'photos':
        return {'ids': Int64List.fromList(ids), 'dates': Int64List.fromList(dates)};
      case 'thumb':
      case 'image':
        return pic('${a['id']}');
      case 'faceCrop':
        return pic('f${a['id']}');
      case 'scanState':
        return {
          'running': false,
          'total': n,
          'done': n,
          'indexed': n,
          'location': true,
          'facesTotal': n,
          'facesDone': n,
        };
      case 'memories':
        return Int64List.fromList([5, 1, 3]);
      case 'getPref':
        return switch (a['key']) {
          'freed' => '${120 << 20}',
          'recent' => 'ים\nעוגה\nנועה בים',
          'theme' => brightness == Brightness.light ? 'light' : 'dark',
          _ => null,
        };
      case 'people':
        return {
          'people': [
            {
              'id': 'p1',
              'name': 'נועה',
              'count': 3,
              'cover': face(11),
              'photos': [11, 12, 13],
            },
            {
              'id': 'p2',
              'name': 'איתי',
              'count': 3,
              'cover': face(14),
              'photos': [14, 15, 16],
            },
          ],
          'groups': [
            {
              'id': 'c:17',
              'name': '',
              'count': 3,
              'cover': face(17),
              'photos': [17, 18, 19],
            },
          ],
          'questions': [
            {'group': 'c:17', 'person': 'p1', 'a': face(17), 'b': face(11)},
          ],
        };
      case 'analyze':
        return {
          'ids': Int64List.fromList(ids),
          'kinds': kinds,
          'chances': chances,
          'dates': Int64List.fromList(dates),
          'sizes': Int64List.fromList([for (var i = 1; i <= n; i++) (2 << 20) + i * 90000]),
          'widths': Int32List.fromList([for (var i = 1; i <= n; i++) i >= 20 && i <= 22 ? 1080 : 4000]),
          'heights': Int32List.fromList([for (var i = 1; i <= n; i++) i >= 20 && i <= 22 ? 2400 : 3000]),
          'paths': [for (final id in ids) path(id)],
          'names': [for (final id in ids) id >= 20 && id <= 22 ? 'screenshot_$id.png' : 'img_$id.jpg'],
          'stats': stats,
          'places': Float32List(n * 2),
          'pairs': Int32List.fromList([0, 28, 9800, 4, 29, 9700, 0, 1, 9300, 10, 11, 9700]),
          'unscanned': 0,
          'faces': Int32List.fromList([for (final id in ids) id >= 11 && id <= 19 ? 1 : 0]),
          'people': [for (final id in ids) person(id)],
        };
      case 'searchText':
        return {
          'ids': Int64List.fromList([1, 2, 10, 29, 3]),
          'scores': Float32List.fromList([0.31, 0.30, 0.29, 0.28, 0.2]),
            'strong': 4,
        };
      case 'translate':
        return 'sea';
      case 'version':
        return '1.2.0';
      default:
        return null;
    }
  });

  Future<void> settle([int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(String name) async {
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$prefix$name.png'));
  }

  await tester.pumpWidget(const PhotoSearchApp());
  await shot('01-photos');
  await tester.longPress(find.byType(PhotoThumb).at(2));
  await tester.tap(find.byType(PhotoThumb).at(3));
  await shot('02-select');
  await tester.tap(find.byTooltip('סיום'));
  await settle(3);

  await tester.tap(find.text('ניקוי'));
  await shot('03-cleanup');
  if (short) return;
  await tester.tap(find.text('כפולות ודומות'));
  await shot('04-cleanup-dups');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);
  await tester.tap(find.text('צילומי מסך').last);
  await shot('05-cleanup-screens');
  await tester.tap(find.byTooltip('אחת-אחת').first);
  await shot('06-cards');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);

  await tester.tap(find.text('אנשים').last);
  await shot('07-people');
  await tester.tap(find.text('נועה').last);
  await shot('08-person');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);

  await tester.tap(find.text('חיפוש'));
  await shot('09-search');
  await tester.tap(find.byType(TextField));
  await tester.enterText(find.byType(TextField), 'נ');
  await shot('10-suggest');
  await tester.enterText(find.byType(TextField), 'ים');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await shot('10-results');
  await tester.tap(find.byType(PhotoThumb).at(1));
  await shot('11-viewer');
}
