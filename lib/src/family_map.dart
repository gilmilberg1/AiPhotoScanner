import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'family.dart';

const rose = Color(0xffff63b7),
    violet = Color(0xffbe98ff),
    gold = Color(0xffffce67),
    mint = Color(0xff51efed),
    blue = Color(0xff689fff),
    peach = Color(0xffff9960);
Color kinColor(Kin? k) => switch (k) {
  Kin.partner => rose,
  Kin.sibling => mint,
  Kin.parent => blue,
  Kin.grandparent || Kin.grandchild => gold,
  Kin.aunt || Kin.niece => peach,
  _ => violet,
};

typedef Segment = ({Path path, Color color, List<(String, String)> pairs});

class FamilyMap {
  final Map<String, Offset> points = {};
  final Map<String, double> sizes = {};
  final List<Segment> lines = [];
  final Map<Offset, Color> hearts = {};
  final Set<String> branches = {};
  late final Size size;
  late final Map<String, Kin> relatives;
  late final Offset center;
  late final Rect bounds;
  final String? root;
  FamilyMap(
    Family family,
    List<String> ids,
    this.root,
    Set<String> expanded,
    bool all,
    Size viewport, {
    bool focusSelf = false,
    List<String> order = const [],
  }) {
    final known = ids.toSet();
    final f = Family(ties: family.ties.where((t) => known.contains(t.from) && known.contains(t.to)).toList());
    relatives = root == null ? {} : f.relatives(root!);
    // Folded, the tree shows the nuclear family of the person in the middle:
    // partner and children when there are any, otherwise parents and
    // siblings. "כולם" and the branch buttons open the rest.
    final household = relatives.values.any((k) => k == Kin.partner || k == Kin.child);
    final core = <String>{
      ?root,
      for (final e in relatives.entries)
        if (household
            ? e.value == Kin.partner || e.value == Kin.child
            : e.value == Kin.parent || e.value == Kin.sibling)
          e.key,
    };
    final visible = {...core};
    if (all || root == null || core.length < 2) visible.addAll(ids);
    final queue = visible.toList();
    for (int i = 0; i < queue.length; i++) {
      final a = queue[i];
      final more = f.neighbors(a).keys.where((b) => !core.contains(b));
      if (expanded.contains(a) || more.any((b) => !visible.contains(b))) {
        branches.add(a);
        if (expanded.contains(a)) {
          for (final b in more) {
            if (visible.add(b)) queue.add(b);
          }
        }
      }
    }
    final levels = f.levels();
    final rows = <int, List<String>>{};
    final loose = <String>[];
    for (final id in visible) {
      final k = relatives[id];
      sizes[id] = id == root
          ? 76
          : switch (k) {
              Kin.partner => 76,
              Kin.child => 68,
              Kin.parent => 50,
              Kin.sibling => 46,
              Kin.grandparent || Kin.grandchild => 42,
              Kin.aunt || Kin.niece => 38,
              _ => 52,
            };
      if (id != root && !levels.containsKey(id) && k == null) {
        loose.add(id);
        continue;
      }
      (rows[(levels[id] ?? 0) - (levels[root] ?? 0)] ??= []).add(id);
    }
    final columns = math.max(3, (viewport.width / 90).floor());
    for (int i = 0; i < loose.length; i += columns) {
      rows[(rows.keys.fold(0, math.max)) + 1] = loose.skip(i).take(columns).toList();
    }
    final width = math.max(viewport.width, rows.values.fold(0.0, (w, r) => math.max(w, r.length * 104.0 + 44)));
    final parentsOf = <String, List<String>>{};
    for (final t in f.ties) {
      if (t.kin == Kin.parent) (parentsOf[t.to] ??= []).add(t.from);
      if (t.kin == Kin.child) (parentsOf[t.from] ??= []).add(t.to);
    }
    final rank = {for (final (i, id) in order.indexed) id: i};
    double y = 65;
    for (final level in rows.keys.toList()..sort()) {
      final row = rows[level]!;
      // Keep each child under its own parents, and a partner beside the
      // person they married; the order the user dragged breaks ties.
      final spread = row.length == 2 ? 124.0 : 104.0;
      final keys = <String, double>{};
      final married = <String, String>{};
      for (final id in row) {
        final placed = [for (final p in parentsOf[id] ?? const <String>[]) ?points[p]?.dx];
        if (placed.isNotEmpty) keys[id] = placed.reduce((a, b) => a + b) / placed.length;
      }
      for (final (i, id) in row.indexed) {
        if (keys.containsKey(id)) continue;
        final partner = row.where((b) => keys.containsKey(b) && f.relation(id, b) == Kin.partner).firstOrNull;
        if (partner != null) married[id] = partner;
        keys[id] = partner != null ? keys[partner]! : (i - (row.length - 1) / 2) * spread + width / 2;
      }
      final before = [...row];
      row.sort((a, b) {
        final c = keys[a]!.compareTo(keys[b]!);
        if (c != 0) return c;
        final r = (rank[a] ?? 1 << 30).compareTo(rank[b] ?? 1 << 30);
        return r != 0 ? r : before.indexOf(a).compareTo(before.indexOf(b));
      });
      for (final e in married.entries) {
        if (e.key == root || e.value == root) continue;
        row.remove(e.key);
        final at = row.indexOf(e.value);
        final left = (rank[e.key] ?? 1 << 30) < (rank[e.value] ?? 1 << 30);
        row.insert(left ? at : at + 1, e.key);
      }
      final manual = root != null && rank.containsKey(root);
      if (row.contains(root) && !manual) {
        row.remove(root);
        final spouse = row.where((a) => relatives[a] == Kin.partner).firstOrNull;
        if (spouse != null) row.remove(spouse);
        row.insertAll(row.length ~/ 2, [?spouse, root!]);
      } else if (row.contains(root)) {
        final spouse = row.where((a) => relatives[a] == Kin.partner).firstOrNull;
        if (spouse != null && (row.indexOf(spouse) - row.indexOf(root!)).abs() != 1) {
          row.remove(spouse);
          row.insert(row.indexOf(root!), spouse);
        }
      }
      final step = row.length == 2 ? 124.0 : 104.0;
      double rowCenter = width / 2;
      if (level == 1 && root != null && row.every((id) => relatives[id] == Kin.child)) {
        final partner = relatives.keys
            .where((id) => relatives[id] == Kin.partner && row.every((c) => f.relation(id, c) == Kin.parent))
            .firstOrNull;
        if (partner != null) {
          final margin = (row.length - 1) * step / 2 + 46;
          rowCenter = ((points[root]!.dx + points[partner]!.dx) / 2).clamp(margin, width - margin);
        }
      }
      for (final (i, id) in row.indexed) {
        points[id] = Offset(rowCenter + (i - (row.length - 1) / 2) * step, y);
      }
      y += 149;
    }
    size = Size(width, math.max(viewport.height, y - 5));
    center = points[root] ?? Offset(width / 2, math.min(size.height, viewport.height) / 2);
    // What is actually drawn: bubbles, the branch buttons above them and the
    // names and labels under them. The camera centres on this, not on the
    // canvas, which is at least a screen tall and wide.
    bounds = points.isEmpty
        ? Offset.zero & size
        : points.entries
              .map(
                (e) => Rect.fromLTRB(
                  e.value.dx - 52,
                  e.value.dy - 56,
                  e.value.dx + 52,
                  e.value.dy + sizes[e.key]! / 2 + 48,
                ),
              )
              .reduce((a, b) => a.expandToInclude(b));
    connect(f);
  }
  void add(Offset a, Offset b, Color color, List<(String, String)> pairs) {
    final path = Path()..moveTo(a.dx, a.dy);
    final mid = (a.dy + b.dy) / 2;
    if ((a.dy - b.dy).abs() < 1) {
      final lift = (a.dx - b.dx).abs() > 140 ? 85.0 : 0.0;
      path.cubicTo(a.dx, a.dy - lift, b.dx, b.dy - lift, b.dx, b.dy);
    } else {
      path.cubicTo(a.dx, mid, b.dx, mid, b.dx, b.dy);
    }
    lines.add((path: path, color: color, pairs: pairs));
  }

