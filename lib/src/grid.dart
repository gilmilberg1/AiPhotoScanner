// The photo grid used everywhere: square photos edge to edge with thin gaps,
// grouped under day or month headings. One language on every grid: tap
// opens, long press selects, long press and drag selects everything the
// finger passes over, pinch changes the size.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'format.dart';
import 'shortcuts.dart';
import 'glass.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'viewer.dart';

/// An action that belongs to where the photos are shown, like "not this"
/// in search results or "not Hillel" on a person's page. It shows in the
/// selection bar (for the selected photos) and in the full-screen photo (for
/// that photo).
class PhotoAction {
  const PhotoAction(this.icon, this.label, this.run);
  final IconData icon;
  final String label;

  /// Returns true when the photos no longer belong where they were shown.
  final Future<bool> Function(BuildContext context, List<int> ids) run;
}

/// What the grids below share: their action, and faces to show instead of photos.
class GridScope extends InheritedWidget {
  const GridScope({super.key, this.action, this.single, this.faceOf, required super.child});
  final PhotoAction? action;

  /// An action for exactly one chosen photo, like "profile photo".
  final PhotoAction? single;
  final FaceRef? Function(int id)? faceOf;

  static GridScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GridScope>();

  @override
  bool updateShouldNotify(GridScope old) => old.action != action || old.single != single || old.faceOf != faceOf;
}

/// Opens [ids] full screen at [index], fading in over the grid.
void openPhotos(BuildContext context, List<int> ids, int index, {PhotoAction? action}) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  final act = action ?? GridScope.of(context)?.action;
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 280),
      reverseTransitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => Viewer(ids: ids, index: index, action: act),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

int gridColumns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return model.columns ?? (width / 120).floor().clamp(3, 6);
}

enum GridHeadings { none, days, months }

/// Slivers for [ids]: headings from [dates] (same order, milliseconds), or one block.
List<Widget> photoGrid(
  BuildContext context,
  List<int> ids, {
  List<int>? dates,
  GridHeadings headings = GridHeadings.none,
  bool selectable = true,
  int from = 0,
  int? to,
  bool mosaic = false,
}) {
  final end0 = to ?? ids.length;
  if (ids.isEmpty || from >= end0) return const [];
  final columns = gridColumns(context);
  final collage = mosaic && columns <= 4;
  Widget block(int from, int to) => collage
      ? SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverGrid(
            gridDelegate: MosaicGridDelegate(columns: columns + 1, gap: 6),
            delegate: SliverChildBuilderDelegate(
              (context, i) => PhotoTile(ids: ids, index: from + i, selectable: selectable, radius: 14),
              childCount: to - from,
              addAutomaticKeepAlives: false,
            ),
          ),
        )
      : SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) => PhotoTile(ids: ids, index: from + i, selectable: selectable, radius: 6),
            childCount: to - from,
            addAutomaticKeepAlives: false,
          ),
        );
  if (headings == GridHeadings.none || dates == null || dates.length != ids.length) return [block(from, end0)];
  final byMonth = headings == GridHeadings.months || columns >= 6;
  final now = DateTime.now();
  bool same(DateTime a, DateTime b) =>
      byMonth ? a.year == b.year && a.month == b.month : a.year == b.year && a.month == b.month && a.day == b.day;
  // One list of headings and rows of photos. A sliver per day or month would
  // make the list build the first photo of every section up front.
  final rows = <Widget Function()>[];
  var start = 0;
  while (start < ids.length) {
    final d = DateTime.fromMillisecondsSinceEpoch(dates[start]);
    var end = start + 1;
    while (end < ids.length && same(DateTime.fromMillisecondsSinceEpoch(dates[end]), d)) {
      end++;
    }
    final label = byMonth ? monthLabel(d, now) : dayLabel(d, now);
    final groupStart = start, groupEnd = end;
    final day = DateUtils.dateOnly(d);
    // The day's select and fold icons show while choosing photos, and on a
    // folded day so it can open again; otherwise the heading stays clean.
    final canFold = identical(ids, model.gallery) && !byMonth && (model.selecting || model.foldedDays.contains(day));
    rows.add(() {
      final heading = collage ? DayHeading(label) : GridHeading(label);
      if (!canFold) return heading;
      return Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => calendar(context, initial: day),
              child: heading,
            ),
          ),
          DayTools(
            selected: false,
            folded: model.foldedDays.contains(day),
            select: () => model.toggleGroup(ids.getRange(groupStart, groupEnd)),
            fold: () => model.foldDay(day),
          ),
        ],
      );
    });
    if (canFold && model.foldedDays.contains(day)) {
      start = end;
      continue;
    }
    for (var r = start; r < end; r += columns) {
      final rowStart = r, rowEnd = math.min(r + columns, end);
      rows.add(
        () => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) const SizedBox(width: 3),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: rowStart + c < rowEnd
                        ? PhotoTile(ids: ids, index: rowStart + c, selectable: selectable, radius: 6)
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    start = end;
  }
  return [SliverList.builder(itemCount: rows.length, itemBuilder: (context, i) => rows[i]())];
}

