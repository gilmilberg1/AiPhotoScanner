import 'shortcuts.dart';

import 'package:flutter/material.dart';

import 'undo_bar.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'format.dart';
import 'layout.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'viewer.dart';

/// Suggests photos to delete. Nothing is deleted until the user presses the
/// button and then confirms in Android's own dialog.
class CleanupPage extends StatefulWidget {
  const CleanupPage({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<CleanupPage> createState() => _CleanupPageState();
}

class _CleanupPageState extends State<CleanupPage> with SingleTickerProviderStateMixin {
  // Each tab has its own marks, and its button deletes only what is marked
  // in that tab, so what you see is what goes.
  final List<Set<int>> _marks = List.generate(4, (_) => <int>{});
  late final TabController _tabs = TabController(length: 4, vsync: this, initialIndex: widget.initialTab.clamp(0, 3))
    ..addListener(() {
      if (!_tabs.indexIsChanging) setState(() {});
    });
  Suggestions? _seeded;
  String? _person; // null: everyone, '-': no people, else a person id
  bool _deleting = false;

  Set<int> get _selected => _marks[_tabs.index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.analyze());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _seed(Suggestions s) {
    if (identical(_seeded, s)) return;
    final first = _seeded == null;
    _seeded = s;
    for (var t = 0; t < 4; t++) {
      if (first) {
        _marks[t]
          ..clear()
          ..addAll(s.preselectedIn(t).difference(model.favorites));
      } else {
        _marks[t].retainAll(_tabIds(s, t));
      }
    }
  }

  void _unmarkAll() {
    _rememberMarks();
    HapticFeedback.selectionClick();
    setState(() => _selected.clear());
  }

  /// The photos of one tab, in the order shown.
  List<int> _tabIds(Suggestions s, int tab) => switch (tab) {
    0 => [for (final g in s.duplicates) ...g.ids],
    1 => [for (final l in s.bad.values) ...l],
    2 => s.screenshots,
    _ => [for (final l in s.whatsapp.values) ...l],
  };

  int _bytes(Iterable<int> ids) {
    final a = model.analysis;
    if (a == null) return 0;
    return ids.fold(0, (sum, id) => sum + a.size(id));
  }

  Set<int>? _before;
  int _beforeTab = -1;
  void _rememberMarks() {
    _beforeTab = _tabs.index;
    _before = {..._selected};
  }

  void _undoMarks() {
    final old = _before;
    if (old == null || _beforeTab != _tabs.index) return;
    setState(() {
      _selected
        ..clear()
        ..addAll(old);
      _before = null;
    });
  }

  void _best(DupGroup group) {
    final safe = group.extra
        .where((id) => !model.favorites.contains(id) && model.analysis?.mayShowPeople(id) == false)
        .toList();
    _rememberMarks();
    setState(() {
      _selected
        ..removeAll(group.ids)
        ..addAll(safe);
    });
    toast(
      context,
      safe.isEmpty ? 'אין עותקים לסימון אוטומטי' : 'סומנו ${safe.length} עותקים לבדיקה',
      action: SnackBarAction(label: 'ביטול', onPressed: _undoMarks),
    );
  }

  void _toggle(int id) {
    if (model.favorites.contains(id)) {
      toast(context, 'המועדפים מוגנים מניקוי');
      return;
    }
    _rememberMarks();
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  // Drag to select: long-press a photo, then slide over others; every photo
  // between the first and the one under the finger takes the first one's new state.
  List<int>? _dragIds;
  int _dragFrom = 0;
  bool _dragTo = true;
  Set<int> _dragBase = {};

  Widget _tile(List<int> ids, int i, {bool best = false}) {
    final id = ids[i];
    return MetaData(
      metaData: _Spot(ids, i),
      behavior: HitTestBehavior.opaque,
      child: _PickTile(
        id: id,
        selected: _selected.contains(id),
        best: best,
        face: _hasFace(id),
        name: _personName(id),
        onTap: () => _toggle(id),
        onOpen: () => _open(ids, i),
        onLongPressStart: (_) {
          HapticFeedback.mediumImpact();
          setState(() {
            _rememberMarks();
            _dragIds = ids;
            _dragFrom = i;
            _dragBase = Set.of(_selected);
            _dragTo = !_selected.contains(id);
            _apply(i);
          });
        },
        onLongPressMove: (d) => _dragOver(d.globalPosition),
        onLongPressEnd: (_) => _dragIds = null,
      ),
    );
  }

  void _apply(int to) {
    final ids = _dragIds!;
    _selected
      ..clear()
      ..addAll(_dragBase);
    final a = to < _dragFrom ? to : _dragFrom;
    final b = to < _dragFrom ? _dragFrom : to;
    for (var k = a; k <= b; k++) {
      if (_dragTo && !model.favorites.contains(ids[k])) {
        _selected.add(ids[k]);
      } else {
        _selected.remove(ids[k]);
      }
    }
  }

  void _dragOver(Offset global) {
    final ids = _dragIds;
    if (ids == null) return;
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(result, global, View.of(context).viewId);
    for (final e in result.path) {
      final t = e.target;
      if (t is RenderMetaData && t.metaData is _Spot) {
        final spot = t.metaData as _Spot;
        if (!identical(spot.ids, ids)) return;
        setState(() => _apply(spot.index));
        return;
      }
    }
  }

  /// One photo at a time: swipe left to delete, right to keep.
  Future<void> _review(List<int> ids) async {
    ids = ids.where((x) => !model.favorites.contains(x)).toList();
    if (ids.isEmpty) {
      toast(context, 'המועדפים מוגנים מניקוי');
      return;
    }
    final tab = _tabs.index;
    final at = ids.indexOf(model.reviewProgress[tab] ?? -1);
    if (at > 0) ids = [...ids.skip(at), ...ids.take(at)];
    final r = await Navigator.of(context).push(
      MaterialPageRoute<_ReviewResult>(
        builder: (_) => CardReview(ids: ids, selected: Set.of(_selected)),
      ),
    );
    if (r == null || !mounted) return;
    final seen = r.delete.length + r.keep.length;
    if (seen == ids.length) {
      model.reviewProgress.remove(tab);
    } else {
      model.reviewProgress[tab] = ids[seen];
    }
    model.saveCollections();
    setState(() {
      for (final id in ids) {
        if (r.delete.contains(id)) {
          _selected.add(id);
        } else if (r.keep.contains(id)) {
          _selected.remove(id);
        }
      }
    });
    if (r.deleteNow) await _delete(r.delete);
  }

  /// Keeps the whole group: none of it is deleted, and it is not suggested again.
  void _keepGroup(List<int> ids) {
    HapticFeedback.selectionClick();
    final was = ids.where(_selected.contains).toList();
    setState(() => _selected.removeAll(ids));
    model.keepGroup(ids);
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      undoBar('הקבוצה נשמרת ולא תוצע שוב', () async {
        await model.unkeepGroup(ids);
        if (mounted) setState(() => _selected.addAll(was));
      }),
    );
  }

  void _open(List<int> ids, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Viewer(ids: ids, index: index),
      ),
    );
  }