  void connect(Family f) {
    final parents = <String, List<String>>{};
    final visible = f.ties.where((t) => points.containsKey(t.from) && points.containsKey(t.to));
    for (final t in visible) {
      if (t.kin == Kin.parent || t.kin == Kin.child) {
        final (p, c) = t.kin == Kin.parent ? (t.from, t.to) : (t.to, t.from);
        (parents[c] ??= []).add(p);
      }
    }
    for (final t in visible) {
      final a = t.from, b = t.to;
      if (t.kin == Kin.parent || t.kin == Kin.child) continue;
      if (t.kin == Kin.sibling && (parents[a] ?? []).any((p) => parents[b]?.contains(p) ?? false)) continue;
      final start = points[a]!, end = points[b]!;
      add(start, end, kinColor(t.kin), [(a, b)]);
      if (t.kin == Kin.partner) hearts[lines.last.path.midpoint] = rose;
    }
    final groups = <(String, String?), List<String>>{};
    for (final e in parents.entries) {
      final remaining = e.value..sort();
      while (remaining.isNotEmpty) {
        final p = remaining.removeAt(0);
        final partner = remaining.where((b) => f.relation(p, b) == Kin.partner).firstOrNull;
        if (partner != null) remaining.remove(partner);
        (groups[(p, partner)] ??= []).add(e.key);
      }
    }
    for (final entry in groups.entries) {
      final (p, q) = entry.key;
      final ps = [p, ?q];
      final kids = entry.value;
      final start = q == null
          ? points[p]!
          : lines.firstWhere((l) => l.pairs.any((pair) => pair == (p, q) || pair == (q, p))).path.midpoint;
      final fork = Offset(start.dx, points[p]!.dy + 83);
      final color = ps.contains(root)
          ? violet
          : ps.any((id) => relatives[id] == Kin.grandparent)
          ? gold
          : kids.contains(root)
          ? blue
          : peach;
      add(start, fork, color, [
        for (final a in ps)
          for (final b in kids) (a, b),
      ]);
      for (final b in kids) {
        final shade = relatives[b] == Kin.sibling ? mint : color;
        add(fork, points[b]!, shade, [for (final a in ps) (a, b)]);
      }
      if (ps.contains(root) || q != null) hearts[fork] = violet;
    }
  }

