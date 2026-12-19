import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'home.dart' show count;
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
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
          ..addAll(s.preselectedIn(t));
      } else {
        _marks[t].retainAll(_tabIds(s, t));
      }
    }
  }

  /// Deletes only what is marked in this one group or section.
  Widget _deleteHere(List<int> ids, String label) {
    final marked = [
      for (final id in ids)
        if (_selected.contains(id)) id,
    ];
    final cs = Theme.of(context).colorScheme;
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: cs.error),
      onPressed: marked.isEmpty || _deleting ? null : () => _delete(marked),
      icon: const Icon(Icons.delete_outline_rounded, size: 18),
      label: Text(marked.isEmpty ? label : '$label (${count(marked.length)})'),
    );
  }

  void _unmarkAll() {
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

  void _toggle(int id) {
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

  Widget _tile(List<int> ids, int i, {String? badge, Color? badgeColor}) {
    final id = ids[i];
    return MetaData(
      metaData: _Spot(ids, i),
      behavior: HitTestBehavior.opaque,
      child: _PickTile(
        id: id,
        selected: _selected.contains(id),
        badge: badge,
        badgeColor: badgeColor,
        onTap: () => _toggle(id),
        onOpen: () => _open(ids, i),
        onLongPressStart: (_) {
          HapticFeedback.mediumImpact();
          setState(() {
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
      if (_dragTo) {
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
    if (ids.isEmpty) return;
    final r = await Navigator.of(context).push(
      MaterialPageRoute<_ReviewResult>(
        builder: (_) => CardReview(ids: ids, selected: Set.of(_selected)),
      ),
    );
    if (r == null || !mounted) return;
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
      SnackBar(
        content: const Text('הקבוצה נשמרת ולא תוצע שוב'),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'ביטול',
          onPressed: () async {
            await model.unkeepGroup(ids);
            if (mounted) setState(() => _selected.addAll(was));
          },
        ),
      ),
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
    final ids = (only ?? _selected).toList();
    if (ids.isEmpty) return;
    setState(() => _deleting = true);
    try {
      final d = await model.deletePhotos(ids);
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
        final tabs = s == null
            ? const <Tab>[]
            : [
                Tab(text: 'כפולות ודומות (${count(s.duplicates.fold(0, (n, g) => n + g.extra.length))})'),
                Tab(text: 'לא מוצלחות (${count(s.bad.values.fold(0, (n, l) => n + l.length))})'),
                Tab(text: 'צילומי מסך (${count(s.screenshots.length)})'),
                Tab(text: 'וואטסאפ (${count(s.whatsapp.values.fold(0, (n, l) => n + l.length))})'),
              ];
        final body = s == null
            ? _loading()
            : TabBarView(
                controller: _tabs,
                children: [
                  _duplicates(s),
                  _sections([
                    ('מטושטשות', s.bad[Bad.blurry]!),
                    ('כהות מדי', s.bad[Bad.dark]!),
                    ('צולמו בטעות (רצפה, כיס, אצבע)', s.bad[Bad.accident]!),
                  ], intro: 'הצעות לפי חדות ותאורה. כדאי להעיף מבט לפני שמוחקים.'),
                  _sections([
                    (
                      'צילומי מסך מלפני יותר מחודש',
                      [
                        for (final id in s.screenshots)
                          if (s.oldScreenshots.contains(id)) id,
                      ],
                    ),
                    (
                      'צילומי מסך מהחודש האחרון',
                      [
                        for (final id in s.screenshots)
                          if (!s.oldScreenshots.contains(id)) id,
                      ],
                    ),
                  ], intro: 'מהישן לחדש. קבלות ומסמכים לא מסומנים מראש.'),
                  _sections(
                    [
                      ('ברכות ("בוקר טוב", חגים)', s.whatsapp[WaKind.greeting]!),
                      ('ממים ובדיחות', s.whatsapp[WaKind.meme]!),
                      ('שאר התמונות שהתקבלו בוואטסאפ', s.whatsapp[WaKind.other]!),
                    ],
                    intro:
                        'וואטסאפ לא שומר סימון "הועבר" בקובץ, אז הזיהוי לפי התוכן. '
                        'תמונות ששלחת בעצמך לא מוצגות כאן.',
                  ),
                ],
              );
        return Scaffold(
          appBar: AppBar(
            title: const Text('ניקוי הגלריה'),
            actions: [
              if (s != null)
                IconButton(
                  tooltip: 'אחת-אחת',
                  icon: const Icon(Icons.style_outlined),
                  onPressed: () => _review(_tabIds(s, _tabs.index)),
                ),
              if (s != null)
                IconButton(
                  tooltip: 'בטל את כל הסימונים בלשונית',
                  icon: const Icon(Icons.deselect_rounded),
                  onPressed: _selected.isEmpty ? null : _unmarkAll,
                ),
              IconButton(
                tooltip: 'נתח מחדש',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: model.analyzing ? null : () => model.analyze(force: true),
              ),
            ],
            bottom: s == null
                ? null
                : TabBar(controller: _tabs, isScrollable: true, tabAlignment: TabAlignment.start, tabs: tabs),
          ),
          body: body,
          bottomNavigationBar: _bottom(),
        );
      },
    );
  }

  Widget _loading() {
    final t = Theme.of(context).textTheme;
    final err = model.analyzeError;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (err == null) const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              err == null ? 'בודק את התמונות…' : 'הבדיקה נכשלה: $err',
              style: t.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              err == null ? 'מחפש כפולות, תמונות לא מוצלחות וצילומי מסך. בפעם הראשונה זה יכול לקחת חצי דקה.' : '',
              textAlign: TextAlign.center,
            ),
            if (err != null) TextButton(onPressed: () => model.analyze(force: true), child: const Text('נסה שוב')),
          ],
        ),
      ),
    );
  }

  Widget? _bottom() {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final n = _selected.length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (model.freedBytes > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'עד היום פינית ${bytesText(model.freedBytes)}',
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: n == 0 || _deleting ? null : _delete,
                icon: _deleting
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.delete_outline_rounded),
                label: Text(n == 0 ? 'סמן תמונות למחיקה' : 'מחק ${count(n)} מסומנות · ${bytesText(_bytes(_selected))}'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _note(String text) {
    final cs = Theme.of(context).colorScheme;
    final a = model.analysis;
    final scanning = model.scan.running;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        [
          text,
          if (scanning || (a?.unscanned ?? 0) > 0) 'הסריקה עוד לא הסתיימה, אז חלק מהתמונות עוד לא נבדקו.',
          'תמונה עם פח אדום מסומנת למחיקה; לחיצה עליה מבטלת. לחיצה ארוכה וגרירה מסמנות כמה בבת אחת. '
              'הסמל בפינה פותח את התמונה, וכפתור הכרטיסים למעלה עובר עליהן אחת-אחת.',
        ].join(' '),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _empty(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
    ),
  );

  Widget _duplicates(Suggestions s) {
    if (s.duplicates.isEmpty) return _empty('לא מצאתי תמונות כפולות או דומות מאוד.');
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: s.duplicates.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return _note(
            'בכל קבוצה התמונה הטובה ביותר מסומנת "לשמור", והשאר מסומנות למחיקה. '
            'כדי להשאיר קבוצה שלמה, לחץ "לשמור את כולן".',
          );
        }
        final g = s.duplicates[i - 1];
        final saving = _bytes(g.extra);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${count(g.ids.length)} תמונות דומות · אפשר לפנות ${bytesText(saving)}', style: t.titleSmall),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => _keepGroup(g.ids),
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: const Text('לשמור את כולן'),
                  ),
                  _deleteHere(g.ids, 'מחק את הקבוצה הזו'),
                ],
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: g.ids.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, j) {
                    final id = g.ids[j];
                    return SizedBox(
                      width: 118,
                      child: _tile(g.ids, j, badge: id == g.keep ? 'לשמור' : null, badgeColor: cs.primary),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sections(List<(String, List<int>)> sections, {required String intro}) {
    final t = Theme.of(context).textTheme;
    final shown = sections.where((e) => e.$2.isNotEmpty).toList();
    if (shown.isEmpty) return _empty('לא מצאתי כאן תמונות להציע למחיקה.');
    final width = MediaQuery.sizeOf(context).width;
    final columns = (width / 120).floor().clamp(3, 8);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _note(intro)),
        for (final (title, ids) in shown) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$title · ${count(ids.length)} · ${bytesText(_bytes(ids))}', style: t.titleSmall),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          if (ids.every(_selected.contains)) {
                            _selected.removeAll(ids);
                          } else {
                            _selected.addAll(ids);
                          }
                        }),
                        child: Text(ids.every(_selected.contains) ? 'בטל סימון' : 'סמן הכל'),
                      ),
                      _deleteHere(ids, 'מחק את אלה'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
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
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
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
    this.badge,
    this.badgeColor,
  });

  final int id;
  final bool selected;
  final VoidCallback onTap, onOpen;
  final GestureLongPressStartCallback onLongPressStart;
  final GestureLongPressMoveUpdateCallback onLongPressMove;
  final GestureLongPressEndCallback onLongPressEnd;
  final String? badge;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onLongPressStart: onLongPressStart,
      onLongPressMoveUpdate: onLongPressMove,
      onLongPressEnd: onLongPressEnd,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: PhotoThumb(id)),
          if (selected)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: cs.error.withValues(alpha: 0.22),
                border: Border.all(color: cs.error, width: 3),
              ),
            ),
          PositionedDirectional(
            top: 5,
            start: 5,
            child: selected
                ? DecoratedBox(
                    decoration: BoxDecoration(color: cs.error, borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.delete_rounded, size: 15, color: cs.onError),
                          const SizedBox(width: 2),
                          Text(
                            'למחיקה',
                            style: TextStyle(color: cs.onError, fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  )
                : const Icon(
                    Icons.radio_button_unchecked_rounded,
                    color: Colors.white,
                    shadows: [Shadow(blurRadius: 4)],
                  ),
          ),
          PositionedDirectional(
            top: 0,
            end: 0,
            child: GestureDetector(
              onTap: onOpen,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.fullscreen_rounded, color: Colors.white, size: 22, shadows: [Shadow(blurRadius: 4)]),
              ),
            ),
          ),
          if (badge != null)
            PositionedDirectional(
              bottom: 5,
              start: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    badge!,
                    style: TextStyle(color: cs.onPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
        ],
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
