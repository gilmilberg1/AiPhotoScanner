// Frame-cost and loading measurements for every main screen, on a made-up
// gallery of 600 photos. Not part of the normal tests, and not a phone: it
// measures this computer's CPU doing the app's own work per frame (build,
// layout, paint and drawing the picture in software), so the numbers compare
// versions with each other, not with a Redmi.
//
// The phone's side is modelled: each request waits for a free worker in the
// app's thread pools and then takes a typical time for that kind of work on a
// low-end phone. POOLS=shared models 1.7.36 (one pool of 4 for everything);
// POOLS=split models the new code (thumbnails on their own 4, full pictures
// on 2, the rest on 4).
//
// Run: taskset -c 0 flutter test test_screens/perf_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/main.dart';
import 'package:photosearch/src/cleanup_logic.dart';
import 'package:photosearch/src/family.dart';
import 'package:photosearch/src/shell.dart';

import 'screens_test.dart' show loadFonts;

const n = 600;
final split = Platform.environment['POOLS'] != 'shared';

/// Typical times on a low-end phone, in ms (estimates, not measured on one).
int cost(String method, Map a) => switch (method) {
  'thumb' => (a['size'] as int? ?? 256) > 300 ? 25 : 15,
  'image' => 180, // decoding an original 12 MP photo down to the asked size
  'faceCrop' => 200,
  'videoFrame' => 250,
  'memories' || 'places' || 'kinds' => 120,
  _ => 5,
};

String poolOf(String method) {
  if (!split) return 'io';
  return switch (method) {
    'thumb' => 'thumbs',
    'image' => 'images',
    _ => 'io',
  };
}

const workers = {'io': 4, 'thumbs': 4, 'images': 2};
final free = <String, List<int>>{};

class Waits {
  final list = <int>[];
  void add(int ms) => list.add(ms);
  String get text {
    if (list.isEmpty) return 'none';
    final s = [...list]..sort();
    final avg = s.reduce((a, b) => a + b) / s.length;
    return 'n=${s.length} avg=${avg.toStringAsFixed(0)}ms p90=${s[(s.length * 0.9).floor().clamp(0, s.length - 1)]}ms max=${s.last}ms';
  }
}

