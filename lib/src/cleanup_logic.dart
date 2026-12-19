// Decides what to suggest for cleanup, from the facts the phone gathered.
// Only suggestions: nothing is deleted unless the user picks it and then
// confirms in Android's own dialog.

import 'dart:math' as math;
import 'dart:typed_data';

/// Kinds of picture the model is asked about, each with a few English
/// captions. The first kind ("photo") is an ordinary personal photo.
const kindPrompts = <String, List<String>>{
  'photo': [
    'a photo of people',
    'a photo of a family',
    'a selfie',
    'a photo of a child',
    'a photo of a landscape',
    'a photo of the sea',
    'a photo of food on a plate',
    'a photo of a dog',
    'a photo of a cat',
    'a photo of a building',
    'a photo of a room',
    'a photo of a street',
    'a photo of flowers in a garden',
    'a photo of a product',
    'a photo of a cake',
    'a photo of a party',
  ],
  'screenshot': [
    'a screenshot of a phone screen',
    'a screenshot of a chat conversation',
    'a screenshot of a mobile app',
    'a screenshot of a web page',
    'a screenshot of a social media post',
  ],
  'document': [
    'a photo of a paper document with text',
    'a scanned document page',
    'a printed form',
    'a handwritten note on paper',
    'a page of a book',
  ],
  'receipt': [
    'a photo of a store receipt',
    'a printed receipt from a cash register',
    'an invoice',
    'a bill with prices',
  ],
  'card': [
    'a photo of an ID card',
    'a photo of a passport',
    "a photo of a driver's license",
    'a photo of a membership card',
  ],
  'greeting': [
    'a good morning greeting image with flowers and text',
    'a holiday greeting card with decorative text',
    'a blessing image with flowers and text',
    'a happy birthday greeting image with text',
    'a shabbat shalom greeting image',
  ],
  'meme': [
    'a funny meme with text',
    'an internet meme',
    'a cartoon comic strip',
    'a motivational quote image with text',
    'a sticker',
  ],
  'blurry': ['a blurry out of focus photo', 'a motion blurred photo', 'a very blurry picture'],
  'dark': ['a completely black photo', 'a very dark underexposed photo'],
  'accident': [
    'an accidental photo of the floor',
    'an accidental photo taken inside a pocket',
    'a photo with a finger covering the camera lens',
    'an accidental photo of the ceiling',
  ],
};

enum Bad { blurry, dark, accident }

enum DocKind { receipt, document, card }

enum WaKind { greeting, meme, other }

/// One group of photos that look almost the same.
class DupGroup {
  DupGroup(this.ids, this.keep);
  final List<int> ids;
  final int keep;
  Iterable<int> get extra => ids.where((id) => id != keep);
}

/// The facts for every scanned photo, as the phone returned them.
class Analysis {
  Analysis({
    required this.ids,
    required this.kinds,
    required this.chances,
    required this.dates,
    required this.sizes,
    required this.widths,
    required this.heights,
    required this.paths,
    required this.names,
    required this.stats,
    required this.places,
    required this.pairs,
    this.unscanned = 0,
    List<int>? faces,
    List<List<String>>? people,
  }) : faces = faces ?? List<int>.filled(ids.length, -1),
       people = people ?? List<List<String>>.filled(ids.length, const []),
       _row = {for (var i = 0; i < ids.length; i++) ids[i]: i};

  factory Analysis.from(Map m) => Analysis(
    ids: List<int>.from(m['ids'] as List),
    kinds: List<String>.from(m['kinds'] as List),
    chances: Float32List.fromList(List<double>.from(m['chances'] as List)),
    dates: List<int>.from(m['dates'] as List),
    sizes: List<int>.from(m['sizes'] as List),
    widths: List<int>.from(m['widths'] as List),
    heights: List<int>.from(m['heights'] as List),
    paths: List<String>.from(m['paths'] as List),
    names: List<String>.from(m['names'] as List),
    stats: Float32List.fromList(List<double>.from(m['stats'] as List)),
    places: Float32List.fromList(List<double>.from(m['places'] as List)),
    pairs: Int32List.fromList(List<int>.from(m['pairs'] as List)),
    unscanned: (m['unscanned'] as num?)?.toInt() ?? 0,
    faces: m['faces'] == null ? null : List<int>.from(m['faces'] as List),
    people: m['people'] == null
        ? null
        : [
            for (final p in (m['people'] as List))
              (p as String).isEmpty ? const <String>[] : p.split(','),
          ],
  );

