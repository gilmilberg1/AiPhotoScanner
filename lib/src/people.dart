// People found in the photos: named people, unnamed groups of faces, and
// "is this the same person?" questions. All of it is worked out on the phone.

import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'native.dart';

class FaceRef {
  const FaceRef(this.photo, this.box);
  final int photo;
  final List<double> box;

  factory FaceRef.from(Map m) =>
      FaceRef((m['photo'] as num).toInt(), [for (final v in (m['box'] as List)) (v as num).toDouble()]);

  String get key => '$photo:${box.map((v) => v.toStringAsFixed(3)).join(',')}';

  /// The middle of the face in its photo (0..1 across and down).
  Offset get focus => box.length < 4 ? const Offset(0.5, 0.4) : Offset((box[0] + box[2]) / 2, (box[1] + box[3]) / 2);
}

class PersonInfo {
  const PersonInfo({
    required this.id,
    required this.name,
    required this.count,
    required this.cover,
    required this.photos,
  });
  final String id;
  final String name;
  final int count;
  final FaceRef cover;
  final List<int> photos;

  bool get named => name.isNotEmpty;

  PersonInfo withCover(FaceRef c) => PersonInfo(id: id, name: name, count: count, cover: c, photos: photos);

  factory PersonInfo.from(Map m) => PersonInfo(
    id: m['id'] as String,
    name: (m['name'] as String?) ?? '',
    count: (m['count'] as num).toInt(),
    cover: FaceRef.from(m['cover'] as Map),
    photos: List<int>.from(m['photos'] as List),
  );
}

class SameQuestion {
  const SameQuestion(this.group, this.person, this.a, this.b);
  final String group, person;
  final FaceRef a, b;
}

class PeopleSummary {
  const PeopleSummary(this.people, this.groups, this.questions);
  final List<PersonInfo> people;
  final List<PersonInfo> groups;
  final List<SameQuestion> questions;
  static const empty = PeopleSummary([], [], []);

  factory PeopleSummary.from(Map m) => PeopleSummary(
    [for (final p in (m['people'] as List? ?? const [])) PersonInfo.from(p as Map)],
    [for (final p in (m['groups'] as List? ?? const [])) PersonInfo.from(p as Map)],
    [
      for (final q in (m['questions'] as List? ?? const []))
        SameQuestion(
          (q as Map)['group'] as String,
          q['person'] as String,
          FaceRef.from(q['a'] as Map),
          FaceRef.from(q['b'] as Map),
        ),
    ],
  );

  /// The same people with the profile photos the user chose in place of the
  /// automatic ones.
  PeopleSummary withCovers(Map<String, FaceRef> chosen) {
    if (chosen.isEmpty) return this;
    List<PersonInfo> swap(List<PersonInfo> l) => [
      for (final p in l) chosen[p.id] == null ? p : p.withCover(chosen[p.id]!),
    ];
    return PeopleSummary(swap(people), groups, questions);
  }

  PersonInfo? byId(String id) {
    for (final p in [...people, ...groups]) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// A named person whose name is in [text] (also with a Hebrew prefix like
  /// ש, ו, ה, ל, ב, מ, של), and [text] without it.
  (PersonInfo, String)? nameIn(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    for (final p in people) {
      final name = p.name.trim();
      if (name.isEmpty) continue;
      final parts = name.split(RegExp(r'\s+'));
      for (var i = 0; i + parts.length <= words.length; i++) {
        var ok = true;
        for (var j = 0; j < parts.length; j++) {
          var w = words[i + j];
          if (j == 0) {
            for (final pre in const ['של', 'ש', 'ו', 'ה', 'ל', 'ב', 'מ']) {
              if (w != parts[0] && w.startsWith(pre) && w.substring(pre.length) == parts[0]) w = parts[0];
            }
          }
          if (w != parts[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          final rest = [
            ...words.sublist(0, i),
            ...words.sublist(i + parts.length),
          ].where((w) => w != 'של' && w != 'עם').join(' ');
          return (p, rest);
        }
      }
    }
    return null;
  }
}

/// Round face pictures, cached.
class FaceCache {
  FaceCache._();
  static final instance = FaceCache._();
  // ignore: prefer_collection_literals
  final _cache = LinkedHashMap<String, Uint8List>();
  final _loading = <String, Future<Uint8List?>>{};

  Uint8List? peek(FaceRef f) => _cache[f.key];

  Future<Uint8List?> get(FaceRef f) {
    final hit = _cache[f.key];
    if (hit != null) return Future.value(hit);
    return _loading[f.key] ??= Native.faceCrop(f.photo, f.box, 192).catchError((_) => null).then((b) {
      _loading.remove(f.key);
      if (b != null) {
        _cache[f.key] = b;
        while (_cache.length > 300) {
          _cache.remove(_cache.keys.first);
        }
      }
      return b;
    });
  }
}

class FaceAvatar extends StatefulWidget {
  const FaceAvatar(this.face, {super.key, this.size = 64});
  final FaceRef face;
  final double size;

  @override
  State<FaceAvatar> createState() => _FaceAvatarState();
}

class _FaceAvatarState extends State<FaceAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FaceAvatar old) {
    super.didUpdateWidget(old);
    if (old.face.key != widget.face.key) _load();
  }

  void _load() {
    final f = widget.face;
    _bytes = FaceCache.instance.peek(f);
    if (_bytes != null) return;
    FaceCache.instance.get(f).then((b) {
      if (mounted && widget.face.key == f.key && b != null) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = _bytes;
    return ClipOval(
      child: SizedBox.square(
        dimension: widget.size,
        child: b == null
            ? ColoredBox(
                color: cs.surfaceContainerHighest,
                child: Icon(Icons.person_rounded, color: cs.onSurfaceVariant, size: widget.size * 0.5),
              )
            : Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
  }
}