void main() {
  testWidgets('perf', (tester) async {
    await tester.runAsync(loadFonts);
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 60);
    addTearDown(tester.view.reset);

    final pics = <String, Uint8List>{};
    Uint8List pic(int id, String kind) {
      final k = '${(id - 1) % 30 + 1}_$kind';
      return pics[k] ??= File('build/perf_images/$k.jpg').readAsBytesSync();
    }

    final kinds = kindPrompts.keys.toList();
    final now = DateTime.now();
    final ids = [for (var i = 1; i <= n; i++) i];
    final dates = [for (var i = 1; i <= n; i++) now.subtract(Duration(hours: i * 9)).millisecondsSinceEpoch];
    final chances = Float32List(n * kinds.length);
    for (var r = 0; r < n; r++) {
      chances[r * kinds.length + kinds.indexOf('photo')] = 0.9;
    }
    final stats = Float32List(n * 4);
    for (var r = 0; r < n; r++) {
      stats.setAll(r * 4, [0.5, 0.25, 400, 0.05]);
    }
    Map face(int p) => {
      'photo': p,
      'box': [0.27, 0.15, 0.73, 0.75],
    };

    var clock = 0; // fake ms since start, kept by the pumps below
    final launchIds = <String>[];
    final waits = <String, Waits>{};
    var window = 'start';
    for (final p in workers.keys) {
      free[p] = List.filled(workers[p]!, 0);
    }

    Future<T?> later<T>(String method, Map a, T? value) {
      final pool = free[poolOf(method)]!;
      var best = 0;
      for (var i = 1; i < pool.length; i++) {
        if (pool[i] < pool[best]) best = i;
      }
      final start = math.max(clock, pool[best]);
      final done = start + cost(method, a);
      pool[best] = done;
      if (method == 'thumb' || method == 'image' || method == 'faceCrop' || method == 'videoFrame') {
        (waits['$window $method'] ??= Waits()).add(done - clock);
        if (window == 'launch') launchIds.add('${a['id']}/${a['size'] ?? a['max']}');
      }
      return Future.delayed(Duration(milliseconds: done - clock), () => value);
    }

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('photosearch/scan'),
      (call) async => null,
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('photosearch'), (call) async {
      final a = call.arguments is Map ? call.arguments as Map : const {};
      Object? v;
      switch (call.method) {
        case 'access':
          v = 'full';
        case 'photos':
          v = {'ids': Int64List.fromList(ids), 'dates': Int64List.fromList(dates)};
        case 'thumb':
          v = pic(a['id'] as int, (a['size'] as int? ?? 256) > 300 ? '512' : '256');
        case 'image':
          v = pic(a['id'] as int, (a['max'] as int? ?? 0) > 640 ? 'full' : '512');
        case 'videoFrame' || 'faceCrop':
          v = pic(a['id'] as int, '256');
        case 'scanState':
          v = {
            'running': false,
            'total': n,
            'done': n,
            'indexed': n,
            'location': true,
            'facesTotal': n,
            'facesDone': n,
          };
        case 'memories':
          v = Int64List.fromList([for (var i = 0; i < 12; i++) 300 + i * 7]);
        case 'people':
          v = {
            'people': [
              for (var p = 0; p < 12; p++)
                {
                  'id': 'p$p',
                  'name': 'אדם $p',
                  'count': 200 - p * 10,
                  'cover': face(p * 3 + 1),
                  'photos': [for (var k = 0; k < 40; k++) p * 3 + 1 + k * 13],
                },
            ],
            'groups': [
              for (var g = 0; g < 6; g++)
                {
                  'id': 'c:$g',
                  'name': '',
                  'count': 3,
                  'cover': face(g * 5 + 2),
                  'photos': [g * 5 + 2],
                },
            ],
            'questions': [],
          };
        case 'analyze':
          v = {
            'ids': Int64List.fromList(ids),
            'kinds': kinds,
            'chances': chances,
            'dates': Int64List.fromList(dates),
            'sizes': Int64List.fromList([for (var i = 1; i <= n; i++) (2 << 20) + i * 900]),
            'widths': Int32List.fromList(List.filled(n, 4000)),
            'heights': Int32List.fromList(List.filled(n, 3000)),
            'paths': [for (final _ in ids) 'dcim/camera/'],
            'names': [for (final id in ids) 'img_$id.jpg'],
            'stats': stats,
            'places': Float32List(n * 2),
            'pairs': Int32List.fromList([
              for (var i = 0; i < 60; i++) ...[i * 4, i * 4 + 1, 9600],
            ]),
            'unscanned': 0,
            'faces': Int32List.fromList(List.filled(n, 0)),
            'people': [for (final _ in ids) ''],
          };
        case 'searchText':
          v = {
            'ids': Int64List.fromList([for (var i = 0; i < 200; i++) i * 3 + 1]),
            'scores': Float32List.fromList([for (var i = 0; i < 200; i++) 0.32 - i * 0.0005]),
            'strong': 80,
          };
        case 'getPref':
          var f = const Family(me: 'p0');
          for (var k = 1; k < 12; k++) {
            f = f.edit(k < 3 ? 'p$k' : 'p${k ~/ 3}', k < 3 ? 'p0' : 'p$k', k < 3 ? Kin.parent : Kin.parent);
          }
          v = switch (a['key']) {
            'family.nasi.v1' => 'p1',
            Family.key => f.encode(),
            _ => null,
          };
        case 'translate':
          v = 'sea';
        case 'places':
          v = Float32List((a['ids'] as List).length * 2);
        case 'kinds':
          v = Int32List((a['ids'] as List).length);
        case 'personFaces':
          v = [
            for (var k = 0; k < 30; k++) {...face(k * 7 + 1), 'q': 1.0, 'px': 200.0},
          ];
        default:
          v = null;
      }
      return later(call.method, a, v);
    });

    // One frame: the app's own work, then the picture drawn in software.
    final results = <String, List<int>>{};
    Future<void> frames(String name, int count, Future<void> Function(int i)? input) async {
      final list = results[name] ??= [];
      for (var i = 0; i < count; i++) {
        if (input != null) await input(i);
        final sw = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 16));
        (results['$name (app work)'] ??= []).add(sw.elapsedMicroseconds);
        final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
        final image = await tester.runAsync(() => layer.toImage(const Rect.fromLTWH(0, 0, 360, 800)));
        final bytes = await tester.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawRgba));
        image!.dispose();
        sw.stop();
        if (bytes == null) throw StateError('no picture');
        list.add(sw.elapsedMicroseconds);
        clock += 16;
      }
    }

    Future<void> idle(int ms) async {
      for (var t = 0; t < ms; t += 50) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 50));
        clock += 50;
      }
    }

    // First launch: how long until the first screen's pictures are in.
    window = 'launch';
    await tester.pumpWidget(const PhotoSearchApp());
    await frames('launch', 40, null);
    await idle(2500);
    if (Platform.environment['DEBUG_IDS'] == '1') {
      // ignore: avoid_print
      final sc = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      // ignore: avoid_print
      print(
        'TILES ${find.byType(Image, skipOffstage: false).evaluate().length} offset=${sc.pixels} max=${sc.maxScrollExtent} view=${sc.viewportDimension}',
      );
      // ignore: avoid_print
      print(
        'LAUNCH ${launchIds.length} unique=${launchIds.toSet().length} first=${launchIds.take(40).join(',')} last=${launchIds.skip(math.max(0, launchIds.length - 20)).join(',')}',
      );
      return;
    }

    // WARM=1: the person looks at the photos for a while before anything
    // else, so the other screens can be made in the quiet.
    if (Platform.environment['WARM'] == '1') await idle(9000);

    // Scrolling the photos: three flings down.
    window = 'photos scroll';
    for (var f = 0; f < 3; f++) {
      await tester.fling(find.byType(Scrollable).hitTestable().first, const Offset(0, -900), 2500);
      await frames('photos scroll', 45, null);
    }
    await idle(1500);

    // Scrolling again while a scan runs and reports its progress 4 times a second.
    window = 'photos scroll, scanning';
    var scanned = 100;
    Future<void> scanTick(int i) async {
      if (i % 15 != 0) return;
      scanned += 7;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'photosearch/scan',
        const StandardMethodCodec().encodeSuccessEnvelope({
          'running': true,
          'total': n,
          'done': scanned,
          'indexed': scanned,
          'location': true,
          'facesTotal': 0,
          'facesDone': 0,
        }),
        (_) {},
      );
    }

    for (var f = 0; f < 3; f++) {
      await tester.fling(find.byType(Scrollable).hitTestable().first, Offset(0, f.isEven ? 900 : -900), 2500);
      final sb = <String, int>{};
      if (f == 0 && Platform.environment['DEBUG_SCAN'] == '1') {
        debugOnRebuildDirtyWidget = (e, _) {
          var where = '?';
          e.visitAncestorElements((a) {
            final t = '${a.widget.runtimeType}';
            if (t == 'PhotosTab' || t == 'SearchTab' || t == 'PeoplePage' || t == 'CleanupHub') {
              where = t;
              return false;
            }
            return true;
          });
          final k = '$where/${e.widget.runtimeType}';
          if (where == 'PeoplePage' && (sb[k] ?? 0) == 0) {
            final chain = <String>[];
            e.visitAncestorElements((a) {
              chain.add('${a.widget.runtimeType}');
              return chain.length < 6;
            });
            // ignore: avoid_print
            print(
              'PEOPLE-REBUILD ${e.widget.runtimeType} <- ${chain.join(' <- ')} :: ${e.toDiagnosticsNode().toDescription()}',
            );
          }
          sb[k] = (sb[k] ?? 0) + 1;
        };
      }
      if (f == 0 && Platform.environment['DEBUG_STACK'] == '1') {
        await frames('photos scroll, scan running', 3, scanTick);
        debugPrintScheduleBuildForStacks = true;
        await frames('photos scroll, scan running', 1, null);
        debugPrintScheduleBuildForStacks = false;
      }
      await frames('photos scroll, scan running', 14, scanTick);
      debugOnRebuildDirtyWidget = null;
      if (sb.isNotEmpty) {
        final top = sb.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        // ignore: avoid_print
        print('SCAN ${top.take(30).map((e) => '${e.key}=${e.value}').join(' ')}');
      }
      await frames('photos scroll, scan running', 31, (i) => scanTick(i + 14));
    }
    await idle(1000);

    // Moving between the screens.
    window = 'tabs';
    for (final t in ['חיפוש', 'אנשים', 'ניקוי', 'תמונות']) {
      final tb = <String, int>{};
      if (Platform.environment['DEBUG_TAB'] == '1') {
        debugOnRebuildDirtyWidget = (e, _) => tb['${e.widget.runtimeType}'] = (tb['${e.widget.runtimeType}'] ?? 0) + 1;
        debugProfileLayoutsEnabled = false;
      }
      await tester.tap(find.descendant(of: find.byType(GlassNavBar), matching: find.text(t)));
      await frames('tab switch', 2, null);
      debugOnRebuildDirtyWidget = null;
      if (tb.isNotEmpty) {
        final top = tb.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        // ignore: avoid_print
        print('TAB $t ${top.take(30).map((e) => '${e.key}=${e.value}').join(' ')}');
      }
      await frames('tab switch', 26, null);
      await idle(800);
    }

    // Again, now that every screen has been made once.
    final built = <String, int>{};
    if (Platform.environment['DEBUG_BUILDS'] == '1') {
      debugOnRebuildDirtyWidget = (e, _) =>
          built['${e.widget.runtimeType}'] = (built['${e.widget.runtimeType}'] ?? 0) + 1;
    }
    for (final t in ['חיפוש', 'אנשים', 'ניקוי', 'תמונות']) {
      await tester.tap(find.descendant(of: find.byType(GlassNavBar), matching: find.text(t)));
      await frames('tab switch again', 28, null);
      await idle(800);
    }
    debugOnRebuildDirtyWidget = null;
    if (built.isNotEmpty) {
      final top = built.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      // ignore: avoid_print
      print('BUILDS ${top.take(25).map((e) => '${e.key}=${e.value}').join(' ')}');
    }

    // People: scroll, then the family tree.
    window = 'people';
    await tester.tap(find.descendant(of: find.byType(GlassNavBar), matching: find.text('אנשים')));
    await idle(800);
    await tester.fling(find.byType(Scrollable).hitTestable().first, const Offset(0, -700), 2000);
    await frames('people scroll', 40, null);
    await tester.fling(find.byType(Scrollable).hitTestable().first, const Offset(0, 1400), 3000);
    await idle(600);
    final family = find.text('משפחה');
    if (family.evaluate().isNotEmpty) {
      window = 'family';
      await tester.tap(family.hitTestable().first);
      await idle(1200);
      // Standing still: any light that keeps moving costs these frames.
      await frames('family, standing still', 40, null);
      final g = await tester.startGesture(const Offset(180, 500));
      await frames('family pan', 30, (i) => g.moveBy(const Offset(4, 6)));
      await g.up();
      await idle(400);
      final wave = find.byKey(const ValueKey('nasi-wave'));
      if (wave.evaluate().isNotEmpty) {
        await tester.tap(wave);
        await frames('family gold light wave', 60, null);
      }
      await idle(600);
    } else {
      // ignore: avoid_print
      print('NOFAMILY');
    }

    // Search: a query and its results scrolled.
    window = 'search';
    await tester.tap(find.descendant(of: find.byType(GlassNavBar), matching: find.text('חיפוש')));
    await idle(800);
    await tester.enterText(find.byType(TextField).hitTestable(), 'ים');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await idle(1500);
    await tester.fling(find.byType(Scrollable).hitTestable().first, const Offset(0, -900), 2500);
    await frames('search results scroll', 45, null);
    FocusManager.instance.primaryFocus?.unfocus();
    await idle(600);

    // Cleanup.
    window = 'cleanup';
    await tester.tap(find.descendant(of: find.byType(GlassNavBar), matching: find.text('ניקוי')));
    await idle(1500);
    await frames('cleanup', 30, null);

    String ms(List<int> us) {
      final s = [...us]..sort();
      final avg = s.reduce((a, b) => a + b) / s.length / 1000;
      final p90 = s[(s.length * 0.9).floor()] / 1000;
      final over = s.where((x) => x > 16667).length * 100 / s.length;
      return 'frames=${s.length} avg=${avg.toStringAsFixed(1)}ms p90=${p90.toStringAsFixed(1)}ms worst=${(s.last / 1000).toStringAsFixed(1)}ms over16ms=${over.toStringAsFixed(0)}%';
    }

    final out = StringBuffer('POOLS=${split ? 'split' : 'shared'}\n');
    for (final e in results.entries) {
      out.writeln('FRAME ${e.key}: ${ms(e.value)}');
      if (Platform.environment['DEBUG_FRAMES'] == '1' &&
          (e.key.startsWith('launch') || e.key.startsWith('tab') || e.key.startsWith('photos scroll, scan'))) {
        out.writeln('  ${e.value.map((v) => (v / 1000).round()).join(' ')}');
      }
    }
    for (final e in waits.entries) {
      out.writeln('WAIT ${e.key}: ${e.value.text}');
    }
    // ignore: avoid_print
    print(out);
    File(Platform.environment['PERF_OUT'] ?? 'build/perf.txt').writeAsStringSync(out.toString());
  });
}