  final List<int> ids;
  final List<String> kinds;
  final Float32List chances;
  final List<int> dates, sizes, widths, heights;
  final List<String> paths, names;

  /// Per photo: brightness, contrast, sharpness, dark share (NaN = unknown).
  final Float32List stats;

  /// Per photo: lat, lon (NaN = unknown).
  final Float32List places;

  /// (row i, row j, likeness x 10000) triples.
  final Int32List pairs;
  final int unscanned;

  /// Faces in each photo (-1 = not looked at yet).
  final List<int> faces;

  /// Named people in each photo (person ids).
  final List<List<String>> people;
  final Map<int, int> _row;

  /// Whether a photo may show someone: it has faces, or was not checked yet.
  /// Such photos are never marked for deletion in advance.
  bool mayShowPeople(int id) {
    final r = _row[id];
    return r == null || faces[r] != 0;
  }

  List<String> peopleIn(int id) {
    final r = _row[id];
    return r == null ? const [] : people[r];
  }

  int get length => ids.length;
  int? row(int id) => _row[id];
  int size(int id) {
    final r = _row[id];
    return r == null ? 0 : sizes[r];
  }

  double chance(int row, String kind) {
    final k = kinds.indexOf(kind);
    return k < 0 ? 0 : chances[row * kinds.length + k];
  }

  String topKind(int row) {
    var best = 0;
    for (var k = 1; k < kinds.length; k++) {
      if (chances[row * kinds.length + k] > chances[row * kinds.length + best]) best = k;
    }
    return kinds[best];
  }

  double bright(int r) => stats[r * 4];
  double contrast(int r) => stats[r * 4 + 1];
  double sharp(int r) => stats[r * 4 + 2];
  double darkShare(int r) => stats[r * 4 + 3];

  bool isWhatsApp(int r) => paths[r].contains('whatsapp');
  bool isWhatsAppSent(int r) => isWhatsApp(r) && paths[r].contains('/sent/');
  bool isScreenshotFolder(int r) =>
      paths[r].contains('screenshot') ||
      paths[r].contains('צילומי מסך') ||
      names[r].startsWith('screenshot') ||
      names[r].startsWith('scrnshot');
  bool isCamera(int r) => paths[r].startsWith('dcim/');

  /// Screenshots: by folder, or by content when the picture has a phone
  /// screen's shape.
  bool isScreenshot(int r) {
    if (isScreenshotFolder(r)) return true;
    final w = widths[r], h = heights[r];
    final tall = w > 0 && h > 0 && math.max(w, h) / math.min(w, h) >= 1.75;
    return tall && topKind(r) == 'screenshot' && chance(r, 'screenshot') >= 0.6;
  }

  DocKind? docKind(int r) {
    if (isScreenshotFolder(r)) return null;
    final top = topKind(r);
    final p = chance(r, top);
    if (p < 0.5) return null;
    return switch (top) {
      'receipt' => DocKind.receipt,
      'document' => DocKind.document,
      'card' => DocKind.card,
      _ => null,
    };
  }

  Bad? badKind(int r) {
    if (isScreenshot(r) || docKind(r) != null) return null;
    final b = bright(r), c = contrast(r), s = sharp(r), d = darkShare(r);
    final known = !b.isNaN;
    if (known && ((b < 0.07 && c < 0.08) || (b < 0.1 && d > 0.9))) return Bad.dark;
    if (topKind(r) == 'dark' && chance(r, 'dark') >= 0.5 && (!known || b < 0.18)) return Bad.dark;
    if (chance(r, 'accident') >= 0.5 && (!known || s < 150 || d > 0.6)) return Bad.accident;
    final blur = chance(r, 'blurry');
    if (blur >= 0.45 && (!known || s < 60)) return Bad.blurry;
    if (known && s < 12 && blur + chance(r, 'accident') >= 0.25 && c > 0.03) return Bad.blurry;
    return null;
  }

  WaKind? waKind(int r) {
    if (!isWhatsApp(r) || isWhatsAppSent(r)) return null;
    final top = topKind(r);
    if (top == 'greeting' && chance(r, 'greeting') >= 0.6) return WaKind.greeting;
    if (top == 'meme' && chance(r, 'meme') >= 0.6) return WaKind.meme;
    return WaKind.other;
  }