class GridHeading extends StatelessWidget {
  const GridHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, 20, Gap.l, 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: Aurora.lilac),
      ),
    );
  }
}

/// A collage of photos: a big one beside small ones, a row of small ones,
/// then the big one on the other side, again and again.
class MosaicGridDelegate extends SliverGridDelegate {
  const MosaicGridDelegate({required this.columns, this.gap = 6});
  final int columns;
  final double gap;

  /// One round of the pattern: (row, column, rows, columns) for each photo.
  static List<(int, int, int, int)> pattern(int c) {
    final out = <(int, int, int, int)>[];
    var row = 0;
    void big(bool atStart) {
      final bigCol = atStart ? 0 : c - 2;
      final small = [
        for (var col = 0; col < c; col++)
          if (col < bigCol || col >= bigCol + 2) col,
      ];
      if (atStart) out.add((row, 0, 2, 2));
      for (final r in [row, row + 1]) {
        for (final col in small) {
          out.add((r, col, 1, 1));
        }
      }
      if (!atStart) out.add((row, bigCol, 2, 2));
      row += 2;
    }

    void line() {
      for (var col = 0; col < c; col++) {
        out.add((row, col, 1, 1));
      }
      row += 1;
    }

    big(true);
    line();
    big(false);
    line();
    return out;
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => _MosaicLayout(
    columns: columns,
    gap: gap,
    width: constraints.crossAxisExtent,
    reverse: axisDirectionIsReversed(constraints.crossAxisDirection),
  );

  @override
  bool shouldRelayout(MosaicGridDelegate old) => old.columns != columns || old.gap != gap;
}

class _MosaicLayout extends SliverGridLayout {
  factory _MosaicLayout({required int columns, required double gap, required double width, required bool reverse}) {
    final c = columns.clamp(3, 5);
    final tiles = MosaicGridDelegate.pattern(c);
    var rows = 0;
    for (final t in tiles) {
      rows = math.max(rows, t.$1 + t.$3);
    }
    // For each row of the round: the first photo still showing in it, and
    // the last photo that starts in it.
    final firstIn = List.filled(rows, 0), lastIn = List.filled(rows, 0);
    for (var r = 0; r < rows; r++) {
      var lo = tiles.length, hi = 0;
      for (var k = 0; k < tiles.length; k++) {
        final t = tiles[k];
        if (t.$1 + t.$3 > r && k < lo) lo = k;
        if (t.$1 <= r) hi = k;
      }
      firstIn[r] = lo;
      lastIn[r] = hi;
    }
    return _MosaicLayout._(gap, width, reverse, tiles, (width - gap * (c - 1)) / c, rows, firstIn, lastIn);
  }

  const _MosaicLayout._(
    this.gap,
    this.width,
    this.reverse,
    this.tiles,
    this.unit,
    this.rows,
    this.firstIn,
    this.lastIn,
  );

  final double gap, width;
  final bool reverse;
  final List<(int, int, int, int)> tiles;
  final double unit;
  final int rows;
  final List<int> firstIn, lastIn;

