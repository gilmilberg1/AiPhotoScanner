// The search tab: one search box, and before searching the ways in:
// people, ready-made albums, recent searches and ideas.

import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'album.dart';
import 'documents.dart';
import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'people_page.dart';
import 'shell.dart';
import 'thumbs.dart';
import 'ui.dart';

class SearchTab extends StatefulWidget {
  const SearchTab({super.key});

  @override
  State<SearchTab> createState() => SearchTabState();
}

class SearchTabState extends State<SearchTab> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;

  static const ideas = ['ים', 'שקיעה', 'עוגת יום הולדת', 'כלב', 'אוכל', 'שלג', 'פרחים', 'טיול בטבע', 'מסיבה', 'אוטו'];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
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
    if (v.trim().isEmpty) return;
    _debounce?.cancel();
    _focus.unfocus();
    model.remember(v.trim());
    model.search(v.trim()).then((_) => _toTop());
  }

  void _changed(String v) {
    _debounce?.cancel();
    if (v.trim().isEmpty) {
      model.clear();
      return;
    }
    // While typing the screen shows suggestions; Enter or a suggestion searches.
  }

  void searchFor(String q) {
    _text.text = q;
    _submit(q);
  }

  void clear() {
    _debounce?.cancel();
    _text.clear();
    _focus.unfocus();
    model.clear();
    _toTop();
  }

  Future<void> _voice() async {
    _debounce?.cancel();
    final heard = await Native.listen();
    if (!mounted) return;
    if (heard == null) {
      toast(context, 'לא נמצא בטלפון זיהוי דיבור. אפשר להפעיל אותו בהגדרות של Google.');
      return;
    }
    if (heard.trim().isNotEmpty) searchFor(heard.trim());
  }

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// Puts the cursor in the search box (when the tab is opened from the bar).
  void focus() {
    if (model.mode == Mode.gallery && _text.text.isEmpty) _focus.requestFocus();
  }

  bool get _suggesting => _focus.hasFocus && _text.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final m = model;
    final showing = m.mode != Mode.gallery;
    return Column(
      children: [
        Expanded(
          child: PinchColumns(
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                if (m.selecting && showing)
                  SelectionBar(ids: m.results)
                else
                  SliverAppBar(
                    floating: true,
                    snap: true,
                    automaticallyImplyLeading: false,
                    leading: showing && !_suggesting
                        ? IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'חזרה', onPressed: clear)
                        : null,
                    toolbarHeight: 64,
                    title: showing && !_suggesting
                        ? Text(m.mode == Mode.similar ? 'תמונות דומות' : m.query)
                        : const TabTitle('חיפוש'),
                  ),
                if (_suggesting) ..._suggestions(m) else if (showing) ..._results(m) else ..._explore(m),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
        if (!m.selecting) _box(m),
      ],
    );
  }

  // ------------------------------------------------------------ while typing

  List<Widget> _suggestions(AppModel m) {
    final q = _text.text.trim();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final people = m.people.people.where((p) => p.name.contains(q) || q.contains(p.name)).take(4).toList();
    final recent = m.recent.where((r) => r.contains(q) && r != q).take(4).toList();
    final more = ideas.where((r) => r.contains(q) && r != q && !recent.contains(r)).take(4).toList();
    Widget row(Widget lead, String text, VoidCallback onTap, {String? sub}) => ListTile(
      contentPadding: const EdgeInsetsDirectional.only(start: Gap.l, end: Gap.l),
      leading: SizedBox(width: 40, child: Center(child: lead)),
      title: Text(text, style: t.bodyLarge),
      subtitle: sub == null ? null : Text(sub, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      onTap: onTap,
    );
    return [
      SliverList.list(
        children: [
          row(Icon(Icons.search_rounded, color: cs.primary), 'חפש "$q"', () => _submit(q)),
          for (final p in people)
            row(FaceAvatar(p.cover, size: 36), p.name, () => searchFor(p.name), sub: '${count(p.count)} תמונות'),
          for (final r in recent) row(Icon(Icons.history_rounded, color: cs.onSurfaceVariant), r, () => searchFor(r)),
          for (final r in more)
            row(Icon(Icons.lightbulb_outline_rounded, color: cs.onSurfaceVariant), r, () => searchFor(r)),
        ],
      ),
    ];
  }

  /// The search box sits at the bottom, where the thumb is.
  Widget _box(AppModel m) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.m, Gap.xs, Gap.m, Gap.s),
      child: Material(
        color: cs.surfaceContainerHighest,
        elevation: 0,
        borderRadius: BorderRadius.circular(28),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: Gap.l, end: Gap.s),
              child: m.searching
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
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
                  hintText: 'חפש: ים, עוגה, נועה בקיץ…',
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ),
            if (_text.text.isNotEmpty) TextButton(onPressed: clear, child: const Text('נקה')),
            IconButton(icon: const Icon(Icons.mic_none_rounded), tooltip: 'חיפוש קולי', onPressed: _voice),
            const SizedBox(width: Gap.xs),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ before searching

  List<Widget> _explore(AppModel m) {
    final out = <Widget>[];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final people = [...m.people.people, ...m.people.groups.take(8)];
    if (people.isNotEmpty) {
      out.add(
        SliverToBoxAdapter(
          child: SectionTitle('אנשים', action: 'הכל', onAction: () => AppShellState.of(context)?.go(2)),
        ),
      );
      out.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Gap.l),
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gap.m),
              itemBuilder: (context, i) => _person(people[i]),
            ),
          ),
        ),
      );
    }
    final cats = _categories(m);
    if (cats.isNotEmpty) {
      out.add(const SliverToBoxAdapter(child: SectionTitle('אלבומים אוטומטיים')));
      out.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.l),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: Gap.s,
              crossAxisSpacing: Gap.s,
              childAspectRatio: 1.55,
            ),
            delegate: SliverChildListDelegate(cats),
          ),
        ),
      );
    }
    if (m.recent.isNotEmpty) {
      out.add(const SliverToBoxAdapter(child: SectionTitle('חיפושים אחרונים')));
      out.add(
        SliverList.list(
          children: [
            for (final r in m.recent.take(5))
              ListTile(
                contentPadding: const EdgeInsetsDirectional.only(start: Gap.l, end: Gap.s),
                leading: Icon(Icons.history_rounded, color: cs.onSurfaceVariant),
                title: Text(r, style: t.bodyLarge),
                onTap: () => searchFor(r),
              ),
          ],
        ),
      );
    }
    out.add(const SliverToBoxAdapter(child: SectionTitle('רעיונות לחיפוש')));
    out.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.l),
          child: Wrap(
            spacing: Gap.s,
            runSpacing: Gap.s,
            children: [for (final q in ideas) ActionChip(label: Text(q), onPressed: () => searchFor(q))],
          ),
        ),
      ),
    );
    return out;
  }

  Widget _person(PersonInfo p) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => p.named ? _push(PersonPage(id: p.id)) : askName(context, p),
      child: SizedBox(
        width: 76,
        child: Column(
          children: [
            const SizedBox(height: Gap.xs),
            FaceAvatar(p.cover, size: 72),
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

  List<Widget> _categories(AppModel m) {
    final s = m.suggestions;
    final out = <Widget>[];
    void add(String title, IconData icon, List<int> ids, VoidCallback onTap) {
      if (ids.isNotEmpty) out.add(_Category(title: title, icon: icon, ids: ids, onTap: onTap));
    }

    if (s != null) {
      final docs = [for (final l in s.documents.values) ...l];
      add('מסמכים וקבלות', Icons.receipt_long_rounded, docs, () => _push(const DocumentsPage()));
      add(
        'צילומי מסך',
        Icons.screenshot_outlined,
        s.screenshots,
        () => _push(AlbumPage(title: 'צילומי מסך', ids: s.screenshots)),
      );
      final wa = [for (final l in s.whatsapp.values) ...l];
      add('וואטסאפ', Icons.chat_outlined, wa, () => _push(AlbumPage(title: 'התקבלו בוואטסאפ', ids: wa)));
    }
    add('ביום הזה', Icons.history_edu_rounded, m.memories, () => openPhotos(context, m.memories, 0));
    return out;
  }

  // ------------------------------------------------------------ results

  List<Widget> _results(AppModel m) {
    final t = Theme.of(context).textTheme;
    final ids = m.results;
    final summary = m.mode == Mode.similar
        ? (m.strong > 0 ? '${count(m.strong)} דומות מאוד' : 'הכי קרובות')
        : m.strong > 0
        ? '${count(m.strong)} תמונות מתאימות'
        : ids.isEmpty
        ? ''
        : 'אין התאמה ברורה. אלה הכי קרובות';
    final chips = <Widget>[
      if (m.mode == Mode.search && m.searchedFor.isNotEmpty) _chip(Icons.translate_rounded, m.searchedFor, ltr: true),
      if (m.filterLabel.isNotEmpty) _chip(Icons.event_rounded, m.filterLabel),
    ];
    final out = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
          child: Row(
            children: [
              if (m.mode == Mode.similar && m.similarTo != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: Gap.m),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(width: 48, height: 48, child: PhotoThumb(m.similarTo!)),
                  ),
                ),
              Expanded(child: Text(summary, style: t.titleSmall)),
              ...chips,
            ],
          ),
        ),
      ),
    ];
    if (m.message != null) {
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            child: StatusCard(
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
        ),
      );
    }
    if (ids.isEmpty && !m.searching) {
      out.add(
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(icon: Icons.image_search_rounded, title: 'לא מצאתי תמונות', subtitle: 'נסה מילים אחרות'),
        ),
      );
      return out;
    }
    // The best matches first, big: one large photo and two beside it.
    var rest = 0;
    if (ids.length >= 3 && m.strong >= 3) {
      out.add(SliverToBoxAdapter(child: _BestMatches(ids: ids)));
      rest = 3;
    }
    final split = m.strong.clamp(rest, ids.length);
    if (split > rest) {
      if (rest > 0) out.add(const SliverToBoxAdapter(child: SizedBox(height: 2)));
      out.addAll(photoGrid(context, ids, from: rest, to: split));
    }
    if (split < ids.length) {
      out.add(SliverToBoxAdapter(child: GridHeading(split == 0 ? 'הכי קרובות' : 'קרובות פחות')));
      out.addAll(photoGrid(context, ids, from: split));
    }
    return out;
  }

  Widget _chip(IconData icon, String text, {bool ltr = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: Gap.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  text,
                  textDirection: ltr ? TextDirection.ltr : null,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Category extends StatelessWidget {
  const _Category({required this.title, required this.icon, required this.ids, required this.onTap});
  final String title;
  final IconData icon;
  final List<int> ids;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PhotoThumb(ids.first),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xC0000000), Color(0x10000000)],
                ),
              ),
            ),
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 10,
              child: Row(
                children: [
                  Icon(icon, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(count(ids.length), style: t.labelMedium?.copyWith(color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BestMatches extends StatelessWidget {
  const _BestMatches({required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final small = (w - 4) / 3;
    final big = small * 2 + 2;
    Widget tile(int i, double size) => SizedBox(
      width: size,
      height: size,
      child: PhotoTile(ids: ids, index: i),
    );
    return SizedBox(
      height: big,
      child: Row(
        children: [
          tile(0, big),
          const SizedBox(width: 2),
          Column(children: [tile(1, small), const SizedBox(height: 2), tile(2, small)]),
        ],
      ),
    );
  }
}
