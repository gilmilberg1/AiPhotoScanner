// CLIP byte-pair tokenizer (the same one MobileCLIP uses): lower-case, split
// into words, byte-encode, apply the BPE merges, wrap with start and end
// tokens, pad with 0 to 77 tokens.

import 'dart:convert';
import 'dart:typed_data';

class ClipTokenizer {
  ClipTokenizer(String merges, String vocabJson) {
    final lines = const LineSplitter().convert(merges);
    var rank = 0;
    for (final line in lines) {
      // Only the first line is a header; real merges can start with '#'.
      if (line.startsWith('#version') || line.trim().isEmpty) continue;
      final parts = line.split(' ');
      if (parts.length == 2) _ranks['${parts[0]} ${parts[1]}'] = rank++;
    }
    (jsonDecode(vocabJson) as Map<String, dynamic>)
        .forEach((k, v) => _vocab[k] = (v as num).toInt());
    final printable = <int>{
      for (var b = 33; b <= 126; b++) b,
      for (var b = 161; b <= 172; b++) b,
      for (var b = 174; b <= 255; b++) b,
    };
    var n = 0;
    for (var b = 0; b < 256; b++) {
      _bytes[b] = String.fromCharCode(printable.contains(b) ? b : 256 + n++);
    }
  }

  static const length = 77;
  static const start = 49406;
  static const end = 49407;

  final _ranks = <String, int>{};
  final _vocab = <String, int>{};
  final _bytes = List<String>.filled(256, '');
  final _cache = <String, List<String>>{};

  static final _split = RegExp(
    r"'s|'t|'re|'ve|'m|'ll|'d|[\p{L}]+|[\p{N}]|[^\s\p{L}\p{N}]+",
    unicode: true,
  );

  List<String> _bpe(String token) {
    final cached = _cache[token];
    if (cached != null) return cached;
    final chars = token.split('');
    var word = [
      for (var i = 0; i < chars.length; i++)
        i == chars.length - 1 ? '${chars[i]}</w>' : chars[i],
    ];
    while (word.length > 1) {
      int? best;
      var bestAt = -1;
      for (var i = 0; i < word.length - 1; i++) {
        final r = _ranks['${word[i]} ${word[i + 1]}'];
        if (r != null && (best == null || r < best)) {
          best = r;
          bestAt = i;
        }
      }
      if (best == null) break;
      final a = word[bestAt], b = word[bestAt + 1];
      final merged = <String>[];
      var i = 0;
      while (i < word.length) {
        if (i < word.length - 1 && word[i] == a && word[i + 1] == b) {
          merged.add(a + b);
          i += 2;
        } else {
          merged.add(word[i++]);
        }
      }
      word = merged;
    }
    return _cache[token] = word;
  }

  /// Token ids without padding: start, words, end.
  List<int> encode(String text) {
    final clean = text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final ids = <int>[start];
    for (final m in _split.allMatches(clean)) {
      final encoded = utf8.encode(m.group(0)!).map((b) => _bytes[b]).join();
      for (final piece in _bpe(encoded)) {
        final id = _vocab[piece];
        if (id != null) ids.add(id);
      }
    }
    if (ids.length > length - 1) ids.removeRange(length - 1, ids.length);
    ids.add(end);
    return ids;
  }

  /// 77 token ids, padded with 0, ready for the text model.
  Int32List tokens(String text) {
    final out = Int32List(length);
    out.setAll(0, encode(text));
    return out;
  }
}