  double get _row => unit + gap;
  double get _round => rows * _row;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (scrollOffset <= 0) return 0;
    final round = scrollOffset ~/ _round;
    final r = ((scrollOffset - round * _round) ~/ _row).clamp(0, rows - 1);
    return round * tiles.length + firstIn[r];
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (scrollOffset <= 0) return 0;
    final round = scrollOffset ~/ _round;
    final r = ((scrollOffset - round * _round) ~/ _row).clamp(0, rows - 1);
    return round * tiles.length + lastIn[r];
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final round = index ~/ tiles.length;
    final (row, col, rs, cs) = tiles[index % tiles.length];
    final cross = col * _row;
    final extent = cs * unit + (cs - 1) * gap;
    return SliverGridGeometry(
      scrollOffset: round * _round + row * _row,
      crossAxisOffset: reverse ? width - cross - extent : cross,
      mainAxisExtent: rs * unit + (rs - 1) * gap,
      crossAxisExtent: extent,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    var end = 0.0;
    for (var i = math.max(0, childCount - tiles.length); i < childCount; i++) {
      final g = getGeometryForChildIndex(i);
      end = math.max(end, g.scrollOffset + g.mainAxisExtent);
    }
    return end;
  }
}

/// Where a tile is, found by hit testing while dragging a selection.
class _TileRef {
  const _TileRef(this.ids, this.index);
  final List<int> ids;
  final int index;
}

/// Long press and drag across tiles to select (or unselect) them all.
class DragSelect {
  DragSelect._();
  static List<int>? _ids;
  static int _anchor = 0;
  static bool _adding = true;
  static Set<int> _base = {};
  static int _last = -1;
  static Offset _pos = Offset.zero;
  static Timer? _scroller;
  static ScrollPosition? _scroll;
  static Rect? _viewport;

  /// True while a finger that long-pressed a photo is still down, so a screen
  /// can show where the photo may be dropped.
  static final dragging = ValueNotifier<bool>(false);
  static _PhotoDropZoneState? _over;

  /// How many places to drop a photo are on screen now. When there is one,
  /// the long-pressed photo lifts and follows the finger.
  static int _zones = 0;
  static OverlayEntry? _ghost;
  static final _ghostAt = ValueNotifier<Offset>(Offset.zero);
  static final _ghostOver = ValueNotifier<bool>(false);

  /// The photo held under the finger, so a drop place can show it.
  static final lifted = ValueNotifier<int?>(null);

  static void _lift(BuildContext context, int photo, Offset at) {
    _drop();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _ghostAt.value = at;
    _ghostOver.value = false;
    _ghost = OverlayEntry(
      builder: (_) => _Ghost(photo: photo, at: _ghostAt, over: _ghostOver),
    );
    overlay.insert(_ghost!);
    lifted.value = photo;
  }

  static void _drop() {
    _ghost?.remove();
    _ghost = null;
    lifted.value = null;
  }

  static void start(BuildContext context, List<int> ids, int index, {Offset? at}) {
    HapticFeedback.mediumImpact();
    final id = ids[index];
    final m = model;
    _ids = ids;
    _anchor = index;
    _last = index;
    _base = Set.of(m.selected);
    _adding = !m.selected.contains(id);
    final s = Scrollable.maybeOf(context);
    _scroll = s?.position;
    final box = s?.context.findRenderObject() as RenderBox?;
    _viewport = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    if (!m.selecting) m.startSelecting();
    _apply(index);
    dragging.value = true;
    if (_zones > 0 && at != null) _lift(context, id, at);
  }

  static void _apply(int j) {
    final ids = _ids;
    if (ids == null) return;
    final lo = j < _anchor ? j : _anchor, hi = j < _anchor ? _anchor : j;
    final next = Set.of(_base);
    for (var k = lo; k <= hi; k++) {
      _adding ? next.add(ids[k]) : next.remove(ids[k]);
    }
    model.setSelected(next);
  }

  static void update(BuildContext context, Offset global) {
    _pos = global;
    _ghostAt.value = global;
    _hit(context);
    if (_over != null) {
      // Over a drop place: hold the list still.
      _scroller?.cancel();
      _scroller = null;
      return;
    }
    // Near the top or bottom edge, the list scrolls by itself.
    final v = _viewport, sc = _scroll;
    if (v == null || sc == null) return;
    final edge = global.dy > v.bottom - 70 ? 1 : (global.dy < v.top + 70 ? -1 : 0);
    if (edge == 0) {
      _scroller?.cancel();
      _scroller = null;
    } else {
      _scroller ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        final target = (sc.pixels + edge * 14).clamp(sc.minScrollExtent, sc.maxScrollExtent);
        if (target == sc.pixels) return;
        sc.jumpTo(target);
        if (context.mounted) _hit(context);
      });
    }
  }

  static void _hit(BuildContext context) {
    final r = HitTestResult();
    WidgetsBinding.instance.hitTestInView(r, _pos, View.of(context).viewId);
    for (final e in r.path) {
      final t = e.target;
      if (t is RenderMetaData && t.metaData is _PhotoDropZoneState) {
        _hover(t.metaData as _PhotoDropZoneState);
        return;
      }
    }
    _hover(null);
    for (final e in r.path) {
      final t = e.target;
      if (t is RenderMetaData && t.metaData is _TileRef) {
        final ref = t.metaData as _TileRef;
        if (identical(ref.ids, _ids) && ref.index != _last) {
          _last = ref.index;
          HapticFeedback.selectionClick();
          _apply(ref.index);
        }
        return;
      }
    }
  }

  static void _hover(_PhotoDropZoneState? z) {
    if (identical(z, _over)) return;
    _over?._set(false);
    _over = z;
    _ghostOver.value = z != null;
    if (z != null) {
      HapticFeedback.selectionClick();
      z._set(true);
    }
  }

  static void end() {
    _scroller?.cancel();
    _scroller = null;
    final zone = _over, ids = _ids;
    _hover(null);
    _drop();
    dragging.value = false;
    _ids = null;
    if (zone != null && ids != null && zone.mounted) {
      // Dropped on a target: the photo goes there, and the choice made on
      // the way is undone.
      if (_base.isEmpty) {
        model.endSelecting();
      } else {
        model.setSelected(_base);
      }
      zone.widget.onDrop(ids[_anchor]);
    }
  }
}

