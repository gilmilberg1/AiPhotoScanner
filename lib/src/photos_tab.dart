// The photos tab: memories on top, then every photo by day, newest first.

import 'package:flutter/material.dart';

import 'about.dart';
import 'collage.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'learning.dart';
import 'memories.dart';
import 'model.dart';
import 'shell.dart';
import 'ui.dart';
import 'zoom_views.dart';

class PhotosTab extends StatefulWidget {
  const PhotosTab({super.key});

  @override
  State<PhotosTab> createState() => _PhotosTabState();
}

class _PhotosTabState extends State<PhotosTab> {
  final _scroll = ScrollController();

  /// 0 years, 1 months, 2 every photo.
  int _level = 2;
  int? _year;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _setLevel(int level, {int? year}) {
    if (level == _level && year == _year) return;
    setState(() {
      _level = level;
      _year = year;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: model, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final m = model;
    final ids = m.gallery;
    final zoomable = ids.isNotEmpty && m.access != 'none' && !m.selecting;
    final level = zoomable ? _level : 2;
    final Widget appBar = m.selecting && m.mode == Mode.gallery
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
              if (gridColumns(context) <= 4)
                ...dayCollage(context, ids, m.galleryDates)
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
    return PinchColumns(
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
          child: body,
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
      icon: const Icon(Icons.more_vert_rounded, color: Aurora.muted, size: 22),
      tooltip: 'עוד',
      onSelected: (v) {
        switch (v) {
          case 'scan':
            m.rescan();
          case 'select':
            m.startSelecting();
          case 'memories':
            m.setMemoriesReminder(!m.memoriesReminder);
          case 'learning':
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LearningPage()));
          case 'about':
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));
        }
      },
      itemBuilder: (_) => [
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
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'about',
          child: ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('אודות')),
        ),
      ],
    );
  }
}

/// One slim line for whatever is going on: scanning, finding people, access.
class ScanBanner extends StatelessWidget {
  const ScanBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: model, builder: (context, _) => _build(context));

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

/// The top of the photos tab: the title, and the line of time from the
/// design (now, today, this month, years) that switches the view.
class _Header extends StatelessWidget {
  const _Header({required this.level, required this.zoomable, required this.onLevel, required this.onNow});
  final int level;
  final bool zoomable;
  final ValueChanged<int> onLevel;
  final VoidCallback onNow;

  // Where the dots sit, as fractions of the width from the left, and their height.
  static const _dots = [(0.1, 44.0), (0.3, 60.0), (0.48, 55.0), (0.66, 40.0)];

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final active = switch (level) {
      0 => 3,
      1 => 2,
      _ => 1,
    };
    return SizedBox(
      height: top + 102,
      child: Padding(
        padding: EdgeInsets.only(top: top + 6),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            Widget label(int i, String text, {bool above = false}) {
              final (fx, y) = _dots[i];
              final on = i == active;
              return Positioned(
                left: fx * w - 34,
                width: 68,
                top: above ? y - 34 : y + 9,
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Heebo',
                    fontSize: 13,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                    color: on ? Colors.white : Aurora.muted,
                  ),
                ),
              );
            }

            Widget tap(int i, VoidCallback f) {
              final (fx, y) = _dots[i];
              return Positioned(
                left: fx * w - 34,
                top: y - 30,
                width: 68,
                height: 62,
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: f),
              );
            }

            return Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: LightStreak(rtl: true, from: 0.62, to: 0.93, y0: 0.43, y1: 0.16)),
                  ),
                  Positioned.fill(
                    child: CustomPaint(painter: _TimeLine(active: zoomable ? active : -1)),
                  ),
                  const Positioned(
                    right: 22,
                    top: 8,
                    child: Text(
                      'תמונות',
                      style: TextStyle(
                        fontFamily: 'Heebo',
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Aurora.text,
                        shadows: [Shadow(color: Color(0x888E6BFF), blurRadius: 16)],
                      ),
                    ),
                  ),
                  if (zoomable) ...[
                    label(0, 'עכשיו', above: true),
                    label(1, 'היום'),
                    label(2, 'החודש'),
                    label(3, 'שנים'),
                    tap(0, onNow),
                    tap(1, () => onLevel(2)),
                    tap(2, () => onLevel(1)),
                    tap(3, () => onLevel(0)),
                  ],
                  const Positioned(right: 4, top: 46, child: _Menu()),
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
    final pts = [for (final (fx, y) in _Header._dots) Offset(fx * w, y), Offset(w * 0.7, 34)];
    // A smooth line through the dots, on to the title.
    final p = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i == 0 ? 0 : i - 1], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2 < pts.length ? i + 2 : i + 1];
      final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
      p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    final r = Offset.zero & size;
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = Aurora.violet.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            Aurora.muted.withValues(alpha: 0.6),
            Aurora.lilac.withValues(alpha: 0.9),
            Colors.white.withValues(alpha: 0.95),
            Aurora.lilac.withValues(alpha: 0),
          ],
          stops: const [0, 0.35, 0.7, 1],
        ).createShader(r),
    );
    // The curved arrow from "now" down to "today".
    final now = pts[0], today = pts[1];
    final arrow = Path()
      ..moveTo(now.dx - 4, now.dy + 8)
      ..quadraticBezierTo(now.dx - 2, today.dy + 18, today.dx - 30, today.dy + 18);
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..color = Aurora.lilac.withValues(alpha: 0.75);
    canvas.drawPath(arrow, thin);
    final tip = Offset(today.dx - 30, today.dy + 18);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx - 5, tip.dy - 4)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 5, tip.dy + 4),
      thin,
    );
    // Small arrows between the labels: today, this month, years.
    for (var i = 1; i < 3; i++) {
      final a = pts[i], b = pts[i + 1];
      final m = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2 + 20);
      canvas.drawPath(
        Path()
          ..moveTo(m.dx - 4, m.dy)
          ..lineTo(m.dx + 4, m.dy)
          ..moveTo(m.dx + 1, m.dy - 3)
          ..lineTo(m.dx + 4, m.dy)
          ..lineTo(m.dx + 1, m.dy + 3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = Aurora.muted,
      );
    }
    for (var i = 0; i < 4; i++) {
      final c = pts[i];
      if (i == active) {
        canvas.drawCircle(
          c,
          11,
          Paint()
            ..color = Aurora.violet.withValues(alpha: 0.5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
        canvas.drawCircle(c, 7, Paint()..color = Aurora.lilac);
        canvas.drawCircle(c, 3.2, Paint()..color = Colors.white);
      } else {
        canvas.drawCircle(c, 4.2, Paint()..color = i == 0 ? Aurora.muted : Aurora.lilac.withValues(alpha: 0.85));
      }
    }
  }

  @override
  bool shouldRepaint(_TimeLine old) => old.active != active;
}
