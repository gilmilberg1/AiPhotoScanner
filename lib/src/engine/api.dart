import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../hebrew.dart';
import 'ort_engine.dart';

const bridge = MethodChannel('local');
Future<T> local<T>(String method, [dynamic data]) async =>
    (await bridge.invokeMethod<T>(method, data)) as T;

Future<void>? _preparing;
Future<void> prepare() {
  final engine = OrtEngine.instance;
  if (engine.clipLoaded) return Future.value();
  return _preparing ??= () async {
    try {
      final files = await local<List>('models');
      await engine.loadClipModels(
        force: false,
        textModelPath: files[0],
        visualModelPath: files[1],
      );
    } finally {
      _preparing = null;
    }
  }();
}

/// Progress of a scan, reported to the interface.
class ScanProgress {
  const ScanProgress(this.done, this.total, this.skipped, this.text);
  final int done, total, skipped;
  final String text;
  double? get fraction => total == 0 ? null : done / total;
}

String formatCount(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class Scan {
  bool stopped = false;
  void cancel() {
    stopped = true;
    bridge.invokeMethod('cancel');
  }

  Future<void> run(
    void Function(String) update, [
    void Function(ScanProgress)? progress,
  ]) async {
    final list = await local<List>('scan');
    if (list.isEmpty || stopped) {
      update('הסריקה הופסקה');
      return;
    }
    final total = list[0] as int;
    final todo = list[1] as List;
    int done = total - todo.length;
    int skipped = list[2];
    String status() => skipped == 0
        ? 'נסרקו ${formatCount(done)} מתוך ${formatCount(total)}'
        : 'נסרקו ${formatCount(done)} מתוך ${formatCount(total)} · דולגו ${formatCount(skipped)}';
    var last = DateTime.fromMillisecondsSinceEpoch(0);
    void report({bool force = false}) {
      final now = DateTime.now();
      if (!force && now.difference(last).inMilliseconds < 120) return;
      last = now;
      final text = status();
      update(text);
      progress?.call(ScanProgress(done, total, skipped, text));
    }

    report(force: true);
    if (todo.isNotEmpty) {
      await prepare();
      unawaited(bridge.invokeMethod('awake', true));
    }
    // Decode the next photo on the Android side while the current one runs
    // through the model.
    Future<Uint8List?> fetch(int i) async {
      try {
        return await local<Uint8List>('tensor', todo[i]);
      } on PlatformException catch (e) {
        if (e.code == 'permission') await local<List>('info');
        return null;
      }
    }

    Future<Uint8List?>? next = todo.isEmpty ? null : fetch(0);
    try {
      for (var i = 0; i < todo.length; i++) {
        if (stopped) break;
        final data = await next!;
        next = i + 1 < todo.length && !stopped ? fetch(i + 1) : null;
        if (data == null) {
          skipped++;
          done++;
          report();
          continue;
        }
        final vec = await OrtEngine.instance.encodeImage(
          Float32List.view(Uint8List.fromList(data).buffer),
        );
        await bridge.invokeMethod('save', {
          'uri': todo[i],
          'data': vec.buffer.asUint8List(),
        });
        done++;
        report();
      }
      if (next != null) await next;
    } finally {
      if (todo.isNotEmpty) unawaited(bridge.invokeMethod('awake', false));
    }
    final text = total == 0
        ? 'אין עדיין תמונות לסריקה'
        : '${status()}${stopped ? ' · נעצרה' : ''}';
    await bridge.invokeMethod('status', {'text': text, 'pending': stopped});
    update(text);
    progress?.call(ScanProgress(done, total, skipped, text));
  }
}

/// A finished search.
class SearchResult {
  const SearchResult(
    this.uris,
    this.scores,
    this.english,
    this.good, {
    this.source,
  });
  final List<String> uris;
  final Float32List scores;

  /// The English text the photos were compared with.
  final String english;

  /// How many of the first results are clearly better than the rest.
  final int good;

  /// The photo whose look-alikes these are, for a "find similar" search.
  final String? source;
}

Float32List _average(List<Float32List> vectors) {
  final out = Float32List(vectors.first.length);
  for (final v in vectors) {
    for (var i = 0; i < out.length; i++) {
      out[i] += v[i];
    }
  }
  return l2Normalize(out);
}

/// Works out the English text to search with.
///
/// Returns the main description and, when the translator was used, the
/// glossary words it recognised as a second description.
Future<(String, String)> englishFor(String query) async {
  if (!hasHebrew(query)) return (query, '');
  final g = glossary(query);
  if (g.complete) return (g.english, '');
  if (!await local<bool>('ready')) throw PlatformException(code: 'model');
  final translated = (await local<String>('translate', query)).trim();
  if (translated.isEmpty) throw PlatformException(code: 'model');
  return (translated, g.english);
}

/// How many results count as good: those close to the best score.
int goodCount(Float32List scores) {
  if (scores.isEmpty) return 0;
  final cut = math.max(scores.first - 0.03, 0.19);
  var n = 0;
  while (n < scores.length && scores[n] >= cut) {
    n++;
  }
  return n;
}

Future<SearchResult> searchLocal(String query) async {
  final (english, extra) = await englishFor(query.trim());
  await prepare();
  final vectors = <Float32List>[
    for (final p in [...prompts(english), ...prompts(extra)])
      l2Normalize(await OrtEngine.instance.encodeText(p)),
  ];
  final vector = _average(vectors);
  final ranked = await local<List>('rank', vector.buffer.asUint8List());
  final uris = (ranked[0] as List).cast<String>();
  final raw = ranked[1] as Uint8List;
  final scores = Float32List.view(
    Uint8List.fromList(raw).buffer,
    0,
    raw.lengthInBytes ~/ 4,
  );
  final shown = extra.isEmpty ? english : '$english · $extra';
  return SearchResult(uris, scores, shown, goodCount(scores));
}

/// Photo-to-photo scores run much higher than text-to-photo ones, so a
/// look-alike is counted as good above a fixed level.
const similarCut = 0.75;

int similarGood(Float32List scores) {
  var n = 0;
  while (n < scores.length && scores[n] >= similarCut) {
    n++;
  }
  return n;
}

/// Photos that look like [uri], closest first, without [uri] itself.
/// A photo the scan has not reached yet is read and encoded on the spot.
Future<SearchResult> similarLocal(String uri) async {
  final stored = await bridge.invokeMethod<Uint8List>('vector', uri);
  Float32List vector;
  if (stored != null) {
    vector = Float32List.view(
      Uint8List.fromList(stored).buffer,
      0,
      stored.lengthInBytes ~/ 4,
    );
  } else {
    await prepare();
    final tensor = await local<Uint8List>('tensor', uri);
    vector = await OrtEngine.instance.encodeImage(
      Float32List.view(Uint8List.fromList(tensor).buffer),
    );
  }
  final ranked = await local<List>(
    'rank',
    l2Normalize(vector).buffer.asUint8List(),
  );
  final all = (ranked[0] as List).cast<String>();
  final raw = ranked[1] as Uint8List;
  final allScores = Float32List.view(
    Uint8List.fromList(raw).buffer,
    0,
    raw.lengthInBytes ~/ 4,
  );
  final uris = <String>[];
  final kept = <double>[];
  for (var i = 0; i < all.length; i++) {
    if (all[i] == uri) continue;
    uris.add(all[i]);
    kept.add(allScores[i]);
  }
  final scores = Float32List.fromList(kept);
  return SearchResult(uris, scores, '', similarGood(scores), source: uri);
}
