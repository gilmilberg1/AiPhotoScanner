// The photo grid used everywhere: square photos edge to edge with thin gaps,
// grouped under day or month headings, with long-press selection.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'format.dart';
import 'model.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'viewer.dart';

/// Opens [ids] full screen at [index], fading in over the grid.
void openPhotos(BuildContext context, List<int> ids, int index) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => Viewer(ids: ids, index: index),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

int gridColumns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return model.columns ?? (width / 120).floor().clamp(3, 8);
}

enum GridHeadings { none, days, months }

/// Slivers for [ids]: headings from [dates] (same order, milliseconds), or one block.
List<Widget> photoGrid(
  BuildContext context,
  List<int> ids, {
  List<int>? dates,
  GridHeadings headings = GridHeadings.none,
  bool selectable = true,
}) {
  if (ids.isEmpty) return const [];
  final columns = gridColumns(context);
  Widget block(int from, int to) => SliverGrid(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: 2,
      crossAxisSpacing: 2,
    ),
    delegate: SliverChildBuilderDelegate(
      (context, i) => PhotoTile(ids: ids, index: from + i, selectable: selectable),
      childCount: to - from,
      addAutomaticKeepAlives: false,
    ),
  );
  if (headings == GridHeadings.none || dates == null || dates.length != ids.length) return [block(0, ids.length)];
  final byMonth = headings == GridHeadings.months || columns >= 6;
  final now = DateTime.now();
  bool same(DateTime a, DateTime b) =>
      byMonth ? a.year == b.year && a.month == b.month : a.year == b.year && a.month == b.month && a.day == b.day;
  final out = <Widget>[];
  var start = 0;
  while (start < ids.length) {
    final d = DateTime.fromMillisecondsSinceEpoch(dates[start]);
    var end = start + 1;
    while (end < ids.length && same(DateTime.fromMillisecondsSinceEpoch(dates[end]), d)) {
      end++;
    }
    out.add(SliverToBoxAdapter(child: GridHeading(byMonth ? monthLabel(d, now) : dayLabel(d, now))));
    out.add(block(start, end));
    start = end;
  }
  return out;
}

class GridHeading extends StatelessWidget {
  const GridHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, 20, Gap.l, 10),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
    );
  }
}

class PhotoTile extends StatelessWidget {
  const PhotoTile({super.key, required this.ids, required this.index, this.selectable = true});
  final List<int> ids;
  final int index;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final id = ids[index];
    final m = model;
    final cs = Theme.of(context).colorScheme;
    final selected = m.selected.contains(id);
    return GestureDetector(
      onTap: () => m.selecting && selectable ? m.toggle(id) : openPhotos(context, ids, index),
      onLongPress: !selectable
          ? null
          : () {
              HapticFeedback.mediumImpact();
              m.selecting ? m.toggle(id) : m.startSelecting(id);
            },
      child: ColoredBox(
        color: selected ? cs.primaryContainer.withValues(alpha: 0.5) : Colors.transparent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPadding(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              padding: EdgeInsets.all(selected ? 10 : 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(selected ? 10 : 0),
                child: Hero(tag: 'photo-$id', child: PhotoThumb(id)),
              ),
            ),
            if (m.selecting && selectable)
              PositionedDirectional(
                top: 6,
                start: 6,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 120),
                  child: selected
                      ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), color: cs.primary, size: 24)
                      : const Icon(
                          Icons.circle_outlined,
                          key: ValueKey(0),
                          color: Colors.white,
                          size: 24,
                          shadows: [Shadow(blurRadius: 6, color: Colors.black54)],
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pinch on a grid: two fingers apart for bigger photos, together for smaller.
class PinchColumns extends StatefulWidget {
  const PinchColumns({super.key, required this.child});
  final Widget child;

  @override
  State<PinchColumns> createState() => _PinchColumnsState();
}

class _PinchColumnsState extends State<PinchColumns> {
  final _pointers = <int, Offset>{};
  double? _start;

  double _spread() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        _pointers[e.pointer] = e.position;
        _start = _pointers.length == 2 ? _spread() : null;
      },
      onPointerMove: (e) {
        if (!_pointers.containsKey(e.pointer)) return;
        _pointers[e.pointer] = e.position;
        final start = _start;
        if (_pointers.length != 2 || start == null || start < 1) return;
        final ratio = _spread() / start;
        final cols = gridColumns(context);
        if (ratio > 1.3 && cols > 2) {
          model.setColumns(cols - 1);
          _start = _spread();
          HapticFeedback.selectionClick();
        } else if (ratio < 0.77 && cols < 8) {
          model.setColumns(cols + 1);
          _start = _spread();
          HapticFeedback.selectionClick();
        }
      },
      onPointerUp: (e) {
        _pointers.remove(e.pointer);
        _start = _pointers.length == 2 ? _spread() : null;
      },
      onPointerCancel: (e) {
        _pointers.remove(e.pointer);
        _start = null;
      },
      child: widget.child,
    );
  }
}