  Future<void> _delete([Iterable<int>? only]) async {
    if (_deleting) return;
    final ids = (only ?? _selected).where((x) => !model.favorites.contains(x)).toList();
    if (ids.length != (only ?? _selected).length) toast(context, 'המועדפים מוגנים מניקוי');
    if (ids.isEmpty) return;
    setState(() => _deleting = true);
    try {
      final d = await model.deletePhotos(ids);
      if (d.ids.isNotEmpty) _before = null;
      if (!mounted) return;
      if (d.ids.isEmpty) {
        toast(context, 'לא נמחקה אף תמונה');
      } else {
        setState(() {
          for (final m in _marks) {
            m.removeAll(d.ids);
          }
        });
        toast(
          context,
          'נמחקו ${count(d.ids.length)} תמונות ופינית ${bytesText(d.bytes)}. '
          'סך הכל פינית עד היום ${bytesText(model.freedBytes)}.',
        );
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      toast(context, e.code == 'old' ? 'מחיקה מתוך האפליקציה דורשת אנדרואיד 11 ומעלה' : 'המחיקה נכשלה: ${e.message}');
    } catch (e) {
      if (mounted) toast(context, 'המחיקה נכשלה: $e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final s = model.suggestions;
        if (s != null) _seed(s);
        final body = s == null
            ? _loading()
            : TabBarView(
                controller: _tabs,
                children: [
                  _duplicates(s),
                  _sections(0, [
                    (Icons.blur_on_rounded, 'מטושטשות', s.bad[Bad.blurry]!),
                    (Icons.brightness_3_rounded, 'כהות מדי', s.bad[Bad.dark]!),
                    (Icons.back_hand_outlined, 'צולמו בטעות', s.bad[Bad.accident]!),
                  ]),
                  _sections(1, [
                    (
                      Icons.history_rounded,
                      'מלפני יותר מחודש',
                      [
                        for (final id in s.screenshots)
                          if (s.oldScreenshots.contains(id)) id,
                      ],
                    ),
                    (
                      Icons.schedule_rounded,
                      'מהחודש האחרון',
                      [
                        for (final id in s.screenshots)
                          if (!s.oldScreenshots.contains(id)) id,
                      ],
                    ),
                  ]),
                  _sections(2, [
                    (Icons.local_florist_outlined, 'ברכות וחגים', s.whatsapp[WaKind.greeting]!),
                    (Icons.sentiment_very_satisfied_outlined, 'ממים ובדיחות', s.whatsapp[WaKind.meme]!),
                    (Icons.forum_outlined, 'שאר התמונות שהתקבלו', s.whatsapp[WaKind.other]!),
                  ]),
                ],
              );
        // On its side the screen is low: a slimmer title and action bar
        // leave room for the photos.
        final wide = isLandscape(context);
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: wide ? 46 : null,
            title: Text(const ['כפולות ודומות', 'לא מוצלחות', 'צילומי מסך', 'התקבלו בוואטסאפ'][_tabs.index]),
            actions: [
              if (_before != null && _beforeTab == _tabs.index)
                IconButton(tooltip: 'ביטול סימון אחרון', icon: const Icon(Icons.undo), onPressed: _undoMarks),
              IconButton(tooltip: 'איך זה עובד', icon: const Icon(Icons.help_outline_rounded), onPressed: _help),
              IconButton(
                tooltip: 'בדוק שוב',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: model.analyzing ? null : () => model.analyze(force: true),
              ),
            ],
            bottom: s == null || _peopleChips().isEmpty
                ? null
                : PreferredSize(
                    preferredSize: Size.fromHeight(wide ? 42 : 48),
                    child: Column(
                      children: [
                        SizedBox(
                          height: wide ? 42 : 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: Gap.m, vertical: 6),
                            children: _peopleChips(),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          body: body,
          bottomNavigationBar: s == null ? null : _bottom(),
        );
      },
    );
  }

  /// Filter by person: everyone, only photos with no people, or one named person.
  List<Widget> _peopleChips() {
    final named = model.people.people.where((p) => p.named).toList();
    if (named.isEmpty) return const [];
    Widget chip(String? key, String label, {Widget? avatar}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: Gap.s),
      child: ChoiceChip(
        avatar: avatar,
        label: Text(label),
        selected: _person == key,
        showCheckmark: false,
        onSelected: (_) => setState(() => _person = key),
      ),
    );
    return [
      chip(null, 'כולם'),
      chip('-', 'בלי אנשים', avatar: const Icon(Icons.landscape_outlined, size: 18)),
      for (final p in named) chip(p.id, p.name, avatar: ClipOval(child: FaceAvatar(p.cover, size: 24))),
    ];
  }

  List<int> _filter(List<int> ids) {
    final p = _person;
    final a = model.analysis;
    if (p == null || a == null) return ids;
    if (p == '-') {
      return [
        for (final id in ids)
          if (!a.mayShowPeople(id)) id,
      ];
    }
    return [
      for (final id in ids)
        if (a.peopleIn(id).contains(p)) id,
    ];
  }

  bool _hasFace(int id) {
    final a = model.analysis;
    final r = a?.row(id);
    return r != null && a!.faces[r] > 0;
  }

  String? _personName(int id) {
    final a = model.analysis;
    if (a == null) return null;
    for (final pid in a.peopleIn(id)) {
      final p = model.people.byId(pid);
      if (p != null && p.named) return p.name;
    }
    return null;
  }

  void _help() {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget row(IconData icon, Color color, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: Gap.m),
          Expanded(child: Text(text, style: t.bodyLarge)),
        ],
      ),
    );
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('איך הניקוי עובד', style: t.titleLarge),
              const SizedBox(height: Gap.m),
              row(Icons.delete_rounded, cs.error, 'פח אדום: התמונה תימחק. לחיצה מבטלת.'),
              row(Icons.star_rounded, cs.primary, 'כוכב: התמונה הכי טובה בקבוצה, נשארת.'),
              row(Icons.face_rounded, cs.tertiary, 'תמונות עם אנשים אף פעם לא מסומנות מראש.'),
              row(Icons.swipe_rounded, cs.secondary, 'לחיצה ארוכה וגרירה מסמנות כמה בבת אחת.'),
              row(Icons.verified_user_outlined, cs.secondary, 'שום דבר לא נמחק בלי האישור של אנדרואיד.'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loading() {
    final err = model.analyzeError;
    if (err != null) {
      return EmptyState(
        icon: Icons.error_outline_rounded,
        title: 'הבדיקה נכשלה',
        subtitle: err,
        action: FilledButton.tonal(onPressed: () => model.analyze(force: true), child: const Text('נסה שוב')),
      );
    }
    return const EmptyState(
      icon: Icons.auto_awesome_rounded,
      title: 'בודק את התמונות…',
      subtitle: 'מחפש כפולות, תמונות לא מוצלחות וצילומי מסך',
      action: SizedBox(width: 160, child: LinearProgressIndicator()),
    );
  }

  /// The delete button shows only when something in this tab is marked.
  Widget _bottom() {
    final cs = Theme.of(context).colorScheme;
    final n = _selected.length;
    final wide = isLandscape(context);
    final tall = wide ? 42.0 : 52.0;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: n == 0
          ? const SizedBox(width: double.infinity)
          : SafeArea(
              child: Padding(
                padding: wide
                    ? const EdgeInsets.fromLTRB(Gap.l, 4, Gap.l, 6)
                    : const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.m),
                child: Row(
                  children: [
                    Tooltip(
                      message: 'בטל את כל הסימונים בלשונית',
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: Size(52, tall)),
                        onPressed: _unmarkAll,
                        child: const Text('נקה סימון'),
                      ),
                    ),
                    const SizedBox(width: Gap.s),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: cs.error,
                          foregroundColor: cs.onError,
                          minimumSize: Size.fromHeight(tall),
                        ),
                        onPressed: _deleting ? null : _delete,
                        icon: _deleting
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.delete_outline_rounded),
                        label: Text('מחק ${count(n)} · ${bytesText(_bytes(_selected))}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// One compact card at the top of each tab: how much can go, and the
  /// tab's actions as icons.
  Widget _summary(List<int> ids, String hint) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final a = model.analysis;
    final scanning = model.scan.running || (a?.unscanned ?? 0) > 0;
    final marked = ids.where(_selected.contains).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.xs),
      child: Column(
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.s, Gap.m),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: cs.primaryContainer,
                    child: Icon(Icons.cleaning_services_outlined, color: cs.onPrimaryContainer),
                  ),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${count(ids.length)} הצעות', style: t.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          '${bytesText(_bytes(ids))} · ${count(marked)} מסומנות',
                          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: 'אחת-אחת',
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(40, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: ids.isEmpty ? null : () => _review(ids),
                      icon: const Icon(Icons.swipe_rounded, size: 18),
                      label: Text(model.reviewProgress.containsKey(_tabs.index) ? 'המשך סקירה' : 'אחת-אחת'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (scanning)
            const Padding(
              padding: EdgeInsets.only(top: Gap.s),
              child: StatusCard(
                icon: Icons.hourglass_top_rounded,
                title: 'הסריקה עוד רצה',
                subtitle: 'חלק מהתמונות עוד לא נבדקו',
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: HintCard(id: 'cleanup_marks', icon: Icons.delete_outline_rounded, text: hint),
          ),
        ],
      ),
    );
  }

  Widget _empty() => _person == null
      ? const EmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: 'הכל נקי כאן',
          subtitle: 'אין מה להציע למחיקה',
        )
      : const EmptyState(icon: Icons.person_search_outlined, title: 'אין כאן תמונות כאלה', subtitle: 'נסה סינון אחר');

  Widget _duplicates(Suggestions s) {
    final groups = [
      for (final g in s.duplicates)
        if (_filter(g.ids).isNotEmpty) g,
    ];
    if (groups.isEmpty) return _empty();
    final all = [for (final g in groups) ...g.extra];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: Gap.l),
      itemCount: groups.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return _summary(all, 'הכוכב מסמן את המומלצת לשמירה. תמונות עם פנים ומועדפים לא יסומנו אוטומטית');
        return _GroupCard(
          group: groups[i - 1],
          bytes: _bytes(groups[i - 1].extra),
          marked: groups[i - 1].ids.where(_selected.contains).length,
          deleting: _deleting,
          tile: _tile,
          onBest: () {
            _best(groups[i - 1]);
            if (i < groups.length) {
              final position = Scrollable.of(context).position;
              final height = context.size?.height ?? 0;
              position.animateTo(
                (position.pixels + height).clamp(0, position.maxScrollExtent),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
              );
            }
          },
          onKeep: (ids) {
            _before = null;
            _keepGroup(ids);
          },
          onDelete: (ids) => _delete([
            for (final id in ids)
              if (_selected.contains(id)) id,
          ]),
        );
      },
    );
  }

  Widget _sections(int kind, List<(IconData, String, List<int>)> sections) {
    final shown = [
      for (final (icon, title, ids) in sections)
        if (_filter(ids).isNotEmpty) (icon, title, _filter(ids)),
    ];
    if (shown.isEmpty) return _empty();
    final width = MediaQuery.sizeOf(context).width;
    final columns = (width / 120).floor().clamp(3, 8);
    final all = [for (final e in shown) ...e.$3];
    const hints = [
      'מסומנות בפח אדום. תמונות עם אנשים לא מסומנות',
      'קבלות ומסמכים לא מסומנים מראש',
      'הזיהוי לפי התוכן. תמונות עם אנשים לא מסומנות',
    ];
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _summary(all, hints[kind])),
        for (final (icon, title, ids) in shown) ...[
          SliverToBoxAdapter(child: _sectionHeader(icon, title, ids)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.m),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _tile(ids, i),
                childCount: ids.length,
                addAutomaticKeepAlives: false,
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: Gap.l)),
      ],
    );
  }

  /// A section's title with its actions as icons on the same row.
  Widget _sectionHeader(IconData icon, String title, List<int> ids) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final all = ids.every(_selected.contains);
    final marked = [
      for (final id in ids)
        if (_selected.contains(id)) id,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.s, Gap.xs),
      child: Row(
        children: [
          Icon(icon, size: 20, color: cs.primary),
          const SizedBox(width: Gap.s),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title, style: t.titleSmall),
                  TextSpan(
                    text: '  ${count(ids.length)}',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: all ? 'בטל סימון' : 'סמן הכל',
            onPressed: () {
              _rememberMarks();
              setState(
                () =>
                    all ? _selected.removeAll(ids) : _selected.addAll(ids.where((id) => !model.favorites.contains(id))),
              );
            },
            icon: Icon(all ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
          ),
          _DeleteChip(count: marked.length, onPressed: marked.isEmpty || _deleting ? null : () => _delete(marked)),
        ],
      ),
    );
  }
}

