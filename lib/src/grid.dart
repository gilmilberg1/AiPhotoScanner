// The photo grid used everywhere: square photos edge to edge with thin gaps,
// grouped under day or month headings, with long-press selection.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'format.dart';
import 'model.dart';
import 'native.dart';
import 'peek.dart';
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
}) {
  final end0 = to ?? ids.length;
  if (ids.isEmpty || from >= end0) return const [];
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
  if (headings == GridHeadings.none || dates == null || dates.length != ids.length) return [block(from, end0)];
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
    final video = m.isVideo(id);
    final at = m.videoMs[id];
    return GestureDetector(
      onTap: () {
        if (m.selecting && selectable) {
          m.toggle(id);
        } else if (video) {
          HapticFeedback.selectionClick();
          Native.playVideo(id, at ?? 0);
        } else {
          openPhotos(context, ids, index);
        }
      },
      onLongPress: !selectable
          ? null
          : () {
              if (m.selecting) {
                HapticFeedback.mediumImpact();
                m.toggle(id);
              } else {
                showPeek(context, ids, index);
              }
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
                child: Hero(
                  tag: 'photo-$id',
                  child: at != null ? VideoFrameThumb(id: id, ms: at) : PhotoThumb(id),
                ),
              ),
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
    );
  }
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
  const FastScroller({super.key, required this.controller, required this.label, required this.child});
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
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(color: cs.onPrimaryContainer),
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
