import 'shortcuts.dart';
// The photos tab: memories on top, then every photo by day, newest first.

import 'package:flutter/material.dart';

import 'baked.dart';

import 'about.dart';
import 'backup_page.dart';
import 'collage.dart';
import 'format.dart';
import 'grid.dart';
import 'learning.dart';
import 'memories.dart';
import 'layout.dart';
import 'model.dart';
import 'obsidian.dart';
import 'shell.dart';
import 'ui.dart';
import 'zoom_views.dart';
import 'quiet.dart';

class PhotosTab extends StatefulWidget {
  const PhotosTab({super.key});

  @override
  State<PhotosTab> createState() => PhotosTabState();
}

class PhotosTabState extends State<PhotosTab> {
  final _scroll = ScrollController();

  /// True once the gallery is far enough down to offer a way back to today.
  /// Follows the scroll only across that line, so the button is not rebuilt
  /// on every scrolled frame.
  final _far = ValueNotifier(false);
  void _watch() => _far.value = _scroll.hasClients && _scroll.offset > 900;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_watch);
  }

  /// 0 years, 1 months, 2 every photo.
  int _level = 2;
  int? _year;

  @override
  void dispose() {
    _scroll.dispose();
    _far.dispose();
    super.dispose();
  }

  void top() {
    _setLevel(2);
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _setLevel(int level, {int? year}) {
    if (level == _level && year == _year) return;
    setState(() {
      _level = level;
      _year = year;
    });
  }

  @override
  Widget build(BuildContext context) => ModelBuilder(builder: _build);

  Widget _build(BuildContext context) {
    final m = model;
    final ids = m.gallery;
    final zoomable = ids.isNotEmpty && m.access != 'none' && !m.selecting;
    final level = zoomable ? _level : 2;
    final Widget appBar = m.selecting && (AppShellState.of(context)?.tab ?? 0) == 0
        ? SelectionBar(ids: ids)
        : SliverToBoxAdapter(
            child: _Header(
              level: level,
              zoomable: zoomable,
              onLevel: (l) => _setLevel(l),
              onNow: () {
                _setLevel(2);
                if (_scroll.hasClients) {
                  _scroll.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
                }
              },
            ),
          );
    final bottomSpace = SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24));
    Widget body;
    if (level == 2) {
      body = FastScroller(
        key: const ValueKey('all'),
        controller: _scroll,
        preview: (f) => ids.isEmpty ? null : ids[(f * (ids.length - 1)).round()],
        label: (f) {
          final d = m.galleryDates;
          if (d.isEmpty) return null;
          return monthLabel(DateTime.fromMillisecondsSinceEpoch(d[(f * (d.length - 1)).round()]));
        },
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            appBar,
            if (m.access == 'none')
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.photo_library_outlined,
                  title: 'צריך גישה לתמונות',
                  subtitle: 'הכל קורה בטלפון. שום תמונה לא יוצאת ממנו, ושום תמונה לא נמחקת בלי שתבחר ותאשר.',
                  action: FilledButton.icon(
                    onPressed: m.requestAccess,
                    icon: const Icon(Icons.lock_open_rounded),
                    label: const Text('אפשר גישה'),
                  ),
                ),
              )
            else ...[
              const SliverToBoxAdapter(child: ScanBanner()),
              if (!m.selecting) const SliverToBoxAdapter(child: MemoriesStrip()),
              if (ids.isEmpty && m.galleryLoaded)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(icon: Icons.photo_outlined, title: 'אין עדיין תמונות בטלפון'),
                ),
              // On its side the days keep their collage, two groups to a row.
              if (gridColumns(context) <= 4 || (isLandscape(context) && model.columns == null))
                ...dayCollage(context, ids, m.galleryDates, fromMemories: !m.selecting && m.memories.isNotEmpty)
              else
                ...photoGrid(context, ids, dates: m.galleryDates, headings: GridHeadings.days),
              bottomSpace,
            ],
          ],
        ),
      );
    } else {
      final (years, months) = spans(ids, m.galleryDates);
      body = CustomScrollView(
        key: ValueKey('level$level$_year'),
        slivers: [
          appBar,
          if (level == 0)
            ...yearSlivers(context, years, (y) => _setLevel(1, year: y))
          else ...[
            if (_year != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, 0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ActionChip(
                      avatar: const Icon(Icons.calendar_month_rounded, size: 18),
                      label: const Text('כל השנים'),
                      onPressed: () => _setLevel(1),
                    ),
                  ),
                ),
              ),
            ...monthSlivers(context, months, onlyYear: _year),
          ],
          bottomSpace,
        ],
      );
    }
    return ColoredBox(
      color: Obsidian.black,
      child: PinchColumns(
        columns: level == 2,
        onZoomOut: zoomable
            ? () {
                if (_level == 0) return false;
                _setLevel(_level - 1);
                return true;
              }
            : null,
        onZoomIn: zoomable
            ? () {
                if (_level == 2) return false;
                _setLevel(_level + 1, year: _level == 0 ? null : _year);
                return true;
              }
            : null,
        child: RefreshIndicator(
          onRefresh: () async {
            await m.loadGallery();
            await m.rescan();
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child),
            ),
            child: level != 2
                ? body
                : Stack(
                    children: [
                      body,
                      if (!m.selecting)
                        PositionedDirectional(
                          end: 16,
                          bottom: MediaQuery.paddingOf(context).bottom + 18,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _far,
                            builder: (_, far, _) => far
                                ? FloatingActionButton.small(
                                    heroTag: null,
                                    tooltip: 'חזרה להיום',
                                    onPressed: top,
                                    child: const Icon(Icons.vertical_align_top),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu();

  @override
  Widget build(BuildContext context) {
    final m = model;
    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      tooltip: 'עוד',
      onSelected: (v) {
        switch (v) {
          case 'help':
            gestureHelp(context);
          case 'albums':
            collections(context);
          case 'calendar':
            calendar(context);
          case 'scan':
            m.rescan();
          case 'select':
            m.startSelecting();
          case 'memories':
            m.setMemoriesReminder(!m.memoriesReminder);
          case 'learning':
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LearningPage()));
          case 'backup':
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BackupPage()));
          case 'about':
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'albums',
          child: ListTile(leading: Icon(Icons.photo_album_outlined), title: Text('אלבומים ומועדפים')),
        ),
        const PopupMenuItem(
          value: 'calendar',
          child: ListTile(leading: Icon(Icons.calendar_month), title: Text('בחירת תאריך')),
        ),
        const PopupMenuItem(
          value: 'select',
          child: ListTile(leading: Icon(Icons.check_circle_outline_rounded), title: Text('בחירת תמונות')),
        ),
        const PopupMenuItem(
          value: 'scan',
          child: ListTile(leading: Icon(Icons.sync_rounded), title: Text('חפש תמונות חדשות')),
        ),
        const PopupMenuItem(
          value: 'learning',
          child: ListTile(leading: Icon(Icons.school_outlined), title: Text('החיפוש לומד ממך')),
        ),
        CheckedPopupMenuItem(value: 'memories', checked: m.memoriesReminder, child: const Text('תזכורת "ביום הזה"')),
        const PopupMenuItem(
          value: 'help',
          child: ListTile(leading: Icon(Icons.touch_app), title: Text('מדריך מחוות')),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'backup',
          child: ListTile(leading: Icon(Icons.phonelink_setup_rounded), title: Text('גיבוי ומעבר טלפון')),
        ),
        const PopupMenuItem(
          value: 'about',
          child: ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('אודות')),
        ),
      ],
      child: const SizedBox(
        height: 48,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'תמונות',
              style: TextStyle(
                fontFamily: 'Heebo',
                fontSize: 26,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                shadows: [Shadow(color: Color(0xB69F8CD4), blurRadius: 20)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One slim line for whatever is going on: scanning, finding people, access.
class ScanBanner extends StatelessWidget {
  const ScanBanner({super.key});

  @override
  Widget build(BuildContext context) => ModelBuilder(also: model.scanProgress, builder: _build);

  Widget _build(BuildContext context) {
    final m = model;
    final s = m.scan;
    final cs = Theme.of(context).colorScheme;
    IconData icon;
    String text;
    double? progress;
    Widget? action;
    if (m.access == 'partial') {
      icon = Icons.lock_outline_rounded;
      text = 'יש גישה רק לחלק מהתמונות';
      action = TextButton(onPressed: m.requestAccess, child: const Text('אפשר הכל'));
    } else if (s.running && s.total > 0 && s.done < s.total) {
      icon = s.refreshing > 0 ? Icons.auto_awesome_rounded : Icons.image_search_rounded;
      text = s.refreshing > 0
          ? 'מעדכן את החיפוש · ${count(s.done)} מתוך ${count(s.total)}'
          : 'סורק · ${count(s.done)} מתוך ${count(s.total)} · אפשר כבר לחפש';
      progress = s.done / s.total;
      action = IconButton(
        tooltip: 'עצור',
        onPressed: m.stopScan,
        icon: const Icon(Icons.pause_rounded, size: 20),
        visualDensity: VisualDensity.compact,
      );
    } else if (s.readingVideos) {
      icon = Icons.videocam_outlined;
      text = 'קורא סרטונים לחיפוש · ${count(s.videosDone)} מתוך ${count(s.videosTotal)}';
      progress = s.videosDone / s.videosTotal;
      action = IconButton(
        tooltip: 'עצור',
        onPressed: m.stopScan,
        icon: const Icon(Icons.pause_rounded, size: 20),
        visualDensity: VisualDensity.compact,
      );
    } else if (s.findingFaces) {
      icon = Icons.face_retouching_natural_rounded;
      text = 'מזהה אנשים · ${count(s.facesDone)} מתוך ${count(s.facesTotal)}';
      progress = s.facesDone / s.facesTotal;
    } else if (s.error != null && !s.running) {
      icon = Icons.error_outline_rounded;
      text = 'הסריקה נעצרה';
      action = TextButton(onPressed: m.rescan, child: const Text('נסה שוב'));
    } else if (!s.running && s.total > 0 && s.done < s.total) {
      icon = Icons.pause_circle_outline_rounded;
      text = 'הסריקה בהפסקה · ${count(s.done)} מתוך ${count(s.total)}';
      action = TextButton(onPressed: m.rescan, child: const Text('המשך'));
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
      child: Material(
        color: const Color(0x16FFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0x40CDBDFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(Gap.m, action == null ? 12 : 2, Gap.xs, action == null ? 12 : 2),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: cs.primary),
                  const SizedBox(width: Gap.s),
                  Expanded(
                    child: Text(text, style: Theme.of(context).textTheme.bodyMedium, overflow: TextOverflow.ellipsis),
                  ),
                  ?action,
                ],
              ),
            ),
            if (progress != null)
              LinearProgressIndicator(value: progress, minHeight: 3, backgroundColor: Colors.transparent),
          ],
        ),
      ),
    );
  }
}