  /// How good a copy is, for picking the one to keep.
  double quality(int r) {
    final s = sharp(r), b = bright(r);
    var q = 0.5 * math.log(1 + math.max(1, widths[r]) * math.max(1, heights[r]));
    if (!s.isNaN) q += math.log(1 + s);
    if (!b.isNaN) q -= 8 * math.max(0, 0.15 - b) + 4 * math.max(0, b - 0.9);
    if (isCamera(r)) q += 1.5;
    if (isWhatsApp(r)) q -= 1.0;
    q += 0.1 * math.log(1 + sizes[r]);
    return q;
  }

  /// Photos that look almost the same: near-identical anywhere in the
  /// gallery, or very alike and taken within a few minutes (a burst).
  List<DupGroup> duplicates({
    Set<int> kept = const {},
    double same = 0.955,
    double burst = 0.90,
    Duration window = const Duration(minutes: 3),
  }) {
    final parent = List<int>.generate(length, (i) => i);
    int find(int x) {
      while (parent[x] != x) {
        parent[x] = parent[parent[x]];
        x = parent[x];
      }
      return x;
    }

    final shot = List<bool>.generate(length, isScreenshot);
    for (var p = 0; p + 2 < pairs.length; p += 3) {
      final i = pairs[p], j = pairs[p + 1];
      final sim = pairs[p + 2] / 10000;
      // Screenshots of the same app all look alike; only exact copies count.
      final need = (shot[i] || shot[j]) ? 0.985 : same;
      final close = (dates[i] - dates[j]).abs() <= window.inMilliseconds;
      if (sim >= need || (close && sim >= burst && !shot[i] && !shot[j])) {
        final a = find(i), b = find(j);
        if (a != b) parent[a] = b;
      }
    }
    final groups = <int, List<int>>{};
    for (var i = 0; i < length; i++) {
      groups.putIfAbsent(find(i), () => []).add(i);
    }
    final out = <DupGroup>[];
    for (final rows in groups.values) {
      if (rows.length < 2) continue;
      // Groups the user chose to keep whole are not suggested again, unless
      // a new photo joined them.
      if (rows.every((r) => kept.contains(ids[r]))) continue;
      rows.sort((a, b) => dates[a].compareTo(dates[b]));
      var best = rows.first;
      for (final r in rows) {
        if (quality(r) > quality(best)) best = r;
      }
      out.add(DupGroup([for (final r in rows) ids[r]], ids[best]));
    }
    // Biggest saving first.
    int saving(DupGroup g) => g.extra.fold(0, (s, id) => s + sizes[_row[id]!]);
    out.sort((a, b) => saving(b).compareTo(saving(a)));
    return out;
  }

  /// Everything, ready for the screens.
  Suggestions suggest({DateTime? now, Set<int> kept = const {}}) {
    final n = now ?? DateTime.now();
    final monthAgo = n.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    final bad = <Bad, List<int>>{for (final b in Bad.values) b: []};
    final shots = <int>[];
    final oldShots = <int>{};
    final wa = <WaKind, List<int>>{for (final k in WaKind.values) k: []};
    final docs = <DocKind, List<int>>{for (final k in DocKind.values) k: []};
    for (var r = 0; r < length; r++) {
      final id = ids[r];
      final d = docKind(r);
      if (d != null) docs[d]!.add(id);
      if (isScreenshot(r)) {
        shots.add(id);
        if (dates[r] < monthAgo && d == null) oldShots.add(id);
        continue;
      }
      final w = waKind(r);
      if (w != null) wa[w]!.add(id);
      final b = badKind(r);
      if (b != null) bad[b]!.add(id);
    }
    // Oldest screenshots first: the ones least likely to still matter.
    shots.sort((a, b) => dates[_row[a]!].compareTo(dates[_row[b]!]));
    for (final l in wa.values) {
      l.sort((a, b) => sizes[_row[b]!].compareTo(sizes[_row[a]!]));
    }
    return Suggestions(
      faceCount: (id) => faces[_row[id] ?? 0],
      duplicates: duplicates(kept: kept),
      bad: bad,
      screenshots: shots,
      oldScreenshots: oldShots,
      whatsapp: wa,
      documents: docs,
    );
  }

