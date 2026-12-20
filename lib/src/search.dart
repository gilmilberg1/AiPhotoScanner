// Turns what the user typed into the English the model understands.

import 'hebrew.dart';

class TranslatorNotReady implements Exception {
  const TranslatorNotReady();
}

/// English descriptions to search with, and the text shown as "searched for".
class Query {
  const Query(this.phrases);
  final List<String> phrases;
  String get shown => phrases.join(' · ');
}

/// [translate] turns Hebrew into English (the on-device translator). It may
/// throw when the language pack is not downloaded yet.
Future<Query> buildQuery(String text, Future<String> Function(String) translate) async {
  final q = text.trim();
  if (q.isEmpty) return const Query([]);
  if (!hasHebrew(q)) return Query([q]);
  final g = glossary(q);
  if (g.complete) return Query([g.english]);
  String translated = '';
  try {
    translated = (await translate(q)).trim();
  } catch (_) {
    translated = '';
  }
  // The dictionary's words with the translator filling in only the words it
  // doesn't know, so a word with two meanings ("קלפים") keeps the right one.
  var mixed = '';
  if (g.english.isNotEmpty && translated.isNotEmpty) {
    final words = <String>[];
    for (final (heb, eng) in g.parts) {
      if (eng != null) {
        if (words.isEmpty || words.last != eng) words.add(eng);
        continue;
      }
      String t = '';
      try {
        t = (await translate(heb)).trim();
      } catch (_) {}
      if (t.isNotEmpty && !hasHebrew(t)) words.add(t);
    }
    mixed = words.join(' ');
  }
  final seen = <String>{};
  final phrases = <String>[
    for (final p in [mixed, if (translated.isNotEmpty && !hasHebrew(translated)) translated, g.english])
      if (p.isNotEmpty && seen.add(p.toLowerCase())) p,
  ];
  if (phrases.isEmpty) throw const TranslatorNotReady();
  return Query(phrases);
}

/// The model compares photos with captions, so each phrase is tried both
/// bare and as "a photo of ..."; the vectors are averaged.
List<String> promptsFor(Query q) => [for (final p in q.phrases) ...prompts(p)];

/// How many of the first results are clearly strong matches.
int strongCount(List<double> scores, {bool similar = false}) {
  if (scores.isEmpty) return 0;
  final cut = similar ? 0.80 : (scores.first - 0.065).clamp(0.18, 1.0).toDouble();
  var n = 0;
  while (n < scores.length && scores[n] >= cut) {
    n++;
  }
  return n;
}
