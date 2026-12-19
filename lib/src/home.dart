import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about.dart';
import 'actions.dart';
import 'cleanup.dart';
import 'cleanup_logic.dart' show bytesText;
import 'documents.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'people_page.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'viewer.dart';

String count(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const hebrewMonths = [
  'ינואר',
  'פברואר',
  'מרץ',
  'אפריל',
  'מאי',
  'יוני',
  'יולי',
  'אוגוסט',
  'ספטמבר',
  'אוקטובר',
  'נובמבר',
  'דצמבר',
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() => setState(() {}));
    model.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from settings or the camera: re-check access and new photos.
    if (state == AppLifecycleState.resumed) model.refreshAccess(startScan: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _submit(String v) {
    _debounce?.cancel();
    _focus.unfocus();
    model.remember(v);
    model.search(v).then((_) => _toTop());
  }

  void _changed(String v) {
    _debounce?.cancel();
    if (v.trim().isEmpty) {
      model.clear();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 900), () => model.search(v).then((_) => _toTop()));
  }

  void _searchFor(String q) {
    _text.text = q;
    _submit(q);
  }

  void _clear() {
    _debounce?.cancel();
    _text.clear();
    _focus.unfocus();
    model.clear();
    _toTop();
  }

  void _open(int index) => _openIds(List<int>.of(model.visible), index);

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _openIds(List<int> ids, int index) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => Viewer(ids: ids, index: index),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final m = model;
        if (m.pendingAction == 'memories' && m.memories.isNotEmpty) {
          m.pendingAction = null;
          final ids = List<int>.of(m.memories);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openIds(ids, 0);
          });
        }
        final browsing = m.mode == Mode.gallery && !m.selecting;
        return PopScope(
          canPop: !m.selecting && m.mode == Mode.gallery,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (m.selecting) {
              m.endSelecting();
            } else {
              _clear();
            }
          },
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Expanded(
                    child: Listener(
                      onPointerDown: _pinchDown,
                      onPointerMove: _pinchMove,
                      onPointerUp: _pinchUp,
                      onPointerCancel: _pinchUp,
                      child: RefreshIndicator(
                        onRefresh: () async {
                          await m.loadGallery();
                          await m.rescan();
                        },
                        child: CustomScrollView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            if (m.selecting) _selectionBar(m) else _header(m),
                            ..._status(m),
                            if (browsing && m.access != 'none') ..._discover(m),
                            if (m.mode != Mode.gallery) ..._resultsHeader(m),
                            ..._grid(m),
                            const SliverToBoxAdapter(child: SizedBox(height: Gap.l)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!m.selecting) _searchBar(m),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- header

  Widget _header(AppModel m) {
    final t = Theme.of(context).textTheme;
    final title = switch (m.mode) {
      Mode.gallery => 'התמונות שלי',
      Mode.search => 'תוצאות',
      Mode.similar => 'תמונות דומות',
    };
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.s, Gap.s, Gap.l, 0),
        child: Row(
          children: [
            if (m.mode != Mode.gallery)
              IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'חזרה', onPressed: _clear)
            else
              const SizedBox(width: Gap.s),
            Expanded(child: Text(title, style: t.headlineSmall)),
            _menu(m),
          ],
        ),
      ),
    );
  }

  Widget _menu(AppModel m) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert_rounded),
    tooltip: 'עוד',
    onSelected: (v) {
      switch (v) {
        case 'select':
          m.startSelecting();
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
        case 'about':
          _push(const AboutPage());
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'select',
        child: ListTile(leading: Icon(Icons.checklist_rounded), title: Text('בחירת כמה תמונות')),
      ),
      const PopupMenuItem(
        value: 'scan',
        child: ListTile(leading: Icon(Icons.sync_rounded), title: Text('חפש תמונות חדשות')),
      ),
      CheckedPopupMenuItem(value: 'memories', checked: m.memoriesReminder, child: const Text('תזכורת "ביום הזה"')),
      const PopupMenuDivider(),
      CheckedPopupMenuItem(value: 'dark', checked: m.themeMode == ThemeMode.dark, child: const Text('מצב כהה')),
      CheckedPopupMenuItem(value: 'light', checked: m.themeMode == ThemeMode.light, child: const Text('מצב בהיר')),
      CheckedPopupMenuItem(value: 'system', checked: m.themeMode == ThemeMode.system, child: const Text('לפי הטלפון')),
      const PopupMenuDivider(),
      const PopupMenuItem(
        value: 'about',
        child: ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('אודות')),
      ),
    ],
  );

  Widget _selectionBar(AppModel m) {
    final n = m.selected.length;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: m.endSelecting, tooltip: 'סיום'),
      title: Text(n == 0 ? 'בחר תמונות' : 'נבחרו ${count(n)}'),
      actions: [
        IconButton(
          icon: const Icon(Icons.select_all_rounded),
          tooltip: 'בחר הכל',
          onPressed: () {
            for (final id in m.visible.take(100)) {
              if (!m.selected.contains(id)) m.toggle(id);
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.share_outlined),
          tooltip: 'שתף',
          onPressed: n == 0
              ? null
              : () {
                  if (n > 100) toast(context, 'אפשר לשתף עד 100 תמונות בכל פעם');
                  sharePhotos(context, m.selected.take(100).toList());
                },
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline_rounded),
          tooltip: 'מחק',
          onPressed: n == 0
              ? null
              : () async {
                  final gone = await deletePhotos(context, m.selected.toList());
                  if (gone.isNotEmpty) m.endSelecting();
                },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- status

  List<Widget> _status(AppModel m) {
    final out = <Widget>[];
    Widget box(Widget w) => SliverToBoxAdapter(child: w);
    if (m.access == 'none') {
      out.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.photo_library_outlined,
            title: 'צריך גישה לתמונות',
            subtitle: 'הכל קורה בטלפון: שום תמונה לא יוצאת ממנו, ושום תמונה לא נמחקת בלי שתבחר ותאשר.',
            action: FilledButton.icon(
              onPressed: m.requestAccess,
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('אפשר גישה'),
            ),
          ),
        ),
      );
      return out;
    }
    if (m.access == 'partial') {
      out.add(
        box(
          StatusCard(
            icon: Icons.lock_outline_rounded,
            title: 'יש גישה רק לחלק מהתמונות',
            action: TextButton(onPressed: m.requestAccess, child: const Text('אפשר הכל')),
          ),
        ),
      );
    }
    final s = m.scan;
    if (s.running && s.findingFaces) {
      out.add(
        box(
          StatusCard(
            icon: Icons.face_retouching_natural_rounded,
            title: 'מזהה אנשים בתמונות',
            subtitle: '${count(s.facesDone)} מתוך ${count(s.facesTotal)}',
            progress: s.facesTotal == 0 ? -1 : s.facesDone / s.facesTotal,
          ),
        ),
      );
    } else if (s.running) {
      out.add(
        box(
          StatusCard(
            icon: s.refreshing > 0 ? Icons.auto_awesome_rounded : Icons.image_search_rounded,
            title: s.total == 0
                ? 'מתכונן לסריקה'
                : s.refreshing > 0
                ? 'מעדכן את החיפוש לגרסה החדשה'
                : 'סורק את הגלריה',
            subtitle: s.total == 0
                ? null
                : s.refreshing > 0
                ? '${count(s.done)} מתוך ${count(s.total)} · החיפוש עובד בינתיים'
                : '${count(s.done)} מתוך ${count(s.total)} · אפשר כבר לחפש',
            progress: s.fraction ?? -1,
            action: IconButton(
              tooltip: 'עצור',
              onPressed: m.stopScan,
              icon: const Icon(Icons.pause_circle_outline_rounded),
            ),
          ),
        ),
      );
    } else if (s.error != null) {
      out.add(
        box(
          StatusCard(
            icon: Icons.error_outline_rounded,
            title: 'הסריקה נעצרה',
            subtitle: s.error,
            action: TextButton(onPressed: m.rescan, child: const Text('נסה שוב')),
          ),
        ),
      );
    } else if (s.total > 0 && s.done < s.total && m.mode == Mode.gallery) {
      out.add(
        box(
          StatusCard(
            icon: Icons.pause_circle_outline_rounded,
            title: 'הסריקה בהפסקה',
            subtitle: '${count(s.done)} מתוך ${count(s.total)}',
            action: TextButton(onPressed: m.rescan, child: const Text('המשך')),
          ),
        ),
      );
    }
    if (m.message != null) {
      out.add(
        box(
          StatusCard(
            icon: Icons.info_outline_rounded,
            title: m.message!,
            action: m.needLocation
                ? TextButton(
                    onPressed: () async {
                      await m.requestLocation();
                      if (!m.needLocation && m.query.isNotEmpty) await m.search(m.query);
                    },
                    child: const Text('אפשר'),
                  )
                : null,
          ),
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------- gallery top

  List<Widget> _discover(AppModel m) {
    final out = <Widget>[];
    final people = m.people.people;
    final groups = m.people.groups;
    if (people.isNotEmpty || groups.isNotEmpty) {
      out.add(
        SliverToBoxAdapter(
          child: SectionTitle(
            'אנשים',
            action: 'הכל',
            onAction: () => _push(const PeoplePage()),
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.s, 0),
          ),
        ),
      );
      final shown = [...people, ...groups].take(12).toList();
      out.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Gap.l),
              itemCount: shown.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gap.m),
              itemBuilder: (context, i) => _personChip(shown[i]),
            ),
          ),
        ),
      );
    }
    out.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.xs),
          child: Row(
            children: [
              Expanded(
                child: _QuickTile(
                  icon: Icons.cleaning_services_rounded,
                  title: 'ניקוי',
                  subtitle: m.freedBytes > 0 ? 'פינית ${bytesText(m.freedBytes)}' : 'כפולות ומיותרות',
                  onTap: () => _push(const CleanupPage()),
                ),
              ),
              const SizedBox(width: Gap.s),
              Expanded(
                child: _QuickTile(
                  icon: Icons.face_rounded,
                  title: 'אנשים',
                  subtitle: people.isEmpty ? 'מי בתמונות' : '${people.length} עם שם',
                  onTap: () => _push(const PeoplePage()),
                ),
              ),
              const SizedBox(width: Gap.s),
              Expanded(
                child: _QuickTile(
                  icon: Icons.receipt_long_rounded,
                  title: 'מסמכים',
                  subtitle: 'קבלות ותעודות',
                  onTap: () => _push(const DocumentsPage()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (m.memories.isNotEmpty) out.add(_memories(m));
    if (m.recent.isEmpty && m.gallery.isNotEmpty) {
      out.add(
        const SliverToBoxAdapter(
          child: HintCard(
            id: 'search',
            icon: Icons.tips_and_updates_outlined,
            text: 'אפשר לחפש במילים כמו "ים בקיץ שעבר", "עוגה ליד הבית" או שם של ילד.',
          ),
        ),
      );
    }
    return out;
  }

  Widget _personChip(PersonInfo p) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _push(PersonPage(id: p.id)),
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            const SizedBox(height: Gap.s),
            FaceAvatar(p.cover, size: 64),
            const SizedBox(height: 6),
            Text(
              p.named ? p.name : 'מי זה?',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.labelLarge?.copyWith(color: p.named ? cs.onSurface : cs.primary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _memories(AppModel m) {
    final ids = m.memories;
    final t = Theme.of(context).textTheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, 0),
        child: Material(
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: () => _openIds(List<int>.of(ids), 0),
            child: SizedBox(
              height: 170,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhotoThumb(ids.first),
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
                    start: Gap.l,
                    bottom: Gap.m,
                    end: Gap.l,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'ביום הזה',
                                style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${count(ids.length)} תמונות מהתאריך הזה בשנים קודמות',
                                style: t.bodyMedium?.copyWith(color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                        if (ids.length > 1)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(width: 56, height: 56, child: PhotoThumb(ids[1])),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- results

  List<Widget> _resultsHeader(AppModel m) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final chips = <Widget>[
      if (m.mode == Mode.search && m.searchedFor.isNotEmpty)
        _infoChip(Icons.translate_rounded, m.searchedFor, ltr: true),
      if (m.filterLabel.isNotEmpty) _infoChip(Icons.tune_rounded, m.filterLabel),
    ];
    final summary = m.mode == Mode.similar
        ? (m.strong > 0 ? '${count(m.strong)} דומות מאוד' : 'הכי קרובות')
        : m.searchedFor.isEmpty
        ? '${count(m.results.length)} תמונות'
        : m.strong > 0
        ? '${count(m.strong)} התאמות טובות'
        : 'אין התאמה חזקה, אלה הכי קרובות';
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (m.mode == Mode.similar && m.similarTo != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.s),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(width: 64, height: 64, child: PhotoThumb(m.similarTo!)),
                  ),
                ),
              Text(summary, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              if (chips.isNotEmpty) ...[
                const SizedBox(height: Gap.s),
                Wrap(spacing: Gap.s, runSpacing: Gap.xs, children: chips),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  Widget _infoChip(IconData icon, String text, {bool ltr = false}) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                textDirection: ltr ? TextDirection.ltr : null,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- grid

  List<Widget> _grid(AppModel m) {
    final ids = m.visible;
    if (m.access == 'none') return const [];
    if (ids.isEmpty) {
      if (!m.galleryLoaded || m.mode != Mode.gallery) return const [];
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(icon: Icons.photo_outlined, title: 'לא נמצאו תמונות בטלפון'),
        ),
      ];
    }
    final columns = _columns();
    Widget grid(int from, int to) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => _tile(m, ids, from + i),
          childCount: to - from,
          addAutomaticKeepAlives: false,
        ),
      ),
    );
    Widget label(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      ),
    );

    // The gallery is split by month, like a photo app; results by match strength.
    if (m.mode == Mode.gallery) {
      final dates = m.galleryDates;
      if (dates.length != ids.length) return [grid(0, ids.length)];
      final out = <Widget>[];
      var start = 0;
      final now = DateTime.now();
      while (start < ids.length) {
        final d = DateTime.fromMillisecondsSinceEpoch(dates[start]);
        var end = start + 1;
        while (end < ids.length) {
          final e = DateTime.fromMillisecondsSinceEpoch(dates[end]);
          if (e.year != d.year || e.month != d.month) break;
          end++;
        }
        final name = hebrewMonths[d.month - 1];
        out.add(label(d.year == now.year ? name : '$name ${d.year}'));
        out.add(grid(start, end));
        start = end;
      }
      return out;
    }
    final split = m.strong;
    if (split <= 0 || split >= ids.length) return [grid(0, ids.length)];
    return [grid(0, split), label('קרובות פחות'), grid(split, ids.length)];
  }

  Widget _tile(AppModel m, List<int> ids, int i) {
    final id = ids[i];
    final cs = Theme.of(context).colorScheme;
    final selected = m.selected.contains(id);
    return GestureDetector(
      onTap: () => m.selecting ? m.toggle(id) : _open(i),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        if (m.selecting) {
          m.toggle(id);
        } else {
          m.startSelecting(id);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedPadding(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.all(selected ? 8 : 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(selected ? 12 : 2),
              child: Hero(tag: 'photo-$id', child: PhotoThumb(id)),
            ),
          ),
          if (m.selecting)
            PositionedDirectional(
              top: 6,
              start: 6,
              child: Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: selected ? cs.primary : Colors.white,
                shadows: const [Shadow(blurRadius: 4)],
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- search bar

  Widget _searchBar(AppModel m) {
    final cs = Theme.of(context).colorScheme;
    final showRecent = m.recent.isNotEmpty && _focus.hasFocus;
    return Material(
      color: cs.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.m, Gap.s),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showRecent)
                SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 6),
                    itemCount: m.recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => ActionChip(
                      avatar: const Icon(Icons.history_rounded, size: 16),
                      label: Text(m.recent[i]),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _searchFor(m.recent[i]),
                    ),
                  ),
                ),
              Material(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(28),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: Gap.l, end: Gap.s),
                      child: m.searching
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                          : Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _submit,
                        onChanged: _changed,
                        decoration: const InputDecoration(
                          hintText: 'חפש בתמונות',
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                    ),
                    if (_text.text.isNotEmpty || m.mode != Mode.gallery)
                      TextButton(onPressed: _clear, child: const Text('נקה')),
                    IconButton(icon: const Icon(Icons.mic_none_rounded), tooltip: 'חיפוש קולי', onPressed: _voice),
                    const SizedBox(width: Gap.xs),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _voice() async {
    _debounce?.cancel();
    final heard = await Native.listen();
    if (!mounted) return;
    if (heard == null) {
      toast(context, 'לא נמצא בטלפון זיהוי דיבור. אפשר להפעיל אותו בהגדרות של Google.');
      return;
    }
    if (heard.trim().isEmpty) return;
    _searchFor(heard.trim());
  }

  // Pinch on the grid: two fingers apart for bigger photos, together for smaller.
  final _pointers = <int, Offset>{};
  double? _pinchStart;

  double _spread() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  void _pinchDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    _pinchStart = _pointers.length == 2 ? _spread() : null;
  }

  void _pinchMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _pinchStart;
    if (_pointers.length != 2 || start == null || start < 1) return;
    final ratio = _spread() / start;
    final cols = _columns();
    if (ratio > 1.3 && cols > 2) {
      model.setColumns(cols - 1);
      _pinchStart = _spread();
      HapticFeedback.selectionClick();
    } else if (ratio < 0.77 && cols < 8) {
      model.setColumns(cols + 1);
      _pinchStart = _spread();
      HapticFeedback.selectionClick();
    }
  }

  void _pinchUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    _pinchStart = _pointers.length == 2 ? _spread() : null;
  }

  int _columns() {
    final width = MediaQuery.sizeOf(context).width;
    return model.columns ?? (width / 110).floor().clamp(3, 8);
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.m, Gap.m, Gap.m, Gap.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(icon, size: 20, color: cs.onPrimaryContainer),
                ),
              ),
              const SizedBox(height: Gap.s),
              Text(title, style: t.titleSmall),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
