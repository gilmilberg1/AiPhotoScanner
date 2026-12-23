import 'shortcuts.dart';
// The photos tab's days, laid out like a scrapbook: a day name in soft
// italic, then the day's photos in small groups, a big one beside smaller
// ones, slightly turned, with a shadow and the time (and who is in it).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'baked.dart';

import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'layout.dart';
import 'obsidian.dart';

/// Where one photo goes in a group, in dp on a phone 360 wide (scaled to the
/// screen): left, top, width, height, its turn, and where its caption goes
/// (its right edge and top), if it has one.
class _Spot {
  const _Spot(this.x, this.y, this.w, this.h, this.turn, {this.captionRight, this.captionTop});
  final double x, y, w, h, turn;
  final double? captionRight, captionTop;
}

class _Template {
  const _Template(this.height, this.spots);
  final double height;
  final List<_Spot> spots;
}

// Measured from gil's design: a big photo with two small ones over its
// corner, then a big one with three around it and captions beside them.
const _three = _Template(150.8, [
  _Spot(23.7, 2.8, 207.9, 139.5, 0),
  _Spot(213.5, 20.8, 99.8, 69.2, 0.079),
  _Spot(193.0, 97.5, 83.8, 57.2, -0.082),
]);
const _four = _Template(182, [
  _Spot(23.7, 2, 150, 100.5, 0),
  _Spot(252.6, 19.5, 83.7, 60.7, 0, captionRight: 310.5, captionTop: 87.2),
  _Spot(183.5, 45.3, 75.4, 94.9, 0, captionRight: 226.1, captionTop: 14.6),
  _Spot(90.7, 113, 83, 56, 0, captionRight: 80.2, captionTop: 111.6),
]);
const _two = _Template(138, [
  _Spot(23.7, 2.8, 180, 120, -0.01),
  _Spot(218, 26, 100, 72, 0.045, captionRight: 318, captionTop: 104),
]);
const _one = _Template(130, [_Spot(23.7, 2.8, 190, 122, 0, captionRight: 300, captionTop: 12)]);

/// The groups a day's photos are cut into.
List<(int, _Template)> _groups(int n) {
  final out = <(int, _Template)>[];
  var i = 0, k = 0;
  while (i < n) {
    final left = n - i;
    final t = switch (left) {
      1 => _one,
      2 => _two,
      3 => _three,
      4 => _four,
      5 => _three,
      _ => k.isEven ? _three : _four,
    };
    out.add((i, t));
    i += math.min(t.spots.length, left);
    k++;
  }
  return out;
}