/// A small red "delete N" button for one group or section.
class _DeleteChip extends StatelessWidget {
  const _DeleteChip({required this.count, required this.onPressed});
  final int count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'מחק רק את המסומנות כאן',
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          backgroundColor: cs.errorContainer,
          foregroundColor: cs.onErrorContainer,
          minimumSize: const Size(40, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        label: Text(count == 0 ? 'מחק' : 'מחק $count'),
      ),
    );
  }
}

/// One set of similar photos as a card: a short header with its actions on
/// one row, then the photos side by side.
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.bytes,
    required this.marked,
    required this.deleting,
    required this.tile,
    required this.onBest,
    required this.onKeep,
    required this.onDelete,
  });

  final DupGroup group;
  final int bytes, marked;
  final bool deleting;
  final Widget Function(List<int> ids, int i, {bool best}) tile;
  final VoidCallback onBest;
  final void Function(List<int> ids) onKeep;
  final void Function(List<int> ids) onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final g = group;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xs),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.s, Gap.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${count(g.ids.length)} תמונות דומות', style: t.titleSmall),
                        Text(bytesText(bytes), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'השוואה בהגדלה',
                    onPressed: () => compare(context, [g.keep, ...g.extra]),
                    icon: const Icon(Icons.compare),
                  ),
                  Tooltip(
                    message: 'לשמור את כולן',
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(40, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => onKeep(g.ids),
                      icon: const Icon(Icons.bookmark_added_outlined, size: 18),
                      label: const Text('שמור הכל'),
                    ),
                  ),
                  const SizedBox(width: Gap.xs),
                  _DeleteChip(count: marked, onPressed: marked == 0 || deleting ? null : () => onDelete(g.ids)),
                ],
              ),
              TextButton.icon(
                onPressed: deleting ? null : onBest,
                icon: const Icon(Icons.star_outline),
                label: const Text('שמור את הטובה ביותר'),
              ),
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: g.ids.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, j) => SizedBox(width: 112, child: tile(g.ids, j, best: g.ids[j] == g.keep)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spot {
  const _Spot(this.ids, this.index);
  final List<int> ids;
  final int index;
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.id,
    required this.selected,
    required this.onTap,
    required this.onOpen,
    required this.onLongPressStart,
    required this.onLongPressMove,
    required this.onLongPressEnd,
    this.best = false,
    this.face = false,
    this.name,
  });

  final int id;
  final bool selected, best, face;
  final String? name;
  final VoidCallback onTap, onOpen;
  final GestureLongPressStartCallback onLongPressStart;
  final GestureLongPressMoveUpdateCallback onLongPressMove;
  final GestureLongPressEndCallback onLongPressEnd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const shadow = [Shadow(blurRadius: 6, color: Colors.black54)];
    return GestureDetector(
      onTap: onTap,
      onLongPressStart: onLongPressStart,
      onLongPressMoveUpdate: onLongPressMove,
      onLongPressEnd: onLongPressEnd,
      child: AnimatedScale(
        scale: selected ? 0.92 : 1,
        duration: const Duration(milliseconds: 120),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(12), child: PhotoThumb(id)),
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: cs.error.withValues(alpha: 0.18),
                  border: Border.all(color: cs.error, width: 2.5),
                ),
              ),
            if (best)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.primary, width: 2.5),
                ),
              ),
            PositionedDirectional(
              top: 6,
              start: 6,
              child: selected
                  ? CircleAvatar(
                      radius: 13,
                      backgroundColor: cs.error,
                      child: Icon(Icons.delete_rounded, size: 16, color: cs.onError),
                    )
                  : best
                  ? CircleAvatar(
                      radius: 13,
                      backgroundColor: cs.primary,
                      child: Icon(Icons.star_rounded, size: 17, color: cs.onPrimary),
                    )
                  : const Icon(Icons.circle_outlined, color: Colors.white, size: 24, shadows: shadow),
            ),
            PositionedDirectional(
              top: 0,
              end: 0,
              child: Tooltip(
                message: 'פתח',
                child: GestureDetector(
                  onTap: onOpen,
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.open_in_full_rounded, color: Colors.white, size: 18, shadows: shadow),
                  ),
                ),
              ),
            ),
            if (face || name != null)
              PositionedDirectional(
                bottom: 6,
                start: 6,
                end: 6,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.face_rounded, size: 13, color: Colors.white),
                          if (name != null) ...[
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                name!,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReviewResult {
  const _ReviewResult(this.delete, this.keep, this.deleteNow);
  final Set<int> delete, keep;
  final bool deleteNow;
}

/// One photo at a time, as cards: swipe left to mark for deletion, right to
/// keep. At the end everything marked is deleted together (Android confirms).
class CardReview extends StatefulWidget {
  const CardReview({super.key, required this.ids, required this.selected});
  final List<int> ids;
  final Set<int> selected;

  @override
  State<CardReview> createState() => _CardReviewState();
}

class _CardReviewState extends State<CardReview> with SingleTickerProviderStateMixin {
  final Set<int> _delete = {};
  final Set<int> _keep = {};
  final List<int> _history = [];
  int _i = 0;
  double _dx = 0;
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  double _flyFrom = 0, _flyTo = 0;

  @override
  void initState() {
    super.initState();
    _fly.addListener(() => setState(() => _dx = _flyFrom + (_flyTo - _flyFrom) * Curves.easeOut.transform(_fly.value)));
  }

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  bool get _done => _i >= widget.ids.length;

  Future<void> _decide(bool delete) async {
    if (_done || _fly.isAnimating) return;
    HapticFeedback.selectionClick();
    final w = MediaQuery.sizeOf(context).width;
    _flyFrom = _dx;
    _flyTo = delete ? -w * 1.3 : w * 1.3;
    await _fly.forward(from: 0);
    final id = widget.ids[_i];
    setState(() {
      (delete ? _delete : _keep).add(id);
      (delete ? _keep : _delete).remove(id);
      _history.add(id);
      _i++;
      _dx = 0;
    });
  }

  void _undo() {
    if (_history.isEmpty) return;
    final id = _history.removeLast();
    setState(() {
      _delete.remove(id);
      _keep.remove(id);
      _i--;
      _dx = 0;
    });
  }

  void _finish(bool deleteNow) {
    Navigator.pop(context, _ReviewResult(Set.of(_delete), Set.of(_keep), deleteNow));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final n = widget.ids.length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(false);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_done ? 'סיימת' : '${_i + 1} מתוך $n'),
          actions: [
            IconButton(
              tooltip: 'חזרה אחת',
              icon: const Icon(Icons.undo_rounded),
              onPressed: _history.isEmpty ? null : _undo,
            ),
          ],
        ),
        body: SafeArea(child: _done ? _summary(cs, t) : _card(cs, t)),
      ),
    );
  }

  Widget _card(ColorScheme cs, TextTheme t) {
    final id = widget.ids[_i];
    final w = MediaQuery.sizeOf(context).width;
    final p = (_dx / (w * 0.35)).clamp(-1.0, 1.0);
    final suggested = widget.selected.contains(id);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            suggested ? 'הצעתי למחוק את זו' : 'לא הצעתי למחוק את זו',
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (_dx < -w * 0.25 || v < -900) {
                _decide(true);
              } else if (_dx > w * 0.25 || v > 900) {
                _decide(false);
              } else {
                _flyFrom = _dx;
                _flyTo = 0;
                _fly.forward(from: 0);
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Transform.translate(
                offset: Offset(_dx, 0),
                child: Transform.rotate(
                  angle: p * 0.12,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: cs.surfaceContainerHighest,
                          child: _CardPhoto(key: ValueKey(id), id: id),
                        ),
                      ),
                      if (p.abs() > 0.05)
                        Align(
                          alignment: p < 0 ? Alignment.topRight : Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Opacity(
                              opacity: p.abs(),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: p < 0 ? cs.error : Colors.green.shade700,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  child: Text(
                                    p < 0 ? 'למחיקה' : 'לשמור',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Directionality(
            // Buttons sit on the side of their swipe: delete left, keep right.
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
                    onPressed: () => _decide(true),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('למחיקה'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _decide(false),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: const Text('לשמור'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _summary(ColorScheme cs, TextTheme t) {
    final a = model.analysis;
    final bytes = a == null ? 0 : _delete.fold<int>(0, (s, id) => s + a.size(id));
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'סימנת ${count(_delete.length)} למחיקה ו-${count(_keep.length)} לשמירה',
            style: t.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          if (_delete.isNotEmpty)
            Text('המחיקה תפנה ${bytesText(bytes)}. אנדרואיד יבקש אישור אחד לכולן.', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          if (_delete.isNotEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => _finish(true),
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text('מחק ${count(_delete.length)} תמונות'),
            ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _finish(false), child: const Text('חזרה לרשימה בלי למחוק')),
        ],
      ),
    );
  }
}

/// The card's photo: the small picture at once, then a sharp one.
class _CardPhoto extends StatefulWidget {
  const _CardPhoto({super.key, required this.id});
  final int id;

  @override
  State<_CardPhoto> createState() => _CardPhotoState();
}

class _CardPhotoState extends State<_CardPhoto> {
  Uint8List? _full;

  @override
  void initState() {
    super.initState();
    Native.image(widget.id, 1600)
        .then((b) {
          if (mounted && b != null) setState(() => _full = b);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final full = _full;
    return Stack(
      fit: StackFit.expand,
      children: [
        PhotoThumb(widget.id, fit: BoxFit.contain, background: false),
        if (full != null) Image.memory(full, fit: BoxFit.contain, gaplessPlayback: true),
      ],
    );
  }
}
