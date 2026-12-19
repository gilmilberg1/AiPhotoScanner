import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/cleanup_logic.dart';

/// A small made-up gallery. [kind] is the kind each photo mostly looks like.
Analysis fake(
  List<({int id, String kind, String path, int date, double sharp, double bright, int w, int h, int size})> p,
  List<int> pairs,
) {
  final kinds = kindPrompts.keys.toList();
  final ch = Float32List(p.length * kinds.length);
  for (var r = 0; r < p.length; r++) {
    for (var k = 0; k < kinds.length; k++) {
      ch[r * kinds.length + k] = kinds[k] == p[r].kind ? 0.9 : 0.1 / (kinds.length - 1);
    }
  }
  return Analysis(
    ids: [for (final x in p) x.id],
    kinds: kinds,
    chances: ch,
    dates: [for (final x in p) x.date],
    sizes: [for (final x in p) x.size],
    widths: [for (final x in p) x.w],
    heights: [for (final x in p) x.h],
    paths: [for (final x in p) x.path],
    names: [for (final x in p) 'img_${x.id}.jpg'],
    stats: Float32List.fromList([
      for (final x in p) ...[x.bright, 0.2, x.sharp, x.bright < 0.1 ? 0.95 : 0.0],
    ]),
    places: Float32List(p.length * 2),
    pairs: Int32List.fromList(pairs),
    faces: [for (final x in p) x.kind == 'photo' && x.id == 6 ? 2 : 0],
  );
}

