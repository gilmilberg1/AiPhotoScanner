import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'home.dart' show count;
import 'model.dart';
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

class _CleanupPageState extends State<CleanupPage> {
  final Set<int> _selected = {};
  Suggestions? _seeded;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.analyze());
  }

  void _seed(Suggestions s) {
    if (identical(_seeded, s)) return;
    final first = _seeded == null;
    _seeded = s;
    final all = _all(s);
    if (first) {
      _selected
        ..clear()
        ..addAll(s.preselected());
    } else {
      _selected.retainAll(all);
    }
  }

  Set<int> _all(Suggestions s) => {
    for (final g in s.duplicates) ...g.ids,
    for (final l in s.bad.values) ...l,
    ...s.screenshots,
    for (final l in s.whatsapp.values) ...l,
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

  Future<void> _delete() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    setState(() => _deleting = true);
    try {
      final d = await model.deletePhotos(ids);
      if (!mounted) return;
      if (d.ids.isEmpty) {
        toast(context, 'לא נמחקה אף תמונה');
      } else {
        setState(() => _selected.removeAll(d.ids));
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
        return DefaultTabController(
          length: 4,
          initialIndex: widget.initialTab.clamp(0, 3),
          child: Scaffold(
            appBar: AppBar(
              title: const Text('ניקוי הגלריה'),
              actions: [
                IconButton(
                  tooltip: 'נתח מחדש',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: model.analyzing ? null : () => model.analyze(force: true),
                ),
              ],
              bottom: s == null ? null : TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: tabs),
            ),
            body: body,
            bottomNavigationBar: _bottom(),
          ),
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
                label: Text(n == 0 ? 'בחר תמונות למחיקה' : 'מחק ${count(n)} תמונות · ${bytesText(_bytes(_selected))}'),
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
          'לחיצה מסמנת או מבטלת, לחיצה ארוכה פותחת את התמונה.',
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${count(g.ids.length)} תמונות דומות · אפשר לפנות ${bytesText(saving)}',
                      style: t.titleSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _keepGroup(g.ids),
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: const Text('לשמור את כולן'),
                  ),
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
                      child: _PickTile(
                        id: id,
                        selected: _selected.contains(id),
                        badge: id == g.keep ? 'לשמור' : null,
                        badgeColor: cs.primary,
                        onTap: () => _toggle(id),
                        onLongPress: () => _open(g.ids, j),
                      ),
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
              child: Row(
                children: [
                  Expanded(
                    child: Text('$title · ${count(ids.length)} · ${bytesText(_bytes(ids))}', style: t.titleSmall),
                  ),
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
                (context, i) => _PickTile(
                  id: ids[i],
                  selected: _selected.contains(ids[i]),
                  onTap: () => _toggle(ids[i]),
                  onLongPress: () => _open(ids, i),
                ),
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

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.id,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.badge,
    this.badgeColor,
  });

  final int id;
  final bool selected;
  final VoidCallback onTap, onLongPress;
  final String? badge;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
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
            child: Icon(
              selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: selected ? cs.error : Colors.white,
              shadows: const [Shadow(blurRadius: 4)],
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