  List<(String, String)> hit(Offset point) {
    for (final line in lines) {
      if (line.color == rose && (line.path.midpoint - point).distance < 10) return line.pairs;
    }
    double best = 15;
    var found = <(String, String)>[];
    for (final l in lines) {
      for (final metric in l.path.computeMetrics()) {
        for (double i = 0; i <= metric.length; i += 3) {
          final d = (metric.getTangentForOffset(i)!.position - point).distance;
          if (d < best) {
            best = d;
            found = l.pairs;
          }
        }
      }
    }
    return found;
  }
}

extension on Path {
  Offset get midpoint {
    final m = computeMetrics().first;
    return m.getTangentForOffset(m.length / 2)!.position;
  }
}

class FamilyThreads extends CustomPainter {
  final FamilyMap map;
  final double progress;
  FamilyThreads(this.map, this.progress);
  @override
  void paint(Canvas canvas, Size size) {
    for (final l in map.lines) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..color = l.color.withValues(alpha: .55)
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawPath(l.path, paint);
      canvas.drawPath(
        l.path,
        paint
          ..maskFilter = null
          ..strokeWidth = 1.85
          ..color = l.color,
      );
      if (progress < 1 && l.pairs.any((pair) => pair.$1 == map.root || pair.$2 == map.root)) {
        final metric = l.path.computeMetrics().first;
        final pos = metric.getTangentForOffset(metric.length * progress)!.position;
        canvas.drawCircle(pos, 2.5, Paint()..color = Colors.white.withValues(alpha: math.sin(progress * math.pi)));
      }
    }
    for (final e in map.hearts.entries) {
      canvas.drawCircle(
        e.key,
        7,
        Paint()
          ..color = e.value
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      final heart = Path()
        ..moveTo(0, 7)
        ..cubicTo(-17, -4, -6, -12, 0, -5)
        ..cubicTo(6, -12, 17, -4, 0, 7)
        ..close();
      canvas.drawPath(heart.shift(e.key), Paint()..color = e.value);
    }
  }

  @override
  bool shouldRepaint(FamilyThreads old) => old.map != map || old.progress != progress;
}
