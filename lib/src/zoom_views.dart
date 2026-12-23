// The gallery zoomed out: years as big cards, and months as a grid of
// covers. Pinch together to go out, apart to come back in.

import 'package:flutter/material.dart';

import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'model.dart';
import 'shell.dart';
import 'thumbs.dart';
import 'ui.dart';

/// A good cover for a set of photos: from the camera, with people if possible.
int coverFor(List<int> ids) {
  final a = model.analysis;
  if (ids.isEmpty) return -1;
  final mid = ids.length ~/ 2;
  if (a == null) return ids[mid];
  int? plain;
  for (var k = 0; k < ids.length && k < 60; k++) {
    final i = (mid + (k.isEven ? k ~/ 2 : -(k + 1) ~/ 2)).clamp(0, ids.length - 1);
    final r = a.row(ids[i]);
    if (r == null) continue;
    if (a.isScreenshot(r) || a.isWhatsApp(r) || a.badKind(r) != null) continue;
    plain ??= ids[i];
    if (a.faces[r] > 0) return ids[i];
  }
  return plain ?? ids[mid];
}

class Span {
  Span(this.year, this.month, this.ids);
  final int year;
  final int month; // 0 for a whole year
  final List<int> ids;
}

/// Photos grouped by year and month, newest first.
(List<Span> years, List<Span> months) spans(List<int> ids, List<int> dates) {
  final months = <Span>[];
  final years = <Span>[];
  if (ids.length != dates.length) return (years, months);
  for (var i = 0; i < ids.length; i++) {
    if (dates[i] <= 0) continue;
    final d = DateTime.fromMillisecondsSinceEpoch(dates[i]);
    if (months.isEmpty || months.last.year != d.year || months.last.month != d.month) {
      months.add(Span(d.year, d.month, []));
    }
    months.last.ids.add(ids[i]);
    if (years.isEmpty || years.last.year != d.year) years.add(Span(d.year, 0, []));
    years.last.ids.add(ids[i]);
  }
  return (years, months);
}

/// Year cards: one big cover each.
List<Widget> yearSlivers(BuildContext context, List<Span> years, ValueChanged<int> onYear) {
  final t = Theme.of(context).textTheme;
  return [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.l),
      // One card to a row upright; on its side, two or three.
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 420,
          mainAxisSpacing: Gap.m,
          crossAxisSpacing: Gap.m,
          childAspectRatio: 1.35,
        ),
        itemCount: years.length,
        itemBuilder: (context, i) {
          final y = years[i];
          final monthsIn = y.ids.map((id) => model.dateOf(id)?.month).toSet().length;
          final small = <int>[];
          for (var k = 1; k <= 3 && y.ids.length > 4; k++) {
            small.add(y.ids[(y.ids.length * k / 4).floor()]);
          }
          return SizedBox.expand(
            child: Material(
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onYear(y.year),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(tag: 'year-${y.year}', child: PhotoThumb(coverFor(y.ids))),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.center,
                          colors: [Color(0xCC000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: 20,
                      bottom: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${y.year}',
                            style: t.displaySmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${count(y.ids.length)} תמונות · $monthsIn ${monthsIn == 1 ? 'חודש' : 'חודשים'}',
                            style: t.bodyMedium?.copyWith(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    if (small.isNotEmpty)
                      PositionedDirectional(
                        end: 14,
                        top: 14,
                        child: Row(
                          children: [
                            for (final id in small)
                              Container(
                                width: 40,
                                height: 40,
                                margin: const EdgeInsetsDirectional.only(start: 4),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.white, width: 1.5),
                                ),
                                child: ClipRRect(borderRadius: BorderRadius.circular(8.5), child: PhotoThumb(id)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  ];
}

/// Month covers, two to a row, with the year above each year's months.
List<Widget> monthSlivers(BuildContext context, List<Span> months, {int? onlyYear}) {
  final t = Theme.of(context).textTheme;
  final cs = Theme.of(context).colorScheme;
  final now = DateTime.now();
  final out = <Widget>[];
  var start = 0;
  final shown = onlyYear == null ? months : months.where((s) => s.year == onlyYear).toList();
  while (start < shown.length) {
    final year = shown[start].year;
    var end = start;
    while (end < shown.length && shown[end].year == year) {
      end++;
    }
    final block = shown.sublist(start, end);
    out.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
          child: Text('$year', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        ),
      ),
    );
    out.add(
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.l),
        sliver: SliverGrid(
          // Two to a row upright, more on its side.
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 200,
            mainAxisSpacing: Gap.m,
            crossAxisSpacing: Gap.m,
            childAspectRatio: 0.82,
          ),
          delegate: SliverChildBuilderDelegate((context, i) {
            final s = block[i];
            return InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MonthPage(span: s))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox.expand(child: PhotoThumb(coverFor(s.ids))),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Text(
                      year == now.year ? hebrewMonths[s.month - 1] : '${hebrewMonths[s.month - 1]} $year',
                      style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Text(
                      '${count(s.ids.length)} תמונות',
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            );
          }, childCount: block.length),
        ),
      ),
    );
    start = end;
  }
  out.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
  return out;
}

/// One month's photos by day.
class MonthPage extends StatelessWidget {
  const MonthPage({super.key, required this.span});
  final Span span;

  @override
  Widget build(BuildContext context) {
    final ids = span.ids;
    final dates = [for (final id in ids) model.dateOf(id)?.millisecondsSinceEpoch ?? 0];
    return Scaffold(
      body: ListenableBuilder(
        listenable: model,
        builder: (context, _) => PinchColumns(
          child: CustomScrollView(
            slivers: [
              if (model.selecting)
                SelectionBar(ids: ids)
              else
                SliverAppBar(
                  pinned: true,
                  title: Text('${hebrewMonths[span.month - 1]} ${span.year}'),
                  actions: [
                    IconButton(
                      tooltip: 'בחירה',
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      onPressed: () => model.startSelecting(),
                    ),
                  ],
                ),
              ...photoGrid(context, ids, dates: dates, headings: GridHeadings.days),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "שנים · חודשים · הכל" as a glass pill with a glowing slider.
class LevelSwitch extends StatelessWidget {
  const LevelSwitch({super.key, required this.level, required this.onChanged});
  final int level;
  final ValueChanged<int> onChanged;

  static const labels = ['שנים', 'חודשים', 'הכל'];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x1FFFFFFF), Color(0x0AFFFFFF)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x55CDBDFF)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / labels.length;
          return Stack(
            children: [
              AnimatedPositionedDirectional(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutBack,
                start: w * level,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Aurora.lilac, Color(0xFFA68BFF)]),
                    borderRadius: BorderRadius.circular(19),
                    boxShadow: [BoxShadow(color: Aurora.violet.withValues(alpha: 0.55), blurRadius: 14)],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(19),
                        onTap: () => onChanged(i),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: TextStyle(
                              fontFamily: 'Heebo',
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: i == level ? const Color(0xFF1B1238) : Aurora.muted,
                            ),
                            child: Text(labels[i]),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