void main() {
  final t0 = DateTime(2026, 6, 1, 12).millisecondsSinceEpoch;
  const min = 60000;
  final a = fake(
    [
      // A burst of three; the sharpest (2) should be kept.
      (id: 1, kind: 'photo', path: 'dcim/camera/', date: t0, sharp: 50, bright: 0.5, w: 4000, h: 3000, size: 3000000),
      (
        id: 2,
        kind: 'photo',
        path: 'dcim/camera/',
        date: t0 + 2000,
        sharp: 400,
        bright: 0.5,
        w: 4000,
        h: 3000,
        size: 3100000,
      ),
      (
        id: 3,
        kind: 'photo',
        path: 'dcim/camera/',
        date: t0 + 4000,
        sharp: 90,
        bright: 0.5,
        w: 4000,
        h: 3000,
        size: 2900000,
      ),
      // Same picture saved again from WhatsApp months later: keep the camera one.
      (
        id: 4,
        kind: 'photo',
        path: 'dcim/camera/',
        date: t0 - 100 * min,
        sharp: 300,
        bright: 0.5,
        w: 4000,
        h: 3000,
        size: 3000000,
      ),
      (
        id: 5,
        kind: 'photo',
        path: 'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
        date: t0 + 90000 * min,
        sharp: 300,
        bright: 0.5,
        w: 1600,
        h: 1200,
        size: 200000,
      ),
      // Alike but taken an hour apart: not duplicates.
      (
        id: 6,
        kind: 'photo',
        path: 'dcim/camera/',
        date: t0 + 60 * min,
        sharp: 300,
        bright: 0.5,
        w: 4000,
        h: 3000,
        size: 3000000,
      ),
      // Bad ones.
      (id: 7, kind: 'photo', path: 'dcim/camera/', date: t0, sharp: 200, bright: 0.02, w: 4000, h: 3000, size: 1000000),
      (id: 8, kind: 'blurry', path: 'dcim/camera/', date: t0, sharp: 20, bright: 0.5, w: 4000, h: 3000, size: 1000000),
      (
        id: 9,
        kind: 'accident',
        path: 'dcim/camera/',
        date: t0,
        sharp: 30,
        bright: 0.3,
        w: 4000,
        h: 3000,
        size: 1000000,
      ),
      // Screenshots: one by folder, one by content, one by content but photo-shaped.
      (
        id: 10,
        kind: 'photo',
        path: 'pictures/screenshots/',
        date: t0,
        sharp: 900,
        bright: 0.8,
        w: 1080,
        h: 2400,
        size: 500000,
      ),
      (
        id: 11,
        kind: 'screenshot',
        path: 'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
        date: t0,
        sharp: 900,
        bright: 0.8,
        w: 1080,
        h: 2400,
        size: 300000,
      ),
      (
        id: 12,
        kind: 'screenshot',
        path: 'dcim/camera/',
        date: t0,
        sharp: 900,
        bright: 0.8,
        w: 4000,
        h: 3000,
        size: 300000,
      ),
      // WhatsApp greeting and meme, a sent photo, and a receipt.
      (
        id: 13,
        kind: 'greeting',
        path: 'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
        date: t0,
        sharp: 500,
        bright: 0.6,
        w: 800,
        h: 800,
        size: 150000,
      ),
      (
        id: 14,
        kind: 'meme',
        path: 'android/media/com.whatsapp/whatsapp/media/whatsapp images/',
        date: t0,
        sharp: 500,
        bright: 0.6,
        w: 800,
        h: 800,
        size: 120000,
      ),
      (
        id: 15,
        kind: 'greeting',
        path: 'android/media/com.whatsapp/whatsapp/media/whatsapp images/sent/',
        date: t0,
        sharp: 500,
        bright: 0.6,
        w: 800,
        h: 800,
        size: 120000,
      ),
      (
        id: 16,
        kind: 'receipt',
        path: 'dcim/camera/',
        date: t0,
        sharp: 500,
        bright: 0.7,
        w: 3000,
        h: 4000,
        size: 2000000,
      ),
    ],
    [
      0, 1, 9300, 1, 2, 9200, 0, 2, 9100, // burst
      3, 4, 9800, // copy
      3, 5, 9300, // alike, an hour apart
    ],
  );

  test('bursts and copies are grouped, and the best one is kept', () {
    final g = a.duplicates();
    expect(g.length, 2);
    final burst = g.firstWhere((x) => x.ids.contains(1));
    expect(burst.ids.toSet(), {1, 2, 3});
    expect(burst.keep, 2);
    final copy = g.firstWhere((x) => x.ids.contains(4));
    expect(copy.ids.toSet(), {4, 5});
    expect(copy.keep, 4);
    expect(g.any((x) => x.ids.contains(6)), isFalse);
  });

  test('bad photos, screenshots, WhatsApp and documents', () {
    final s = a.suggest(now: DateTime(2026, 12, 19));
    expect(s.bad[Bad.dark], [7]);
    expect(s.bad[Bad.blurry], [8]);
    expect(s.bad[Bad.accident], [9]);
    expect(s.screenshots.toSet(), {10, 11});
    expect(s.oldScreenshots, {10, 11});
    expect(s.whatsapp[WaKind.greeting], [13]);
    expect(s.whatsapp[WaKind.meme], [14]);
    expect(s.whatsapp[WaKind.other], contains(5));
    expect(s.whatsapp.values.expand((l) => l), isNot(contains(15)));
    expect(s.documents[DocKind.receipt], [16]);
    final pre = s.preselected();
    expect(pre, containsAll([1, 3, 5, 7, 8, 9, 10, 11, 13, 14]));
    expect(pre, isNot(contains(2)));
    expect(pre, isNot(contains(16)));
    expect(pre, isNot(contains(15)));
  });

  test('photos with faces, or not checked for faces yet, are never marked in advance', () {
    final unknown = Analysis(
      ids: a.ids, kinds: a.kinds, chances: a.chances, dates: a.dates, sizes: a.sizes, widths: a.widths,
      heights: a.heights, paths: a.paths, names: a.names, stats: a.stats, places: a.places, pairs: a.pairs,
    );
    final s = unknown.suggest(now: DateTime(2026, 12, 19));
    // Screenshots may still be marked; nothing else is until faces are checked.
    expect(s.preselected(), {10, 11});
    final withFace = Analysis(
      ids: a.ids, kinds: a.kinds, chances: a.chances, dates: a.dates, sizes: a.sizes, widths: a.widths,
      heights: a.heights, paths: a.paths, names: a.names, stats: a.stats, places: a.places, pairs: a.pairs,
      faces: [for (final id in a.ids) id == 1 || id == 13 || id == 10 ? 1 : 0],
    );
    final p = withFace.suggest(now: DateTime(2026, 12, 19)).preselected();
    expect(p, isNot(contains(1)));
    expect(p, isNot(contains(13)));
    expect(p, isNot(contains(10)));
    expect(p, containsAll([3, 7, 11, 14]));
  });

  test('a group kept whole is not suggested again', () {
    final s = a.suggest(now: DateTime(2026, 12, 19), kept: {1, 2, 3});
    expect(s.duplicates.any((g) => g.ids.contains(1)), isFalse);
    expect(s.duplicates.any((g) => g.ids.contains(4)), isTrue);
    expect(s.preselected(), isNot(contains(3)));
    // A new photo that joins a kept group brings it back.
    expect(a.duplicates(kept: {1, 2}).any((g) => g.ids.contains(1)), isTrue);
  });

  test('without removes photos and keeps pairs consistent', () {
    final b = a.without({1, 4});
    expect(b.length, a.length - 2);
    final g = b.duplicates();
    expect(g.single.ids.toSet(), {2, 3});
  });

  test('memories skip screenshots and bad photos', () {
    final m = a.memories(DateTime(2027, 6, 1));
    expect(m, containsAll([1, 2, 3, 6]));
    expect(m, isNot(contains(7)));
    expect(m, isNot(contains(10)));
    expect(m, isNot(contains(16)));
  });

  test('bytes text', () {
    expect(bytesText(1536), '\u20662 KB\u2069');
    expect(bytesText(5 * 1024 * 1024), '\u20665.0 MB\u2069');
    expect(bytesText(3 * 1024 * 1024 * 1024), '\u20663.0 GB\u2069');
  });
}
