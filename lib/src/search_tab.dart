// The search tab: one search box, and before searching the ways in:
// people, ready-made albums, recent searches and ideas.

import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'album.dart';
import 'documents.dart';
import 'format.dart';
import 'grid.dart';
import 'learning.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'people_page.dart';
import 'shell.dart';
import 'story.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'when_where.dart';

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

  // Narrowing the results: chips that are on, and what they need to know.
  List<int>? _refineFor;
  final _on = <String>{};
  bool _events = false;
  Map<int, int> _kinds = const {};
  Map<int, String> _placeOf = const {};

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

  static final _notThis = PhotoAction(Icons.thumb_down_alt_outlined, 'לא זה', askCorrection);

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
          child: GridScope(
            action: m.mode == Mode.search && m.searchWords.isNotEmpty ? _notThis : null,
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
    if (!m.videoAccess) {
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, 0),
            child: StatusCard(
              icon: Icons.videocam_outlined,
              title: 'אפשר לחפש גם בתוך הסרטונים. צריך לאשר לאפליקציה לקרוא אותם.',
              action: TextButton(onPressed: m.requestVideoAccess, child: const Text('אפשר')),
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
      onTap: () => _push(PersonPage(id: p.id)),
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
    add('סרטונים', Icons.videocam_outlined, m.videos, () => _push(AlbumPage(title: 'סרטונים', ids: m.videos)));
    add('ביום הזה', Icons.history_edu_rounded, m.memories, () => openPhotos(context, m.memories, 0));
    return out;
  }

  // ------------------------------------------------------------ results

  /// Loads what the chips need for a new set of results.
  void _prepareRefine(AppModel m) {
    if (identical(_refineFor, m.results)) return;
    _refineFor = m.results;
    _on.clear();
    _events = false;
    _kinds = const {};
    _placeOf = const {};
    final ids = m.results.take(400).toList();
    if (ids.isEmpty) return;
    final mine = m.results;
    Native.kinds(ids)
        .then((k) {
          if (!mounted || !identical(_refineFor, mine) || k.length != ids.length) return;
          setState(() => _kinds = {for (var i = 0; i < ids.length; i++) ids[i]: k[i]});
        })
        .catchError((_) {});
    Native.places(ids)
        .then((p) {
          if (!mounted || !identical(_refineFor, mine) || p.length != ids.length * 2) return;
          final out = <int, String>{};
          for (var i = 0; i < ids.length; i++) {
            final name = placeName(p[2 * i], p[2 * i + 1]);
            if (name != null) out[ids[i]] = name;
          }
          setState(() => _placeOf = out);
        })
        .catchError((_) {});
  }

  /// The chips that would narrow these results, most useful first.
  List<(String, String, Widget?)> _refineChips(AppModel m) {
    final ids = m.results.take(m.strong > 0 ? m.strong : 60).toList();
    final out = <(String, String, Widget?)>[];
    if (ids.length < 4) return out;
    // Years.
    final years = <int, int>{};
    for (final id in ids) {
      final d = m.dateOf(id);
      if (d != null) years[d.year] = (years[d.year] ?? 0) + 1;
    }
    if (years.length > 1) {
      final top = years.keys.toList()..sort((a, b) => years[b]!.compareTo(years[a]!));
      for (final y in top.take(3)) {
        out.add(('y$y', '$y', null));
      }
    }
    // Named people in the results.
    final shown = ids.toSet();
    final people = [
      for (final p in m.people.people)
        if (p.named) (p, p.photos.where(shown.contains).length),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    for (final (p, n) in people.take(3)) {
      if (n == 0 || n == ids.length) continue;
      out.add(('p${p.id}', p.name, FaceAvatar(p.cover, size: 22)));
    }
    // Places.
    final places = <String, int>{};
    for (final id in ids) {
      final name = _placeOf[id];
      if (name != null) places[name] = (places[name] ?? 0) + 1;
    }
    if (places.length > 1) {
      final top = places.keys.toList()..sort((a, b) => places[b]!.compareTo(places[a]!));
      for (final name in top.take(2)) {
        out.add(('l$name', name, null));
      }
    }
    if (m.results.any(m.isVideo) && !m.results.every(m.isVideo)) {
      out.insert(0, ('videos', 'סרטונים', const Icon(Icons.videocam_outlined, size: 18)));
    }
    if (ids.any((id) => (_kinds[id] ?? 0) & 1 != 0)) out.add(('noShots', 'בלי צילומי מסך', null));
    if (ids.any((id) => (_kinds[id] ?? 0) & 2 != 0)) out.add(('noWa', 'בלי וואטסאפ', null));
    return out;
  }

  /// The results with the chips that are on.
  List<int> _refined(AppModel m) {
    if (_on.isEmpty) return m.results;
    final years = {
      for (final k in _on)
        if (k.startsWith('y')) int.parse(k.substring(1)),
    };
    final places = {
      for (final k in _on)
        if (k.startsWith('l')) k.substring(1),
    };
    final people = <int>{};
    for (final k in _on) {
      if (k.startsWith('p')) people.addAll(m.people.byId(k.substring(1))?.photos ?? const []);
    }
    final hasPeople = _on.any((k) => k.startsWith('p'));
    return [
      for (final id in m.results)
        if ((years.isEmpty || years.contains(m.dateOf(id)?.year)) &&
            (places.isEmpty || places.contains(_placeOf[id])) &&
            (!hasPeople || people.contains(id)) &&
            (!_on.contains('videos') || m.isVideo(id)) &&
            !(_on.contains('noShots') && (_kinds[id] ?? 0) & 1 != 0) &&
            !(_on.contains('noWa') && (_kinds[id] ?? 0) & 2 != 0))
          id,
    ];
  }

  /// Photos taken close together (a few hours apart) as one event, the
  /// events in the order of their best match.
  List<List<int>> _eventsOf(List<int> ids) {
    final rank = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    final dated = ids.where((id) => model.dateOf(id) != null).toList()
      ..sort((a, b) => model.dateOf(a)!.compareTo(model.dateOf(b)!));
    final events = <List<int>>[];
    for (final id in dated) {
      final d = model.dateOf(id)!;
      if (events.isNotEmpty && d.difference(model.dateOf(events.last.last)!).inHours < 5) {
        events.last.add(id);
      } else {
        events.add([id]);
      }
    }
    final undated = ids.where((id) => model.dateOf(id) == null).toList();
    if (undated.isNotEmpty) events.add(undated);
    int best(List<int> e) => e.map((id) => rank[id]!).reduce((a, b) => a < b ? a : b);
    events.sort((a, b) => best(a).compareTo(best(b)));
    for (final e in events) {
      e.sort((a, b) => rank[a]!.compareTo(rank[b]!));
    }
    return events;
  }

  List<Widget> _results(AppModel m) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    _prepareRefine(m);
    final strongSet = m.results.take(m.strong).toSet();
    final ids = _refined(m);
    final strong = _on.isEmpty ? m.strong : ids.where(strongSet.contains).length;
    final summary = m.mode == Mode.similar
        ? (strong > 0 ? '${count(strong)} דומות מאוד' : 'הכי קרובות')
        : strong > 0
        ? '${count(strong)} תמונות מתאימות'
        : ids.isEmpty
        ? ''
        : 'אין התאמה ברורה. אלה הכי קרובות';
    final chips = <Widget>[
      if (m.mode == Mode.search && m.searchedFor.isNotEmpty) _chip(Icons.translate_rounded, m.searchedFor, ltr: true),
      if (m.filterLabel.isNotEmpty) _chip(Icons.event_rounded, m.filterLabel),
    ];
    final refine = m.mode == Mode.search ? _refineChips(m) : const <(String, String, Widget?)>[];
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
      if (refine.isNotEmpty || m.results.length >= 6)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(Gap.l, 2, Gap.l, 6),
              children: [
                if (m.results.length >= 6)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: Gap.s),
                    child: FilterChip(
                      avatar: Icon(Icons.event_note_rounded, size: 18, color: _events ? cs.onSecondaryContainer : null),
                      showCheckmark: false,
                      label: const Text('לפי אירוע'),
                      selected: _events,
                      onSelected: (v) => setState(() => _events = v),
                    ),
                  ),
                for (final (key, label, avatar) in refine)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: Gap.s),
                    child: FilterChip(
                      avatar: avatar,
                      label: Text(label),
                      selected: _on.contains(key),
                      onSelected: (v) {
                        setState(() => v ? _on.add(key) : _on.remove(key));
                        _toTop();
                      },
                    ),
                  ),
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
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.image_search_rounded,
            title: 'לא מצאתי תמונות',
            subtitle: _on.isEmpty ? 'נסה מילים אחרות' : 'נסה להוריד אחד מהמסננים',
          ),
        ),
      );
      return out;
    }
    if (_events) {
      final shown = strong > 0 ? ids.take(strong).toList() : ids.take(60).toList();
      for (final e in _eventsOf(shown)) {
        final d = model.dateOf(e.first);
        final places = <String, int>{};
        for (final id in e) {
          final p = _placeOf[id];
          if (p != null) places[p] = (places[p] ?? 0) + 1;
        }
        final place = places.isEmpty
            ? null
            : (places.keys.toList()..sort((a, b) => places[b]!.compareTo(places[a]!))).first;
        out.add(
          SliverToBoxAdapter(
            child: _EventHeader(
              title: d == null ? 'בלי תאריך' : dayLabel(d),
              subtitle: [?place, '${count(e.length)} תמונות'].join(' · '),
              onPlay: e.length >= 3
                  ? () => openStory(
                      context,
                      [...e]
                        ..sort((a, b) => (model.dateOf(a) ?? DateTime(0)).compareTo(model.dateOf(b) ?? DateTime(0))),
                      title: d == null ? m.query : dayLabel(d),
                      subtitle: place ?? '',
                    )
                  : null,
            ),
          ),
        );
        out.addAll(photoGrid(context, e));
      }
      return out;
    }
    // The best matches first, big: one large photo and two beside it.
    var rest = 0;
    if (ids.length >= 3 && strong >= 3) {
      out.add(SliverToBoxAdapter(child: _BestMatches(ids: ids)));
      rest = 3;
    }
    final split = strong.clamp(rest, ids.length);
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

class _EventHeader extends StatelessWidget {
  const _EventHeader({required this.title, required this.subtitle, this.onPlay});
  final String title, subtitle;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, 18, Gap.s, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                Text(subtitle, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          if (onPlay != null)
            IconButton.filledTonal(tooltip: 'סיפור', onPressed: onPlay, icon: const Icon(Icons.play_arrow_rounded)),
        ],
      ),
    );
  }
}
