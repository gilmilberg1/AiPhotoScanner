// The photos tab's days, laid out like a scrapbook: a day name in soft
// italic, then the day's photos in small groups, a big one beside smaller
// ones, slightly turned, with a shadow and the time (and who is in it).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'model.dart';

/// Where one photo goes in a group: left, top, width, height (fractions of
/// the width), its turn, and where its caption goes (if any).
class _Spot {
  const _Spot(this.x, this.y, this.w, this.h, this.turn, {this.caption, this.alignEnd = false});
  final double x, y, w, h, turn;
  final Offset? caption;
  final bool alignEnd;
}

class _Template {
  const _Template(this.height, this.spots);
  final double height;
  final List<_Spot> spots;
}

// Sizes follow gil's design: a big photo with two small ones, then a big one
// with three around it and captions beside them.
const _three = _Template(0.7, [
  _Spot(0.0, 0.03, 0.56, 0.38, -0.012, caption: Offset(0.02, 0.45)),
  _Spot(0.66, 0.0, 0.32, 0.22, 0.035, caption: Offset(0.68, 0.24)),
  _Spot(0.62, 0.36, 0.32, 0.22, -0.025, caption: Offset(0.64, 0.6)),
]);
const _four = _Template(0.7, [
  _Spot(0.0, 0.02, 0.5, 0.33, 0, caption: Offset(0.52, 0.05)),
  _Spot(0.7, 0.04, 0.29, 0.22, 0.03, caption: Offset(0.72, 0.3)),
  _Spot(0.46, 0.22, 0.25, 0.3, -0.035, caption: Offset(0.76, 0.42)),
  _Spot(0.25, 0.43, 0.29, 0.22, 0.012, caption: Offset(0.02, 0.46), alignEnd: true),
]);
const _two = _Template(0.52, [
  _Spot(0.02, 0.03, 0.5, 0.34, -0.02, caption: Offset(0.03, 0.41)),
  _Spot(0.57, 0.07, 0.38, 0.28, 0.025, caption: Offset(0.6, 0.39)),
]);
const _one = _Template(0.42, [_Spot(0.04, 0.02, 0.58, 0.38, -0.012, caption: Offset(0.66, 0.08))]);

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

/// Slivers for [ids] by day ([dates] in the same order, milliseconds).
List<Widget> dayCollage(BuildContext context, List<int> ids, List<int> dates) {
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
    out.add(SliverToBoxAdapter(child: DayHeading(dayLabel(d, now))));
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
          last: g == groups.length - 1,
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
  });
  final List<int> ids, dates;
  final int from, to;
  final _Template template;
  final Map<int, String> names;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 22, 0),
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
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 6))],
                    ),
                    child: PhotoTile(ids: ids, index: index, radius: 12, sharp: s.w > 0.45),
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
                      crossAxisAlignment: s.alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${t.hour}:${t.minute.toString().padLeft(2, '0')}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontFamily: 'Heebo', fontSize: 12, color: Aurora.muted),
                        ),
                        if (who != null)
                          Text(
                            who,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Heebo', fontSize: 11.5, color: Aurora.muted),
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
            child: CustomPaint(
              painter: _SideLine(last: last),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Stack(clipBehavior: Clip.none, children: [...captions, ...children]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The thin glowing line that runs down the side of a day.
class _SideLine extends CustomPainter {
  _SideLine({required this.last});
  final bool last;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width + 12, h = size.height;
    final p = Path()
      ..moveTo(x, 0)
      ..cubicTo(x + 5, h * 0.3, x - 5, h * 0.7, x, h);
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Aurora.lilac.withValues(alpha: 0.55),
            Aurora.lilac.withValues(alpha: last ? 0 : 0.4),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_SideLine old) => old.last != last;
}