/// Slivers for [ids] by day ([dates] in the same order, milliseconds). With
/// [fromMemories] the flow line comes down from the memories above.
List<Widget> dayCollage(BuildContext context, List<int> ids, List<int> dates, {bool fromMemories = false}) {
  if (ids.isEmpty || dates.length != ids.length) return const [];
  final now = DateTime.now();
  final names = _peopleIn();
  // One list for every day's heading and blocks. A sliver per day would make
  // the list lay out the first block of every day in the gallery up front,
  // and ask for almost every photo at once.
  final rows = <Widget Function()>[];
  final wide = isLandscape(context);
  final contentWidth = MediaQuery.sizeOf(context).width - (wide ? sideRailWidth : 0);
  var start = 0;
  while (start < ids.length) {
    final d = DateTime.fromMillisecondsSinceEpoch(dates[start]);
    var end = start + 1;
    while (end < ids.length) {
      final e = DateTime.fromMillisecondsSinceEpoch(dates[end]);
      if (e.year != d.year || e.month != d.month || e.day != d.day) break;
      end++;
    }
    final first = start == 0;
    final label = shortDayLabel(d, now);
    final from = start, to = end, day = DateUtils.dateOnly(d);
    final folded = model.foldedDays.contains(day);
    // The select and fold icons show while choosing photos, and on a folded
    // day so it can open again; otherwise the heading keeps its clean look.
    final tools = model.selecting || folded;
    rows.add(
      () => !tools
          ? FlowDayHeading(label, first: first, fromMemories: fromMemories)
          : Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => calendar(context, initial: day),
                  child: FlowDayHeading(label, first: first, fromMemories: fromMemories),
                ),
                PositionedDirectional(
                  end: 4,
                  bottom: 0,
                  child: DayTools(
                    selected: model.selecting && model.selected.containsAll(ids.getRange(from, to)),
                    folded: folded,
                    select: () => model.toggleGroup(ids.getRange(from, to)),
                    fold: () => model.foldDay(day),
                  ),
                ),
              ],
            ),
    );
    if (folded) {
      start = end;
      continue;
    }
    final groups = _groups(end - start);
    // On a phone turned on its side the groups stand side by side, each at
    // its upright size; the line runs down the right of the first in a row.
    final perRow = wide ? math.max(2, (contentWidth / 330).floor()) : 1;
    final rowCount = (groups.length + perRow - 1) ~/ perRow;
    for (var r = 0; r < rowCount; r++) {
      final row = [for (var g = r * perRow; g < math.min(groups.length, (r + 1) * perRow); g++) g];
      final tall = row.map((g) => groups[g].$2.height).reduce(math.max);
      Widget block(int g, {required bool line}) {
        final (offset, template) = groups[g];
        return _Block(
          ids: ids,
          dates: dates,
          from: from + offset,
          to: to,
          template: template,
          names: names,
          last: to == ids.length && r == rowCount - 1,
          fadeIn: from != 0 && r == 0,
          afterHook: from == 0 && r == 0,
          seed: r,
          line: line,
          height: perRow > 1 ? tall : null,
        );
      }

      rows.add(
        () => perRow == 1
            ? block(row.first, line: true)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < perRow; i++)
                    Expanded(child: i < row.length ? block(row[i], line: i == 0) : const SizedBox.shrink()),
                ],
              ),
      );
    }
    start = end;
  }
  return [SliverList.builder(itemCount: rows.length, itemBuilder: (context, i) => rows[i]())];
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
    required this.fadeIn,
    required this.afterHook,
    required this.seed,
    this.line = true,
    this.height,
  });
  final List<int> ids, dates;
  final int from, to;
  final _Template template;
  final Map<int, String> names;
  final bool last, fadeIn, afterHook;
  final int seed;

  /// Whether the flow line runs down this block's right side, and the block's
  /// height when it stands beside a taller one (dp on a phone 360 wide).
  final bool line;
  final double? height;

  static const _caption = TextStyle(fontFamily: 'Heebo', fontSize: 9, color: Obsidian.muted, height: 1.35);

  @override
  Widget build(BuildContext context) {
    final body = LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final k = w / 360;
        final n = math.min(template.spots.length, to - from);
        final children = <Widget>[];
        final captions = <Widget>[];
        for (var i = 0; i < n; i++) {
          final s = template.spots[i];
          final index = from + i;
          children.add(
            Positioned(
              left: s.x * k,
              top: s.y * k,
              width: s.w * k,
              height: s.h * k,
              child: Transform.rotate(
                angle: s.turn,
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0x1FF4F1EC), width: 0.6),
                  ),
                  child: PhotoTile(ids: ids, index: index, radius: 9, sharp: s.w > 160),
                ),
              ),
            ),
          );
          final right = s.captionRight;
          if (right != null) {
            final t = DateTime.fromMillisecondsSinceEpoch(dates[index]);
            final who = names[ids[index]];
            captions.add(
              Positioned(
                right: w - right * k,
                top: s.captionTop! * k,
                width: 84 * k,
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${t.hour}:${t.minute.toString().padLeft(2, '0')}',
                        textDirection: TextDirection.ltr,
                        style: _caption,
                      ),
                      if (who != null) Text(who, maxLines: 2, overflow: TextOverflow.ellipsis, style: _caption),
                    ],
                  ),
                ),
              ),
            );
          }
        }
        return SizedBox(
          height: (height ?? template.height) * k,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The photos' soft shadows, drawn once as a picture for the
                // whole block instead of blurred again on every frame.
                Positioned.fill(child: BakedPaint(margin: 24, painter: _TileShadows(template, n))),
                ...captions,
                ...children,
              ],
            ),
          ),
        );
      },
    );
    if (!line) return body;
    return BakedPaint(
      margin: 12,
      painter: RiverSide(last: last, fadeIn: fadeIn, afterHook: afterHook, seed: seed),
      child: body,
    );
  }
}

/// The shadows under a block's photos: dark below, a little lavender around.
class _TileShadows extends CustomPainter {
  _TileShadows(this.template, this.count);
  final _Template template;
  final int count;

  static final _dark = Paint()
    ..color = const Color(0x64000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.5);
  static final _glow = Paint()
    ..color = const Color(0x1AA890D8)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.5);

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 360;
    for (var i = 0; i < count; i++) {
      final s = template.spots[i];
      final w = s.w * k, h = s.h * k;
      canvas.save();
      canvas.translate(s.x * k + w / 2, s.y * k + h / 2);
      canvas.rotate(s.turn);
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w, height: h),
        const Radius.circular(9),
      );
      canvas.drawRRect(r.shift(const Offset(0, 3)), _dark);
      canvas.drawRRect(r, _glow);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TileShadows old) => !identical(old.template, template) || old.count != count;
}