/// A place a long-pressed photo can be dragged to and let go, like a
/// person's profile circle.
class PhotoDropZone extends StatefulWidget {
  const PhotoDropZone({super.key, required this.onDrop, required this.builder});
  final void Function(int photo) onDrop;
  final Widget Function(BuildContext context, bool over) builder;

  @override
  State<PhotoDropZone> createState() => _PhotoDropZoneState();
}

class _PhotoDropZoneState extends State<PhotoDropZone> {
  bool _isOver = false;

  @override
  void initState() {
    super.initState();
    DragSelect._zones++;
  }

  @override
  void dispose() {
    DragSelect._zones--;
    if (identical(DragSelect._over, this)) DragSelect._over = null;
    super.dispose();
  }

  void _set(bool v) {
    if (mounted && v != _isOver) setState(() => _isOver = v);
  }

  @override
  Widget build(BuildContext context) =>
      MetaData(metaData: this, behavior: HitTestBehavior.opaque, child: widget.builder(context, _isOver));
}

/// The long-pressed photo, lifted under the finger while it is dragged to a
/// drop place; it turns round and smaller over the place, like the circle
/// it will fill.
class _Ghost extends StatelessWidget {
  const _Ghost({required this.photo, required this.at, required this.over});
  final int photo;
  final ValueListenable<Offset> at;
  final ValueListenable<bool> over;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder<Offset>(
      valueListenable: at,
      builder: (context, p, child) => Stack(
        children: [Positioned(left: p.dx - 48, top: p.dy - 72, child: child!)],
      ),
      child: ValueListenableBuilder<bool>(
        valueListenable: over,
        builder: (context, on, _) => TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: on ? 1 : 0),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          builder: (context, k, _) => Opacity(
            opacity: 1.0 - 0.85 * k,
            child: Transform.scale(
              scale: 1.0 - 0.3 * k,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18 + 30 * k),
                  border: Border.all(color: Color.lerp(Colors.white70, const Color(0xFFCDBDFF), k)!, width: 2),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 8)),
                    if (k > 0) BoxShadow(color: const Color(0xFF8E6BFF).withValues(alpha: 0.6 * k), blurRadius: 24),
                  ],
                ),
                child: ClipRRect(borderRadius: BorderRadius.circular(16 + 30 * k), child: PhotoThumb(photo)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.ids,
    required this.index,
    this.selectable = true,
    this.radius = 0,
    this.sharp = false,
  });
  final List<int> ids;
  final int index;
  final bool selectable;
  final double radius;

  /// A larger picture, for big tiles.
  final bool sharp;

  @override
  Widget build(BuildContext context) {
    final id = ids[index];
    final m = model;
    final cs = Theme.of(context).colorScheme;
    final selected = m.selected.contains(id);
    final video = m.isVideo(id);
    final at = m.videoMs[id];
    final face = GridScope.of(context)?.faceOf?.call(id);
    final Widget picture = face != null
        ? _FaceTile(face: face)
        : (at != null ? VideoFrameThumb(id: id, ms: at) : (sharp ? BigPhoto(id, max: 512) : PhotoThumb(id)));
    return MetaData(
      metaData: _TileRef(ids, index),
      behavior: HitTestBehavior.translucent,
      child: GestureDetector(
        onDoubleTap: m.selecting
            ? null
            : () {
                HapticFeedback.selectionClick();
                m.toggleFavorites([id]);
                final overlay = Overlay.of(context);
                final box = context.findRenderObject() as RenderBox;
                final center = box.localToGlobal(box.size.center(Offset.zero));
                final liked = m.favorites.contains(id);
                final entry = OverlayEntry(
                  builder: (_) => Positioned(
                    left: center.dx - 24,
                    top: center.dy - 24,
                    child: IgnorePointer(
                      child: TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 420),
                        tween: Tween(begin: 1, end: 0),
                        builder: (_, v, child) => Opacity(
                          opacity: v,
                          child: Transform.scale(scale: 1.4 - v * .65, child: child),
                        ),
                        child: Icon(
                          liked ? Icons.favorite : Icons.favorite_border,
                          color: Colors.white,
                          size: 48,
                          shadows: const [Shadow(blurRadius: 8)],
                        ),
                      ),
                    ),
                  ),
                );
                overlay.insert(entry);
                Future.delayed(const Duration(milliseconds: 440), () {
                  entry.remove();
                  entry.dispose();
                });
              },
        onTap: () {
          if (m.selecting && selectable) {
            HapticFeedback.selectionClick();
            m.toggle(id);
          } else if (video) {
            HapticFeedback.selectionClick();
            Native.playVideo(id, at ?? 0);
          } else {
            openPhotos(context, ids, index);
          }
        },
        onLongPressStart: selectable ? (d) => DragSelect.start(context, ids, index, at: d.globalPosition) : null,
        onLongPressMoveUpdate: selectable ? (d) => DragSelect.update(context, d.globalPosition) : null,
        onLongPressEnd: selectable ? (_) => DragSelect.end() : null,
        onLongPressCancel: selectable ? DragSelect.end : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? cs.primaryContainer.withValues(alpha: 0.55) : Colors.transparent,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedPadding(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                padding: EdgeInsets.all(selected ? 10 : 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(selected ? math.max(radius, 10) : radius),
                  child: Hero(tag: 'photo-$id', child: picture),
                ),
              ),
              if (!m.selecting && m.favorites.contains(id))
                const PositionedDirectional(
                  end: 6,
                  top: 6,
                  child: Icon(Icons.favorite, size: 18, color: Colors.white, shadows: [Shadow(blurRadius: 6)]),
                ),
              if (video) VideoBadge(durationMs: m.videoDurations[id] ?? 0, atMs: at),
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
      ),
    );
  }
}

