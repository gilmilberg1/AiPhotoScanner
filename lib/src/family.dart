import 'package:flutter/foundation.dart';
import 'dart:convert';

enum Kin {
  parent('הורה', 1),
  child('בן או בת', -1),
  partner('בני זוג', 0),
  sibling('אחים', 0),
  grandparent('סבא או סבתא', 2),
  grandchild('נכד או נכדה', -2),
  aunt('דוד או דודה', 1),
  niece('אחיין או אחיינית', -1),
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
    aunt => niece,
    niece => aunt,
    _ => this,
  };
}

typedef Tie = ({String from, String to, Kin kin});

class Family {
  static const key = 'family.v1';
  const Family({this.me, this.ties = const [], this.declined = const {}});
  final String? me;
  final List<Tie> ties;
  final Set<String> declined;

  static String pair(String parent, String child) => jsonEncode([parent, child]);
  Family decline(String parent, String child) =>
      Family(me: me, ties: ties, declined: {...declined, pair(parent, child)});

  Map<String, Kin> neighbors(String id) => {
    for (final t in ties)
      if (t.from == id) t.to: t.kin else if (t.to == id) t.from: t.kin.reverse,
  };

  // Values describe the other person relative to the selected person.
  // Only use explicit parentage and siblings, never assume shared parents.
  Map<String, Kin> relatives(String id) {
    final direct = neighbors(id);
    final result = {for (final e in direct.entries) e.key: e.value.reverse};
    for (final e in direct.entries) {
      for (final next in neighbors(e.key).entries) {
        if (next.key == id || result.containsKey(next.key)) continue;
        final k = switch ((e.value, next.value)) {
          (Kin.parent, Kin.parent) => Kin.grandchild,
          (Kin.child, Kin.child) => Kin.grandparent,
          (Kin.child, Kin.parent) => Kin.sibling,
          (Kin.child, Kin.sibling) => Kin.aunt,
          (Kin.sibling, Kin.parent) => Kin.niece,
          _ => null,
        };
        if (k != null) result[next.key] = k;
      }
    }
    // Half-siblings through a shared parent may have children too.
    for (final entry in result.entries.toList()) {
      if (entry.value == Kin.sibling) {
        for (final e in neighbors(entry.key).entries) {
          if (e.value == Kin.parent && e.key != id) result.putIfAbsent(e.key, () => Kin.niece);
        }
      }
      if (entry.value == Kin.parent) {
        for (final e in neighbors(entry.key).entries) {
          if (e.value != Kin.child) continue;
          for (final child in neighbors(e.key).entries) {
            if (child.value == Kin.parent && child.key != entry.key && child.key != id) {
              result.putIfAbsent(child.key, () => Kin.aunt);
            }
          }
        }
      }
    }
    return result;
  }

  // Return proposed parent -> child edges in either order of data entry.
  List<(String, String)> suggestions() {
    final found = <(String, String)>{};
    for (final t in ties) {
      if (t.kin != Kin.partner && t.kin != Kin.sibling) continue;
      for (final (a, b) in [(t.from, t.to), (t.to, t.from)]) {
        for (final e in neighbors(a).entries) {
          final couple = t.kin == Kin.partner;
          if (e.value != (couple ? Kin.parent : Kin.child)) continue;
          final (p, c) = couple ? (b, e.key) : (e.key, b);
          if (p != c && relation(p, c) == null && !declined.contains(pair(p, c))) found.add((p, c));
        }
      }
    }
    return found.toList();
  }

  Family identify(String? id) => Family(me: id, ties: ties, declined: declined);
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
      declined: {
        ...declined,
        if (kin == null && relation(a, b) == Kin.parent) pair(a, b),
        if (kin == null && relation(a, b) == Kin.child) pair(b, a),
      },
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
    'declined': declined.toList(),
    'ties': [
      for (final t in ties) [t.from, t.to, t.kin.name],
    ],
  });
  factory Family.decode(String? raw) {
    if (raw == null) return const Family();
    final data = jsonDecode(raw) as Map;
    final f = Family(
      declined: Set<String>.from(data['declined'] as List? ?? []),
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


/// Bumped whenever a screen other than the family tree saves the tree, so an
/// open tree reloads instead of later saving over the change with its old copy.
final familyRevision = ValueNotifier<int>(0);
