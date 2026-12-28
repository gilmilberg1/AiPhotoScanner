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
import 'package:photosearch/src/family.dart';
import 'package:photosearch/src/nasi.dart';
import 'package:photosearch/src/family_map.dart';
import 'package:photosearch/src/album.dart';
import 'package:photosearch/src/grid.dart';
import 'package:photosearch/src/people_page.dart';
import 'package:photosearch/src/search_tab.dart';
import 'package:photosearch/src/shell.dart';
import 'package:photosearch/src/thumbs.dart';

final dir = Platform.environment['SCREEN_IMAGES'] ?? 'build/screen_images';
final mockup = Platform.environment['MOCKUP_NAMES'] == '1';
final landscape = Platform.environment['LANDSCAPE'] == '1';
Uint8List pic(String name) => File('$dir/$name.jpg').readAsBytesSync();

Future<void> loadFonts() async {
  final heebo = FontLoader('Heebo');
  for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
    heebo.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Heebo-$w.ttf').readAsBytesSync())));
  }
  await heebo.load();
  final hand = FontLoader('Hand')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/GveretLevin-Regular.ttf').readAsBytesSync())));
  await hand.load();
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
  testWidgets('screens', (tester) => run(tester, landscape ? 'land/' : '', Brightness.dark));
}

Future<void> run(WidgetTester tester, String prefix, Brightness brightness, {bool short = false}) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.runAsync(loadFonts);
  // For comparing with gil's design: the design's screen is 360 by 816.
  tester.view.physicalSize = landscape
      ? const Size(1600, 720)
      : mockup
      ? const Size(720, 1632)
      : const Size(720, 1600);
  tester.view.devicePixelRatio = 2;
  // On its side the phone keeps a slimmer status bar on top.
  tester.view.padding = landscape ? const FakeViewPadding(top: 48) : const FakeViewPadding(top: 80);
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
  // 1-12 in the last weeks, then a year, two and three years back.
  int dateOf(int i) {
    // How photos copied from another phone looked before the date fix: all on the day of the copy.
    if (Platform.environment['COPY_DAY'] == '1') return now.subtract(Duration(minutes: i)).millisecondsSinceEpoch;
    // Keep the reference collage at three photos then four, even near midnight.
    if (mockup && i <= 7) {
      final day = now.subtract(Duration(days: i <= 3 ? 0 : 3));
      return DateTime(day.year, day.month, day.day, 20 - i, 12).millisecondsSinceEpoch;
    }
    if (i <= 12) return now.subtract(Duration(days: (i ~/ 4) * 3, hours: i)).millisecondsSinceEpoch;
    final back = i <= 18 ? 1 : (i <= 24 ? 2 : 3);
    final spreadDays = i <= 18 ? (i - 13) ~/ 2 : (i <= 24 ? (i - 19) * 20 : (i - 25) ~/ 3);
    return DateTime(
      now.year - back,
      now.month,
      now.day,
      18 - (i % 6),
    ).subtract(Duration(days: spreadDays)).millisecondsSinceEpoch;
  }

  final dates = [for (var i = 1; i <= n; i++) dateOf(i)];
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
  final asked = <String, int>{};
  final exported = <Uint8List>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('photosearch'), (call) async {
    final a = call.arguments is Map ? call.arguments as Map : const {};
    final what = call.method == 'thumb' || call.method == 'image'
        ? '${call.method}:${a['size'] ?? a['max']}'
        : call.method;
    asked[what] = (asked[what] ?? 0) + 1;
    switch (call.method) {
      case 'delete':
        return {'deleted': <int>[], 'bytes': 0}; // Android prompt cancelled.
      case 'access':
        return 'full';
      case 'photos':
        return {'ids': Int64List.fromList(ids), 'dates': Int64List.fromList(dates)};
      case 'thumb':
      case 'image':
      case 'videoFrame':
        final id = a['id'] as int;
        return pic('${id > 30 ? id - 22 : id}');
      case 'videos':
        return {
          'ids': Int64List.fromList([31, 32]),
          'dates': Int64List.fromList([dateOf(2) - 1000, dateOf(9) - 1000]),
          'durations': Int64List.fromList([42000, 95000]),
          'access': true,
        };
      case 'faceCrop':
        return pic('${a['id']}');
      case 'backupSave':
        return {'people': 12, 'photos': 40, 'fixes': 3};
      case 'backupRestore':
        return {'peopleAdded': 9, 'peopleJoined': 3, 'ties': 14, 'fixes': 3, 'favorites': 6, 'photos': 40, 'found': 37};
      case 'saveAndShareImage':
        exported.add(a['png'] as Uint8List);
        return true;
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
        return Int64List.fromList([13, 14, 15, 16, 17, 18, 29, 30]);
      case 'getPref':
        return switch (a['key']) {
          nasiKey when mockup => 'demo7',
          Family.key when mockup =>
            const Family(me: 'demo1')
                .edit('demo4', 'demo1', Kin.parent)
                .edit('demo1', 'demo3', Kin.partner)
                .edit('demo1', 'p1', Kin.parent)
                .edit('demo3', 'p1', Kin.parent)
                .edit('p1', 'p2', Kin.sibling)
                .edit('demo1', 'p2', Kin.parent)
                .edit('demo3', 'p2', Kin.parent)
                .edit('demo4', 'demo6', Kin.parent)
                .edit('demo4', 'demo9', Kin.parent)
                .edit('demo6', 'demo8', Kin.parent)
                .encode(),
          'freed' => '${120 << 20}',
          'recent' => mockup ? 'ים\nעוגה\nנועה בקיץ\nטיול משפחתי' : 'ים\nעוגה\nנועה בים',
          'theme' => brightness == Brightness.light ? 'light' : 'dark',
          _ => null,
        };
      case 'people':
        return {
          'people': [
            {
              'id': 'p1',
              'name': mockup ? 'הלל יהונתן' : 'נועה',
              'count': mockup ? 248 : 4,
              'cover': face(11),
              'photos': [11, 12, 13, 19],
            },
            {
              'id': 'p2',
              'name': mockup ? 'נועם ישי' : 'איתי',
              'count': mockup ? 243 : 3,
              'cover': face(14),
              'photos': [14, 15, 16],
            },
            if (mockup)
              for (final (id, name, n) in [
                (6, 'שיינא חיה', 192),
                (1, 'מיטל', 114),
                (4, 'אמא', 86),
                (7, 'דוגמה', 5),
                (3, 'יעל', 15),
                (8, 'מאור', 40),
                (9, 'זיו', 30),
                // Named, but not family: a friend and a neighbour.
                (2, 'רוני', 12),
                (5, 'השכן', 9),
              ])
                {
                  'id': 'demo$id',
                  'name': name,
                  'count': n,
                  'cover': face(id),
                  'photos': [id, 12],
                },
          ],
          'groups': [
            if (mockup)
              for (final id in [5, 2])
                {
                  'id': 'pending$id',
                  'name': '',
                  'count': 1,
                  'cover': face(id),
                  'photos': [id],
                },
            {
              'id': 'c:17',
              'name': '',
              'count': 3,
              'cover': face(17),
              'photos': [17, 18],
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
      case 'learning':
        return {
          'fixes': [
            {'photo': 23, 'query': 'קלפים', 'label': 'תעודת שוטר', 'time': 0},
            {'photo': 24, 'query': 'קלפים', 'label': 'תעודת זהות', 'time': 0},
            {'photo': 21, 'query': 'קלפים', 'label': '', 'time': 0},
          ],
          'needed': 30,
          'perLabel': 5,
          'hasLayer': false,
          'layerOn': true,
          'trainedAt': 0,
          'trainedOn': 0,
          'lastResult': '',
        };
      case 'personFaces':
        final ps = a['id'] == 'p1' ? [11, 12, 13, 19] : (a['id'] == 'p2' ? [14, 15, 16] : [17, 18]);
        return [
          for (final p in ps) {...face(p), 'q': 1.0 + p / 100, 'px': 200.0},
        ];
      case 'assignPerson':
        return 1;
      case 'photoFaces':
        return [
          {
            'box': [0.27, 0.15, 0.73, 0.75],
            'id': 'p1',
            'name': 'נועה',
            'good': true,
          },
          {
            'box': [0.1, 0.1, 0.3, 0.4],
            'id': 'p2',
            'name': 'איתי',
            'good': true,
          },
        ];
      case 'places':
        final list = (a['ids'] as List).cast<int>();
        return Float32List.fromList([
          for (final id in list) ...(id.isEven ? [32.08, 34.78] : (id % 3 == 0 ? [31.77, 35.21] : [32.79, 34.99])),
        ]);
      case 'kinds':
        final list = (a['ids'] as List).cast<int>();
        return Int32List.fromList([
          for (final id in list) (id >= 20 && id <= 22 ? 1 : 0) | (id == 25 || id == 26 || id == 13 ? 2 : 0),
        ]);
      case 'similar':
        return {
          'ids': Int64List.fromList([2, 4, 6, 7, 8, 9]),
          'scores': Float32List.fromList([0.9, 0.8, 0.7, 0.6, 0.5, 0.4]),
        };
      case 'searchText':
        return {
          'ids': Int64List.fromList([1, 31, 2, 10, 14, 15, 19, 20, 29, 3, 5]),
          'scores': Float32List.fromList([0.31, 0.305, 0.30, 0.29, 0.288, 0.285, 0.282, 0.28, 0.27, 0.2, 0.19]),
          'videos': Int64List.fromList([31]),
          'videoMs': Int64List.fromList([18000]),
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

  // On its side less fits on a screen: scroll until [f] shows.
  Future<void> reveal(Finder f) async {
    for (var i = 0; i < 8 && landscape && f.hitTestable().evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(400, 220), const Offset(0, -120));
      await settle(2);
    }
  }

  Future<void> shot(String name) async {
    await settle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$prefix$name.png'));
  }

  await tester.pumpWidget(const PhotoSearchApp());
  await shot('01-photos');
  if (Platform.environment['COPY_DAY'] == '1') return;
  if (Platform.environment['COUNT_CALLS'] == '1') {
    // What the first photos screen asks the phone for.
    // ignore: avoid_print
    print(
      'CALLS ${asked.entries.where((e) => e.key.startsWith('thumb') || e.key.startsWith('image') || e.key == 'faceCrop' || e.key == 'videoFrame').map((e) => '${e.key}=${e.value}').join(' ')}',
    );
    return;
  }
  if (Platform.environment['TAB_FRAMES'] == '1') {
    // Frames of the move from photos to search, every 60 ms.
    await tester.tap(
      find.descendant(of: find.byType(landscape ? GlassNavRail : GlassNavBar), matching: find.text('חיפוש')),
    );
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/frames/f$i.png'));
    }
    await shot('frames/settled');
    return;
  }
  if (mockup && !landscape) {
    final bar = find.byType(landscape ? GlassNavRail : GlassNavBar);
    final centers = [
      for (final tab in ['תמונות', 'חיפוש', 'אנשים', 'ניקוי'])
        tester.getCenter(find.descendant(of: bar, matching: find.text(tab))).dx,
    ];
    for (var i = 1; i < centers.length; i++) {
      expect(centers[i], lessThan(centers[i - 1]));
    }
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.padding = const FakeViewPadding(top: 56, bottom: 48);
    await shot('01-photos-720x1600');
    tester.view.physicalSize = const Size(720, 1632);
    tester.view.padding = const FakeViewPadding(top: 80);
    await settle(2);
  }
  await tester.longPress(
    find.descendant(of: find.byType(landscape ? GlassNavRail : GlassNavBar), matching: find.text('תמונות')),
  );
  await shot('01-shortcuts');
  Navigator.of(tester.element(find.text('האלבומים שלי').hitTestable().first)).pop();
  await settle(6);
  // Long press and drag: selection.
  final g = await tester.startGesture(tester.getCenter(find.byType(PhotoTile).at(0)));
  await tester.pump(const Duration(milliseconds: 600));
  await g.moveTo(tester.getCenter(find.byType(PhotoTile).at(2)));
  await tester.pump();
  await g.up();
  await shot('02-select');
  expect(find.text('מחיקה').hitTestable(), findsOneWidget);
  await tester.tap(find.text('מחיקה').hitTestable());
  await settle(3);
  expect(asked['delete'], 1);
  expect(find.text('מחיקה').hitTestable(), findsOneWidget);
  await tester.tap(find.byTooltip('הוספה למועדפים').hitTestable().first);
  await settle(4);
  await tester.tap(find.byTooltip('הסרה מהמועדפים').hitTestable().first);
  await settle(4);
  await tester.tap(find.text('בחר הכל').hitTestable().first);
  await settle(4);
  await tester.tap(find.text('בטל הכל').hitTestable().first);
  await settle(4);
  // A memory card plays as a story.
  await tester.tap(find.textContaining('לפני שנה').hitTestable().first);
  await settle(6);
  await shot('03-story');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(6);
  // Years and months.
  await tester.tap(find.text('שנים').hitTestable().first);
  await shot('04-years');
  await tester.tap(find.text('החודש').hitTestable().first);
  await shot('05-months');
  await tester.tap(find.text('היום').hitTestable().first);
  await settle(4);

  await tester.tap(find.text('ניקוי').hitTestable().first);
  expect(find.textContaining('עוד סבב'), findsNothing);
  await shot('06-cleanup');
  if (short) return;
  await tester.tap(find.text('כפולות ודומות').hitTestable().first);
  await shot('08-cleanup-dups');
  if (landscape) {
    // On its side the groups are below the first screen.
    for (var i = 0; i < 6 && find.byTooltip('השוואה בהגדלה').hitTestable().evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(400, 200), const Offset(0, -150));
      await settle(2);
    }
    await shot('08-cleanup-dups-groups');
  }
  await tester.tap(find.byTooltip('השוואה בהגדלה').hitTestable().first);
  await shot('08-compare');
  Navigator.of(tester.element(find.text('השוואה').hitTestable().first)).pop();
  await settle(6);
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);

  await tester.tap(find.text('אנשים').hitTestable().last);
  await shot('09-people');
  if (!mockup) {
    await tester.tap(find.byTooltip('פעולות עבור נועה').hitTestable().first);
    await shot('09-menu');
    Navigator.of(tester.element(find.text('בחירה מרובה').hitTestable().first)).pop();
    await settle(6);
    await tester.longPress(find.text('נועה').hitTestable().first);
    await settle(6);
    await tester.tap(find.text('איתי').hitTestable().first);
    await shot('09-selection');
    expect(find.text('אין תמונות מתאימות').hitTestable(), findsOneWidget);
    await shot('09-shared');
    await tester.tap(find.text('לפחות אחד').hitTestable().first);
    await settle(6);
    await tester.tap(find.text('7 תמונות').hitTestable().first);
    await settle(8);
    expect(tester.widget<AlbumPage>(find.byType(AlbumPage)).ids.length, 7);
    Navigator.of(tester.element(find.byType(AlbumPage))).pop();
    await settle(8);
    await tester.tap(find.byTooltip('ביטול בחירה').hitTestable().first);
    await settle(6);
    await tester.tap(find.textContaining('בדיקת הצעות').hitTestable().first);
    await shot('09-review');
    await tester.tap(find.text('סגירת הבדיקה').hitTestable().first);
    await settle(6);
    // Hide a person from the list, then undo: hide must hide, undo must bring back.
    await tester.longPress(find.text('נועה').hitTestable().first);
    await settle(6);
    await tester.tap(find.byTooltip('הסתרה מהרשימה').hitTestable().first);
    await settle(3);
    expect(find.text('נועה').hitTestable(), findsNothing);
    expect(find.text('האנשים הוסתרו'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    await shot('09-hidden-undo');
    await tester.tap(find.text('ביטול').hitTestable().last);
    await settle(6);
    expect(find.text('נועה').hitTestable(), findsWidgets);
  }
  if (mockup) {
    await tester.tap(find.text('משפחה').hitTestable().first);
    await shot('09-family');
    {
      // The tree as one picture, as it is shown (folded here).
      await tester.tap(find.byTooltip('שמירה כתמונה').hitTestable().first);
      for (var i = 0; i < 40 && exported.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      }
      expect(exported, isNotEmpty);
      await tester.runAsync(() => File('test_screens/out/${prefix}09-family-export.png').writeAsBytes(exported.last));
      await settle(4);
    }
    {
      final graph = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is FamilyThreads);
      final folded = (tester.widget<CustomPaint>(graph).painter as FamilyThreads).map;
      expect(folded.points.keys, unorderedEquals(['demo1', 'demo3', 'p1', 'p2']));
    }
    await tester.tap(find.text('כולם').hitTestable().first);
    await settle(8);
    await shot('09-family-cousin');
    if (!landscape) {
      // The bottom of the whole tree: where people with no tie used to sit.
      await tester.timedDragFrom(const Offset(40, 380), const Offset(0, -300), const Duration(milliseconds: 600));
      await settle(6);
      await shot('09-family-bottom');
      await tester.tap(find.byTooltip('מרכוז').first);
      await settle(6);
    }
    {
      final before = exported.length;
      await tester.tap(find.byTooltip('שמירה כתמונה').hitTestable().first);
      for (var i = 0; i < 40 && exported.length == before; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      }
      await tester.runAsync(
        () => File('test_screens/out/${prefix}09-family-export-all.png').writeAsBytes(exported.last),
      );
      await settle(4);
    }
    // The tree's drags are checked upright; on its side only its look.
    if (!landscape) {
      {
        // Hold a child and drag it sideways: the row keeps the new order.
        final graph = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is FamilyThreads);
        FamilyMap map() => (tester.widget<CustomPaint>(graph).painter as FamilyThreads).map;
        final kid = tester.getCenter(find.text('נועם ישי').hitTestable().first) - const Offset(0, 40);
        final other = tester.getCenter(find.text('הלל יהונתן').hitTestable().first) - const Offset(0, 40);
        expect(map().points['p2']!.dx, greaterThan(map().points['p1']!.dx));
        final g = await tester.startGesture(kid);
        await tester.pump(const Duration(milliseconds: 700));
        for (int i = 1; i <= 10; i++) {
          await g.moveTo(Offset.lerp(kid, other - const Offset(40, 0), i / 10)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await g.up();
        await settle(8);
        expect(map().points['p2']!.dx, lessThan(map().points['p1']!.dx));
        expect(map().points['demo8']!.dx, lessThan(map().points['p2']!.dx));
        await shot('09-family-dragged');
        // Dragging a parent sideways moves the whole household along.
        final parent = tester.getCenter(find.text('שיינא חיה').hitTestable().first) - const Offset(0, 40);
        final far = tester.getCenter(find.text('זיו').hitTestable().first) - const Offset(0, 40);
        final h = await tester.startGesture(parent);
        await tester.pump(const Duration(milliseconds: 700));
        for (int i = 1; i <= 10; i++) {
          await h.moveTo(Offset.lerp(parent, far + const Offset(40, 0), i / 10)!);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await shot('09-family-household-drag');
        await h.up();
        await settle(8);
        expect(map().points['demo6']!.dx, greaterThan(map().points['demo9']!.dx));
        expect(map().points['demo8']!.dx, greaterThan(map().points['p1']!.dx));
        await shot('09-family-household');
        // Every relation of a person, each one tap from being undone.
        await tester.longPress(find.text('זיו').hitTestable().first);
        await settle(6);
        await tester.tap(find.text('הקשרים של זיו').hitTestable().first);
        await settle(6);
        await shot('09-family-ties');
        Navigator.of(tester.element(find.text('הקשרים של זיו').last)).pop();
        await settle(6);
      }
      await tester.tap(find.text('קיפול').hitTestable().first);
      await settle(8);
      await tester.tap(find.byKey(const ValueKey('nasi-wave')));
      await tester.pump();
      await shot('09-nasi-wave');
      await tester.pump(const Duration(milliseconds: 3800));
      final graph = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is FamilyThreads);
      FamilyMap currentMap() => (tester.widget<CustomPaint>(graph).painter as FamilyThreads).map;
      final overview = currentMap().points.keys.toSet();
      expect(overview, unorderedEquals(['demo1', 'demo3', 'p1', 'p2']));
      await tester.tap(find.text('מיטל').hitTestable().first);
      await shot('09-self-focus');
      expect(currentMap().points.keys, unorderedEquals(['demo1', 'demo3', 'p1', 'p2']));
      expect(find.text('חזרה לעץ'), findsOneWidget);
      await tester.tap(find.text('מיטל').hitTestable().first);
      await settle(6);
      expect(currentMap().points.keys, unorderedEquals(overview));
      await tester.tap(find.text('יעל').hitTestable().first);
      await settle(6);
      expect(currentMap().root, 'demo3');
      await tester.tap(find.text('מיטל').hitTestable().first);
      await settle(6);
      expect(currentMap().root, 'demo1');
      expect(currentMap().points.keys, unorderedEquals(['demo1', 'demo3', 'p1', 'p2']));
      await tester.tap(find.text('חזרה לעץ').hitTestable().first);
      await settle(6);
      expect(currentMap().points.keys, unorderedEquals(overview));
      final painter = tester.widget<CustomPaint>(graph).painter as FamilyThreads;
      final heart = painter.map.hearts.entries.singleWhere((e) => e.value == rose).key;
      await tester.tapAt(tester.renderObject<RenderBox>(graph).localToGlobal(heart));
      await settle(8);
      expect(tester.widget<AlbumPage>(find.byType(AlbumPage)).ids, [12]);
      Navigator.of(tester.element(find.byType(AlbumPage))).pop();
      await settle(6);
      await tester.tap(find.text('הלל יהונתן').hitTestable().first);
      await shot('09-family-focus');
    }
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text('אנשים')));
    await settle(6);
  }
  await reveal(find.text(mockup ? 'הלל יהונתן' : 'נועה'));
  await tester.tap(find.text(mockup ? 'הלל יהונתן' : 'נועה').hitTestable().first);
  await shot('10-person');
  {
    // A long-pressed photo can be dragged onto the person's circle.
    await tester.drag(
      find.descendant(of: find.byType(PersonPage), matching: find.byType(Scrollable)).first,
      const Offset(0, -260),
    );
    await settle(3);
    await reveal(find.descendant(of: find.byType(PersonPage), matching: find.byType(PhotoTile)));
    final tile = find.descendant(of: find.byType(PersonPage), matching: find.byType(PhotoTile)).hitTestable().first;
    final g = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(const Duration(milliseconds: 600));
    await g.moveTo(tester.getCenter(find.byType(PhotoDropZone)) + const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('10c-drag-profile');
    await g.moveTo(tester.getCenter(find.byType(PhotoDropZone)) - const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('10d-drag-profile-over');
    await g.up();
    await settle(4);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last)).hideCurrentSnackBar();
    await settle(2);
    await tester.drag(
      find.descendant(of: find.byType(PersonPage), matching: find.byType(Scrollable)).first,
      const Offset(0, 1500),
    );
    await settle(2);
    await tester.tap(find.byIcon(Icons.photo_camera_outlined));
    await settle(6);
    await shot('10e-profile-editor');
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await settle(4);
  }
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);
  await tester.tap(find.text('תן שם').hitTestable().first);
  await shot('10b-review');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await settle(4);

  await tester.tap(
    find.descendant(of: find.byType(landscape ? GlassNavRail : GlassNavBar), matching: find.text('חיפוש')),
  );
  await shot('11-search');
  await tester.tap(find.byType(TextField).hitTestable());
  await tester.enterText(find.byType(TextField).hitTestable(), 'ים');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await shot('12-results');
  await tester.enterText(find.byType(TextField).hitTestable(), 'עכבר');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settle(6);
  await shot('12b-senses');
  await tester.tap(find.text('עכבר מחשב').hitTestable().first);
  await settle(6);
  await shot('12c-sense-chosen');
  await tester.enterText(find.byType(TextField).hitTestable(), 'ים');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settle(6);
  await tester.tap(find.text('לפי אירוע').hitTestable().first);
  await shot('13-events');
  await tester.tap(find.text('לפי אירוע').hitTestable().first);
  await settle(3);
  for (var i = 0; i < 8 && landscape; i++) {
    final shown = find.descendant(of: find.byType(SearchTab), matching: find.byType(PhotoTile)).hitTestable();
    if (shown.evaluate().length >= 5) break;
    await tester.dragFrom(const Offset(400, 220), const Offset(0, -120));
    await settle(2);
  }
  await tester.longPress(find.descendant(of: find.byType(SearchTab), matching: find.byType(PhotoTile)).at(3));
  await settle(4);
  await tester.tap(find.descendant(of: find.byType(SearchTab), matching: find.byType(PhotoTile)).at(4));
  await settle(3);
  await shot('16a-select-search');
  await tester.tap(find.byKey(const ValueKey('assign-person')));
  await settle(4);
  await shot('16b-assign-picker');
  Navigator.of(tester.element(find.byKey(const ValueKey('assign-p1')))).pop();
  await settle(4);
  await tester.tap(find.text('לא זה').hitTestable().first);
  await settle(6);
  await shot('16-correct');
  Navigator.of(tester.element(find.byType(TextField).last)).pop();
  await settle(4);
  await tester.tap(find.byTooltip('סיום'));
  await settle(3);
  await reveal(find.byType(PhotoThumb));
  await tester.tap(find.byType(PhotoThumb).hitTestable().first);
  await shot('14-viewer');
  await tester.tap(find.byTooltip('זיהוי פנים').hitTestable().first);
  await shot('14-faces');
  await tester.tap(find.byTooltip('זיהוי פנים').hitTestable().first);
  await settle(4);
  await tester.dragFrom(landscape ? const Offset(400, 300) : const Offset(180, 600), const Offset(0, -200));
  await settle(8);
  await shot('15-info');
  for (var i = 0; i < 6 && landscape && find.byKey(const ValueKey('assign-face')).evaluate().isEmpty; i++) {
    await tester.dragFrom(const Offset(600, 300), const Offset(0, -150));
    await settle(2);
  }
  await tester.ensureVisible(find.byKey(const ValueKey('assign-face')));
  await settle(2);
  await tester.tap(find.byKey(const ValueKey('assign-face')));
  await settle(4);
  await shot('15b-which-face');
  Navigator.of(tester.element(find.text('על מי מדובר?'))).pop();
  await settle(3);
  Navigator.of(tester.element(find.byType(landscape ? GlassNavRail : GlassNavBar))).popUntil((r) => r.isFirst);
  await settle(6);
  await tester.tap(
    find.descendant(of: find.byType(landscape ? GlassNavRail : GlassNavBar), matching: find.text('תמונות')),
  );
  await settle(4);
  await tester.tap(find.byTooltip('עוד').first);
  await settle(3);
  if (landscape) {
    await tester.ensureVisible(find.text('החיפוש לומד ממך'));
    await settle(2);
  }
  await tester.tap(find.text('החיפוש לומד ממך').hitTestable().first);
  await shot('17-learning');
  // Backup for a phone switch: in the menu, the page, and after a restore.
  Navigator.of(tester.element(find.text('החיפוש לומד ממך').first)).popUntil((r) => r.isFirst);
  await settle(6);
  await tester.tap(find.byTooltip('עוד').first);
  await settle(3);
  if (landscape) {
    await tester.ensureVisible(find.text('גיבוי ומעבר טלפון'));
    await settle(2);
  }
  await shot('18a-menu');
  await tester.tap(find.text('גיבוי ומעבר טלפון').hitTestable().first);
  await shot('18b-backup');
  await tester.tap(find.text('שמירת קובץ גיבוי').hitTestable());
  await shot('18c-saved');
  await reveal(find.text('בחירת קובץ גיבוי'));
  await tester.tap(find.text('בחירת קובץ גיבוי').hitTestable());
  await reveal(find.textContaining('9 אנשים חדשים'));
  await shot('18d-restored');
  expect(find.textContaining('9 אנשים חדשים'), findsOneWidget);
  if (!landscape && mockup) {
    // Pinch on an open photo: in, out, and in past full size to close it.
    Navigator.of(tester.element(find.text('גיבוי ומעבר טלפון').first)).popUntil((r) => r.isFirst);
    await settle(6);
    await tester.tap(find.byType(PhotoThumb).hitTestable().first);
    await settle(8);
    Future<void> frame(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${prefix}pinch/$name.png'));
    const c = Offset(180, 400);
    Future<void> pinch(double from, double to, {String? middle, bool release = true}) async {
      final a = await tester.startGesture(c - Offset(from / 2, 0), pointer: 91);
      await tester.pump(const Duration(milliseconds: 16));
      final b = await tester.startGesture(c + Offset(from / 2, 0), pointer: 92);
      await tester.pump(const Duration(milliseconds: 16));
      for (var i = 1; i <= 12; i++) {
        final d = from + (to - from) * i / 12;
        await a.moveTo(c - Offset(d / 2, 0));
        await b.moveTo(c + Offset(d / 2, 0));
        await tester.pump(const Duration(milliseconds: 16));
        if (i == 8 && middle != null) await frame(middle);
      }
      await a.up();
      await b.up();
    }

    await frame('0-open');
    await pinch(80, 240, middle: '1-zooming-in');
    await settle(4);
    await frame('2-zoomed-in');
    await pinch(240, 90, middle: '3-zooming-out');
    await settle(4);
    await frame('4-back-to-full');
    await pinch(260, 110, middle: '5-pinching-to-close');
    await tester.pump(const Duration(milliseconds: 90));
    await frame('6-flying-back');
    await settle(6);
    await frame('7-closed');
  }
}