  /// Photos from the same date in earlier years that are worth seeing again.
  List<int> memories(DateTime now) {
    final out = <int>[];
    for (var r = 0; r < length; r++) {
      final d = DateTime.fromMillisecondsSinceEpoch(dates[r]);
      if (d.month != now.month || d.day != now.day || d.year >= now.year) continue;
      if (isScreenshot(r) || isWhatsApp(r) || badKind(r) != null || docKind(r) != null) continue;
      final top = topKind(r);
      if (top != 'photo' && chance(r, top) > 0.5) continue;
      out.add(ids[r]);
    }
    out.sort((a, b) => dates[_row[b]!].compareTo(dates[_row[a]!]));
    return out;
  }

  /// A copy without the given photos (after they were deleted).
  Analysis without(Set<int> gone) {
    final keep = [
      for (var r = 0; r < length; r++)
        if (!gone.contains(ids[r])) r,
    ];
    final newRow = <int, int>{for (var i = 0; i < keep.length; i++) keep[i]: i};
    final k = kinds.length;
    final ch = Float32List(keep.length * k);
    final st = Float32List(keep.length * 4);
    final pl = Float32List(keep.length * 2);
    for (var i = 0; i < keep.length; i++) {
      final r = keep[i];
      ch.setRange(i * k, i * k + k, chances, r * k);
      st.setRange(i * 4, i * 4 + 4, stats, r * 4);
      pl.setRange(i * 2, i * 2 + 2, places, r * 2);
    }
    final pr = <int>[];
    for (var p = 0; p + 2 < pairs.length; p += 3) {
      final a = newRow[pairs[p]], b = newRow[pairs[p + 1]];
      if (a != null && b != null) pr.addAll([a, b, pairs[p + 2]]);
    }
    List<T> pick<T>(List<T> l) => [for (final r in keep) l[r]];
    return Analysis(
      ids: pick(ids),
      kinds: kinds,
      chances: ch,
      dates: pick(dates),
      sizes: pick(sizes),
      widths: pick(widths),
      heights: pick(heights),
      paths: pick(paths),
      names: pick(names),
      stats: st,
      places: pl,
      pairs: Int32List.fromList(pr),
      unscanned: unscanned,
      faces: pick(faces),
      people: pick(people),
    );
  }
}

class Suggestions {
  Suggestions({
    int Function(int id)? faceCount,
    required this.duplicates,
    required this.bad,
    required this.screenshots,
    required this.oldScreenshots,
    required this.whatsapp,
    required this.documents,
  }) : _faces = faceCount ?? ((_) => 0);

  /// Faces in a photo (-1 = not looked at yet). Photos that show people, or
  /// may, are never marked in advance; screenshots only when they show none.
  final int Function(int id) _faces;

  final List<DupGroup> duplicates;
  final Map<Bad, List<int>> bad;
  final List<int> screenshots;
  final Set<int> oldScreenshots;
  final Map<WaKind, List<int>> whatsapp;
  final Map<DocKind, List<int>> documents;

  /// What is marked in one tab when the screen opens: 0 copies, 1 bad photos,
  /// 2 screenshots older than a month, 3 WhatsApp greetings and memes.
  Set<int> preselectedIn(int tab) => switch (tab) {
    0 => {for (final g in duplicates) ...g.extra},
    1 => {for (final l in bad.values) ...l},
    2 => {...oldScreenshots},
    _ => {...?whatsapp[WaKind.greeting], ...?whatsapp[WaKind.meme]},
  }.where((id) => tab == 2 ? _faces(id) <= 0 : _faces(id) == 0).toSet();

  /// What is ticked when the screen opens: the extra copies, the bad photos,
  /// screenshots older than a month, and WhatsApp greetings and memes.
  Set<int> preselected() => {for (var t = 0; t < 4; t++) ...preselectedIn(t)};
}

/// "12.3 MB", "850 KB", "1.2 GB", kept left to right inside Hebrew text.
String bytesText(num b) {
  String ltr(String s) => '\u2066$s\u2069';
  if (b >= 1 << 30) return ltr('${(b / (1 << 30)).toStringAsFixed(1)} GB');
  if (b >= 100 << 20) return ltr('${(b / (1 << 20)).round()} MB');
  if (b >= 1 << 20) return ltr('${(b / (1 << 20)).toStringAsFixed(1)} MB');
  return ltr('${(b / 1024).round()} KB');
}
