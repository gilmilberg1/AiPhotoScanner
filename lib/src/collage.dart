// The photos tab's days, laid out like a scrapbook: a day name in soft
// italic, then the day's photos in small groups, a big one beside smaller
// ones, slightly turned, with a shadow and the time (and who is in it).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'obsidian.dart';

/// Where one photo goes in a group: left, top, width, height (fractions of
/// the width), its turn, and where its caption goes (if any).
class _Spot {
  const _Spot(this.x, this.y, this.w, this.h, this.turn, {this.caption});
  final double x, y, w, h, turn;
  final Offset? caption;
}

class _Template {
  const _Template(this.height, this.spots);
  final double height;
  final List<_Spot> spots;
}

// Sizes follow gil's design: a big photo with two small ones over its
// corner, then a big one with three around it and captions beside them.
const _three = _Template(0.56, [
  _Spot(0.03, 0.02, 0.66, 0.44, -0.008),
  _Spot(0.64, 0.05, 0.32, 0.23, 0.05),
  _Spot(0.56, 0.32, 0.28, 0.18, -0.045),
]);
const _four = _Template(0.62, [
  _Spot(0.03, 0.02, 0.47, 0.32, -0.006),
  _Spot(0.75, 0.075, 0.23, 0.195, 0.035, caption: Offset(0.68, 0.29)),
  _Spot(0.535, 0.16, 0.235, 0.3, -0.025, caption: Offset(0.47, 0.04)),
  _Spot(0.25, 0.375, 0.26, 0.17, 0.012, caption: Offset(0.02, 0.38)),
]);
const _two = _Template(0.46, [
  _Spot(0.03, 0.02, 0.56, 0.37, -0.012),
  _Spot(0.63, 0.1, 0.32, 0.23, 0.035, caption: Offset(0.6, 0.36)),
]);
const _one = _Template(0.44, [_Spot(0.03, 0.02, 0.62, 0.4, -0.012, caption: Offset(0.7, 0.05))]);

/// The groups a day's photos are cut into.
List<(int, _Template)> _groups(int n) {
  final out = <(int, _Template)>[];
  var i = 0, k = 0;
  while (i < n) {
    final left = n - i;
    final t = left == 1
        ? _one
        : left == 2
        ? _two
        : (left == 5 || k.isEven ? _three : _four);
    final take = math.min(t.spots.length, left);
    out.add((i, t));
    i += take;
    k++;
  }
  return out;
}

/// Slivers for [ids] by day ([dates] in the same order, milliseconds). The
/// flow line comes in at [flowFrom] (a fraction of the width) from above.
List<Widget> dayCollage(BuildContext context, List<int> ids, List<int> dates, {double? flowFrom}) {
  if (ids.isEmpty || dates.length != ids.length) return const [];
  final now = DateTime.now();
  final out = <Widget>[];
  final names = _peopleIn();
  var start = 0;
  while (start < ids.length) {
    final d = DateTime.fromMillisecondsSinceEpoch(dates[start]);
    var end = start + 1;
    while (end < ids.length) {
      final e = DateTime.fromMillisecondsSinceEpoch(dates[end]);
      if (e.year != d.year || e.month != d.month || e.day != d.day) break;
      end++;
    }
    out.add(
      SliverToBoxAdapter(
        child: FlowDayHeading(shortDayLabel(d, now), first: start == 0, fromX: flowFrom),
      ),
    );
    final from = start;
    final groups = _groups(end - start);
    out.add(
      SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (context, g) => _Block(
          ids: ids,
          dates: dates,
          from: from + groups[g].$1,
          to: end,
          template: groups[g].$2,
          names: names,
          last: end == ids.length && g == groups.length - 1,
          seed: g,
        ),
      ),
    );
    start = end;
  }
  return out;
}

Map<int, String> _namesCache = const {};
Object? _namesFor;

/// For each photo, the names of the people in it.
Map<int, String> _peopleIn() {
  final people = model.people.people;
  if (identical(_namesFor, people)) return _namesCache;
  final out = <int, List<String>>{};
  for (final p in people) {
    if (!p.named) continue;
    for (final id in p.photos) {
      out.putIfAbsent(id, () => []).add(p.name.split(' ').first);
    }
  }
  _namesFor = people;
  return _namesCache = {for (final e in out.entries) e.key: e.value.take(2).join(' ו')};
}

class _Block extends StatelessWidget {
  const _Block({
    required this.ids,
    required this.dates,
    required this.from,
    required this.to,
    required this.template,
    required this.names,
    required this.last,
    required this.seed,
  });
  final List<int> ids, dates;
  final int from, to;
  final _Template template;
  final Map<int, String> names;
  final bool last;
  final int seed;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: RiverSide(last: last, seed: seed),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 32, 0),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final n = math.min(template.spots.length, to - from);
            final children = <Widget>[];
            final captions = <Widget>[];
            for (var k = 0; k < n; k++) {
              final s = template.spots[k];
              final index = from + k;
              children.add(
                Positioned(
                  left: s.x * w,
                  top: s.y * w,
                  width: s.w * w,
                  height: s.h * w,
                  child: Transform.rotate(
                    angle: s.turn,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: const [
                          BoxShadow(color: Color(0xCC000000), blurRadius: 18, offset: Offset(0, 8)),
                          BoxShadow(color: Color(0x1FA890D8), blurRadius: 16),
                        ],
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: const Color(0x26F4F1EC), width: 0.6),
                      ),
                      child: PhotoTile(ids: ids, index: index, radius: 11, sharp: s.w > 0.45),
                    ),
                  ),
                ),
              );
              final c = s.caption;
              if (c != null) {
                final t = DateTime.fromMillisecondsSinceEpoch(dates[index]);
                final who = names[ids[index]];
                captions.add(
                  Positioned(
                    left: c.dx * w,
                    top: c.dy * w,
                    width: 0.2 * w,
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t.hour}:${t.minute.toString().padLeft(2, '0')}',
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                              fontFamily: 'Heebo',
                              fontSize: 11.5,
                              color: Obsidian.muted,
                              height: 1.3,
                            ),
                          ),
                          if (who != null)
                            Text(
                              who,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Heebo',
                                fontSize: 11.5,
                                color: Obsidian.muted,
                                height: 1.3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }
            }
            final h = template.height * w;
            return SizedBox(
              height: h,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(clipBehavior: Clip.none, children: [...captions, ...children]),
              ),
            );
          },
        ),
      ),
    );
  }
}