/// A face close up, filling the tile.
class _FaceTile extends StatelessWidget {
  const _FaceTile({required this.face});
  final FaceRef face;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: FaceCache.instance.get(face),
    initialData: FaceCache.instance.peek(face),
    builder: (context, snap) {
      final b = snap.data;
      if (b == null) return ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);
      return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
    },
  );
}

/// Pinch on a grid: two fingers apart for bigger photos, together for smaller.
class PinchColumns extends StatefulWidget {
  const PinchColumns({super.key, required this.child, this.onZoomOut, this.onZoomIn, this.columns = true});
  final Widget child;

  /// Pinching together past the smallest photos (e.g. to months), and apart
  /// past the biggest. Return true when it was handled.
  final bool Function()? onZoomOut, onZoomIn;

  /// Whether pinching changes the number of columns at all.
  final bool columns;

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
        if (ratio > 1.3) {
          if (widget.columns && cols > 2) {
            model.setColumns(cols - 1);
          } else if (widget.onZoomIn?.call() != true) {
            return;
          }
          _start = _spread();
          HapticFeedback.selectionClick();
        } else if (ratio < 0.77) {
          if (widget.columns && cols < 6) {
            model.setColumns(cols + 1);
          } else if (widget.onZoomOut?.call() != true) {
            return;
          }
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

/// A handle on the edge to fly through thousands of photos, with the month
/// shown beside it while dragging. Appears while scrolling.
class FastScroller extends StatefulWidget {
  const FastScroller({super.key, required this.controller, required this.label, required this.child, this.preview});
  final int? Function(double)? preview;
  final ScrollController controller;

  /// The heading for a place in the list (0 = top, 1 = bottom).
  final String? Function(double fraction) label;
  final Widget child;

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  static const _thumb = 52.0;
  bool _visible = false;
  bool _dragging = false;
  double _fraction = 0;
  DateTime _lastMove = DateTime(0);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scrolled);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scrolled);
    super.dispose();
  }

  bool get _long {
    final c = widget.controller;
    return c.hasClients && c.position.maxScrollExtent > c.position.viewportDimension * 3;
  }

  void _scrolled() {
    final c = widget.controller;
    if (!c.hasClients || !_long) return;
    final f = (c.offset / c.position.maxScrollExtent).clamp(0.0, 1.0);
    _lastMove = DateTime.now();
    setState(() {
      _fraction = f;
      _visible = true;
    });
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && !_dragging && DateTime.now().difference(_lastMove).inMilliseconds >= 1300) {
        setState(() => _visible = false);
      }
    });
  }

  void _drag(double y, double height) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final f = ((y - _thumb / 2) / (height - _thumb)).clamp(0.0, 1.0);
    c.jumpTo(f * c.position.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final top = _fraction * (h - _thumb);
        final label = _dragging ? widget.label(_fraction) : null;
        return Stack(
          children: [
            widget.child,
            PositionedDirectional(
              end: 0,
              top: 0,
              bottom: 0,
              width: 44,
              child: IgnorePointer(
                ignoring: !_visible,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: (d) {
                    HapticFeedback.selectionClick();
                    setState(() => _dragging = true);
                    _drag(d.localPosition.dy, h);
                  },
                  onVerticalDragUpdate: (d) => _drag(d.localPosition.dy, h),
                  onVerticalDragEnd: (_) {
                    setState(() => _dragging = false);
                    _scrolled();
                  },
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Stack(
                      children: [
                        PositionedDirectional(
                          end: 4,
                          top: top,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            width: _dragging ? 34 : 28,
                            height: _thumb,
                            decoration: BoxDecoration(
                              color: _dragging ? cs.primary : cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black26)],
                            ),
                            child: Icon(
                              Icons.unfold_more_rounded,
                              size: 20,
                              color: _dragging ? cs.onPrimary : cs.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (label != null)
              PositionedDirectional(
                end: 52,
                top: (top + _thumb / 2 - 22).clamp(0, h - 44),
                child: Material(
                  color: cs.primaryContainer,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.preview?.call(_fraction) case final id?)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox.square(dimension: 36, child: PhotoThumb(id)),
                            ),
                          ),
                        Text(
                          label,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: cs.onPrimaryContainer),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A play mark and the length on a video's tile; "from 0:42" when a search
/// matched a moment in it.
class VideoBadge extends StatelessWidget {
  const VideoBadge({super.key, required this.durationMs, this.atMs});
  final int durationMs;
  final int? atMs;

  static String clock(int ms) {
    final s = (ms / 1000).round();
    final m = s ~/ 60;
    return '$m:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final text = atMs != null && atMs! > 1500 ? 'מ-${clock(atMs!)}' : (durationMs > 0 ? clock(durationMs) : '');
    return IgnorePointer(
      child: Stack(
        children: [
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 40,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0x99000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 6,
            bottom: 4,
            child: Row(
              children: [
                if (text.isNotEmpty)
                  Text(
                    text,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                const SizedBox(width: 2),
                const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture from a video at the moment a search matched.
class VideoFrameThumb extends StatefulWidget {
  const VideoFrameThumb({super.key, required this.id, required this.ms});
  final int id, ms;

  @override
  State<VideoFrameThumb> createState() => _VideoFrameThumbState();
}

class _VideoFrameThumbState extends State<VideoFrameThumb> {
  static final _cache = <String, Uint8List>{};
  Uint8List? _bytes;

  String get _key => '${widget.id}:${widget.ms}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VideoFrameThumb old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.ms != widget.ms) _load();
  }

  void _load() {
    final key = _key;
    _bytes = _cache[key];
    if (_bytes != null) return;
    Native.videoFrame(widget.id, widget.ms, 320)
        .then((b) {
          if (b == null) return;
          if (_cache.length > 200) _cache.remove(_cache.keys.first);
          _cache[key] = b;
          if (mounted && _key == key) setState(() => _bytes = b);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    if (b == null) return PhotoThumb(widget.id);
    return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
  }
}

/// Select-the-day and fold-the-day beside a day's heading. Plain taps on
/// icons, not buttons: there is one per day, so they stay light to build.
class DayTools extends StatelessWidget {
  const DayTools({super.key, required this.selected, required this.folded, required this.select, required this.fold});
  final bool selected, folded;
  final VoidCallback select, fold;
  @override
  Widget build(BuildContext context) {
    Widget tap(IconData icon, String label, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 19, color: Aurora.muted),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        tap(selected ? Icons.check_circle : Icons.check_circle_outline, 'בחירת היום', select),
        tap(folded ? Icons.expand_more : Icons.expand_less, folded ? 'הצגת היום' : 'קיפול היום', fold),
      ],
    );
  }
}
