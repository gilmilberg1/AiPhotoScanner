import 'dart:convert';

enum Kin {
  parent('הורה', 1),
  child('בן או בת', -1),
  partner('בני זוג', 0),
  sibling('אחים', 0),
  grandparent('סבא או סבתא', 2),
  grandchild('נכד או נכדה', -2),
  other('קשר אחר', 0);

  const Kin(this.label, this.delta);
  final String label;
  // Number of generations below the source, used only for layout.
  final int delta;
  Kin get reverse => switch (this) {
    parent => child,
    child => parent,
    grandparent => grandchild,
    grandchild => grandparent,
    _ => this,
  };
}

typedef Tie = ({String from, String to, Kin kin});

class Family {
  static const key = 'family.v1';
  const Family({this.me, this.ties = const []});
  final String? me;
  final List<Tie> ties;

  Family identify(String? id) => Family(me: id, ties: ties);
  Kin? relation(String a, String b) {
    for (final t in ties) {
      if (t.from == a && t.to == b) return t.kin;
      if (t.from == b && t.to == a) return t.kin.reverse;
    }
    return null;
  }

  Family edit(String a, String b, Kin? kin) {
    if (a == b || a.isEmpty || b.isEmpty) throw ArgumentError('Invalid pair');
    final updated = Family(
      me: me,
      ties: [
        for (final t in ties)
          if (!(t.from == a && t.to == b || t.from == b && t.to == a)) t,
        if (kin != null) (from: a, to: b, kin: kin),
      ],
    );
    updated.levels();
    return updated;
  }

  // Anchor each connected component at its oldest generation. A second
  // path to a person must give the same level. "Other" adds no constraint.
  Map<String, int> levels() {
    final neighbors = <String, List<(String, int)>>{};
    for (final t in ties) {
      if (t.kin == Kin.other) continue;
      (neighbors[t.from] ??= []).add((t.to, t.kin.delta));
      (neighbors[t.to] ??= []).add((t.from, -t.kin.delta));
    }
    final result = <String, int>{};
    for (final start in neighbors.keys) {
      if (result.containsKey(start)) continue;
      final queue = [start];
      var min = 0;
      result[start] = 0;
      for (var i = 0; i < queue.length; i++) {
        final a = queue[i];
        for (final (b, d) in neighbors[a]!) {
          final level = result[a]! + d;
          if (result.containsKey(b)) {
            if (result[b] != level) throw const FormatException('Conflicting generations');
            continue;
          }
          if (level < min) min = level;
          result[b] = level;
          queue.add(b);
        }
      }
      for (final id in queue) {
        result[id] = result[id]! - min;
      }
    }
    return result;
  }

  String encode() => jsonEncode({
    'me': me,
    'ties': [
      for (final t in ties) [t.from, t.to, t.kin.name],
    ],
  });
  factory Family.decode(String? raw) {
    if (raw == null) return const Family();
    final data = jsonDecode(raw) as Map;
    final f = Family(
      me: data['me'] as String?,
      ties: [
        for (final t in data['ties'] as List)
          (from: t[0] as String, to: t[1] as String, kin: Kin.values.byName(t[2] as String)),
      ],
    );
    f.levels();
    return f;
  }
}
