// The photos tab: memories on top, then every photo by day, newest first.

import 'package:flutter/material.dart';

import 'about.dart';
import 'format.dart';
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
        : SliverAppBar(
            floating: true,
            snap: true,
            toolbarHeight: 64,
            title: const TabTitle('תמונות'),
            actions: [
              if (ids.isNotEmpty && level == 2)
                IconButton(
                  tooltip: 'בחירה',
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  onPressed: () => m.startSelecting(),
                ),
              const _Menu(),
            ],
            bottom: zoomable
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(50),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s + 4),
                      child: LevelSwitch(level: level, onChanged: (l) => _setLevel(l)),
                    ),
                  )
                : null,
          );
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
              ...photoGrid(context, ids, dates: m.galleryDates, headings: GridHeadings.days),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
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
      icon: const Icon(Icons.more_vert_rounded),
      tooltip: 'עוד',
      onSelected: (v) {
        switch (v) {
          case 'scan':
            m.rescan();
          case 'dark':
            m.setTheme(ThemeMode.dark);
          case 'light':
            m.setTheme(ThemeMode.light);
          case 'system':
            m.setTheme(ThemeMode.system);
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
          value: 'scan',
          child: ListTile(leading: Icon(Icons.sync_rounded), title: Text('חפש תמונות חדשות')),
        ),
        const PopupMenuItem(
          value: 'learning',
          child: ListTile(leading: Icon(Icons.school_outlined), title: Text('החיפוש לומד ממך')),
        ),
        CheckedPopupMenuItem(value: 'memories', checked: m.memoriesReminder, child: const Text('תזכורת "ביום הזה"')),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(value: 'dark', checked: m.themeMode == ThemeMode.dark, child: const Text('מצב כהה')),
        CheckedPopupMenuItem(value: 'light', checked: m.themeMode == ThemeMode.light, child: const Text('מצב בהיר')),
        CheckedPopupMenuItem(
          value: 'system',
          checked: m.themeMode == ThemeMode.system,
          child: const Text('לפי הטלפון'),
        ),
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
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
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