/// Opens the search tab from anywhere with [text].
void searchFromAnywhere(BuildContext context, String text) => AppShellState.of(context)?.searchFor(text);

// The header as measured from gil's design, in dp on a phone 360 wide
// (x is scaled to the screen; y is from the top of the header).
const _wavePts = [
  (33.5, 45.8),
  (62.8, 56.3),
  (90.7, 60.5),
  (111.6, 59.8),
  (132.6, 56.3),
  (153.5, 51.4),
  (181.4, 43.7),
  (209.3, 34.0),
  (237.2, 30.5),
  (258.1, 31.9),
];

/// Where the dots sit across: now, today, this month, years.
const _nodeX = [33.5, 73.3, 117.9, 161.9];

/// The lavender ribbon under the title: low on the left at "now", a gentle
/// dip, then rising to the title on the right.
Path _wave(double w) {
  final k = w / 360;
  final pts = [for (final (x, y) in _wavePts) Offset(x * k, y)];
  final p = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[i == 0 ? 0 : i - 1], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2 < pts.length ? i + 2 : i + 1];
    final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
    p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return p;
}

/// The dots on the ribbon, where it crosses each dot's place across.
List<Offset> _nodes(double w) {
  final m = _wave(w).computeMetrics().first;
  final k = w / 360;
  final out = <Offset>[];
  for (final x in _nodeX) {
    var lo = 0.0, hi = m.length;
    for (var i = 0; i < 30; i++) {
      final mid = (lo + hi) / 2;
      if (m.getTangentForOffset(mid)!.position.dx < x * k) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    out.add(m.getTangentForOffset(lo)!.position);
  }
  return out;
}

/// The top of the photos tab: the title with a glowing lavender ribbon under
/// it that fades out to the left, and on it the dots of time from the design
/// (now, today, this month, years) that switch the view.
class _Header extends StatelessWidget {
  const _Header({required this.level, required this.zoomable, required this.onLevel, required this.onNow});
  final int level;
  final bool zoomable;
  final ValueChanged<int> onLevel;
  final VoidCallback onNow;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final active = switch (level) {
      0 => 3,
      1 => 2,
      _ => 1,
    };
    return SizedBox(
      height: top + 74,
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final nodes = _nodes(w);
            Widget label(int i, String text, VoidCallback onTap) {
              final c = nodes[i];
              final on = i == active;
              final left = i == 0 ? 0.0 : (nodes[i - 1].dx + c.dx) / 2;
              final right = i == 3 ? c.dx + 25 : (c.dx + nodes[i + 1].dx) / 2;
              return Positioned(
                left: left,
                width: right - left,
                top: 16,
                bottom: 0,
                child: Semantics(
                  button: true,
                  selected: on,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: c.dx - left - 20,
                          width: 40,
                          top: c.dy - 16 + (i == 0 ? -23 : 7),
                          child: Transform.rotate(
                            angle: const [0.0, 0.12, -0.1, -0.32][i],
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                text,
                                style: TextStyle(
                                  fontFamily: 'Heebo',
                                  fontSize: 10.5,
                                  fontWeight: on ? FontWeight.w500 : FontWeight.w400,
                                  color: on ? Obsidian.text : Obsidian.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Positioned(right: -80, top: -90, width: 300, height: 220, child: Ambience(radius: 0.5)),
                  Positioned.fill(
                    child: BakedPaint(margin: 24, painter: _TimeLine(active: zoomable ? active : -1)),
                  ),
                  Positioned(
                    left: w * .61 - 24,
                    top: 0,
                    child: IconButton(
                      tooltip: 'תמונות מועדפות',
                      onPressed: () => openAlbum(context, 'מועדפים', model.favorites),
                      icon: const Icon(Icons.favorite_outline, color: Color(0xffcdbdff)),
                    ),
                  ),
                  Positioned(right: w * .045, top: 8, width: w * .25, child: const _Menu()),
                  if (zoomable) ...[
                    label(0, 'עכשיו', onNow),
                    label(1, 'היום', () => onLevel(2)),
                    label(2, 'החודש', () => onLevel(1)),
                    label(3, 'שנים', () => onLevel(0)),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TimeLine extends CustomPainter {
  _TimeLine({required this.active});
  final int active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final p = _wave(w);
    final nodes = _nodes(w);
    final r = Rect.fromLTRB(w * 0.093, 0, w * 0.717, size.height);
    // The glow layer: blurred, wide, at 60%, fading out to the left.
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Obsidian.glow.withValues(alpha: 0),
            Obsidian.glow.withValues(alpha: 0.25),
            Obsidian.glow.withValues(alpha: 0.6),
          ],
          stops: const [0.1, 0.5, 1],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Feather the ribbon into the light behind the title.
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Obsidian.lavender.withValues(alpha: 0.12),
            Obsidian.lavender.withValues(alpha: 0.55),
            Obsidian.lavender.withValues(alpha: 0.95),
            const Color(0x00F4F1EC),
          ],
          stops: const [0, 0.35, 0.72, 1],
        ).createShader(r),
    );
    // Where the ribbon meets the title, the light opens up, soft and wide.
    canvas.save();
    canvas.translate(w * .78, 31);
    canvas.rotate(-.1);
    canvas.scale(w / 78, 1);
    final flare = Rect.fromCircle(center: Offset.zero, radius: 24);
    canvas.drawOval(
      flare,
      Paint()..shader = const RadialGradient(colors: [Color(0x55B5A1F5), Color(0x00A890D8)]).createShader(flare),
    );
    canvas.restore();
    for (final dy in [-12.0, 9.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(w * .45, 49)
          ..cubicTo(w * .56, 46, w * .60, 24 + dy, w * .72, 32 + dy),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4)
          ..shader = const LinearGradient(colors: [Color(0x00E4DFFF), Color(0x50E4DFFF), Color(0x00E4DFFF)])
              .createShader(Rect.fromLTRB(w * .45, 0, w * .72, 60)),
      );
    }
    // A small curved arrow from "now", down and round to "today".
    final now = nodes[0], today = nodes[1];
    final tip = Offset(today.dx - 16, today.dy + 12);
    final arrow = Path()
      ..moveTo(now.dx - 2, now.dy + 7)
      ..cubicTo(now.dx - 6, now.dy + 18, now.dx + 4, tip.dy + 1, tip.dx, tip.dy);
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Obsidian.lavender.withValues(alpha: 0.6);
    canvas.drawPath(arrow, thin);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx - 4, tip.dy - 3.2)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 4, tip.dy + 3.2),
      thin,
    );
    // Small arrows between the labels: today, this month, years.
    final small = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Obsidian.muted.withValues(alpha: 0.7);
    for (var i = 1; i < 3; i++) {
      final a = nodes[i], b = nodes[i + 1];
      final m = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2 + 16);
      canvas.drawPath(
        Path()
          ..moveTo(m.dx - 3.5, m.dy)
          ..lineTo(m.dx + 3.5, m.dy)
          ..moveTo(m.dx + 1, m.dy - 2.5)
          ..lineTo(m.dx + 3.5, m.dy)
          ..lineTo(m.dx + 1, m.dy + 2.5),
        small,
      );
    }
    for (var i = 0; i < 4; i++) {
      final c = nodes[i];
      if (i == active) {
        canvas.drawCircle(
          c,
          11,
          Paint()
            ..color = Obsidian.glow.withValues(alpha: 0.5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );
        canvas.drawCircle(c, 4, Paint()..color = Obsidian.lavender);
        canvas.drawCircle(c, 1.8, Paint()..color = Obsidian.text);
      } else {
        canvas.drawCircle(c, 2.9, Paint()..color = i == 0 ? Obsidian.muted : Obsidian.lavender.withValues(alpha: 0.85));
      }
    }
  }

  @override
  bool shouldRepaint(_TimeLine old) => old.active != active;
}
