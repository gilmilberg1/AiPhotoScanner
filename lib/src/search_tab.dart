import 'shortcuts.dart';
// The search tab: one search box, and before searching the ways in:
// people, ready-made albums, recent searches and ideas.

import 'dart:async';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'actions.dart';
import 'album.dart';
import 'documents.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'learning.dart';
import 'layout.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'shell.dart';
import 'story.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'when_where.dart';
import 'quiet.dart';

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

  void showSimilar() {
    _debounce?.cancel();
    _text.clear();
    _focus.unfocus();
    _toTop();
  }

  void top() {
    _toTop();
    if (model.mode == Mode.gallery) focus();
  }

  Future<void> byImage() async {
    if (model.gallery.isEmpty) {
      toast(context, 'אין תמונות לבחירה');
      return;
    }
    final id = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: model.gallery.length,
        itemBuilder: (_, i) {
          final id = model.gallery[i];
          return InkWell(onTap: () => Navigator.pop(c, id), child: PhotoThumb(id));
        },
      ),
    );
    if (id == null || !mounted) return;
    clear();
    await model.findSimilar(id);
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

  Future<void> voice() async {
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

  bool get _suggesting => _focus.hasFocus;

  @override
  Widget build(BuildContext context) => ModelBuilder(builder: _build);

  Widget _build(BuildContext context) {
    final m = model;
    final showing = m.mode != Mode.gallery;
    final top = MediaQuery.paddingOf(context).top;
    final withTitle = !showing && !_suggesting;
    return GridScope(
      action: m.mode == Mode.search && m.searchWords.isNotEmpty ? _notThis : null,
      child: PinchColumns(
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            if (m.selecting && showing && (AppShellState.of(context)?.tab ?? 1) == 1)
              SelectionBar(ids: _refined(m))
            else
              SliverPersistentHeader(
                pinned: true,
                delegate: _SearchHeader(top: top, withTitle: withTitle, box: _box(m)),
              ),
            if (_suggesting) ..._suggestions(m) else if (showing) ..._results(m) else ..._explore(m),
            SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ while typing

  List<Widget> _suggestions(AppModel m) {
    final q = _text.text.trim();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    if (q.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final r in {...m.pins, ...m.recent, 'היום', 'השבוע', 'החודש', 'השנה'})
                  ActionChip(label: Text(r), onPressed: () => searchFor(r)),
              ],
            ),
          ),
        ),
        if (m.people.people.isNotEmpty)
          SliverToBoxAdapter(
            child: _PeopleChain(
              people: m.people.people.take(8).toList(),
              onTap: (p) {
                _focus.unfocus();
                openAlbum(context, p.name, p.photos);
              },
            ),
          ),
        SliverToBoxAdapter(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final (label, ids) in [('סרטונים', m.videos), ('צילומי מסך', m.suggestions?.screenshots ?? <int>[])])
                if (ids.isNotEmpty)
                  ActionChip(
                    label: Text(label),
                    onPressed: () {
                      _focus.unfocus();
                      openAlbum(context, label, ids);
                    },
                  ),
              ActionChip(
                label: const Text('מסמכים'),
                onPressed: () {
                  _focus.unfocus();
                  _push(const DocumentsPage());
                },
              ),
            ],
          ),
        ),
      ];
    }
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

  /// The search box: a long piece of glass with the microphone in it.
  Widget _box(AppModel m) {
    final showing = m.mode != Mode.gallery;
    return SizedBox(
      height: 48,
      child: Glass(
        shape: const GlassCapsule(waist: .055),
        glow: 0.18,
        rim: .72,
        child: Row(
          children: [
            if (showing && !_suggesting)
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Aurora.text),
                tooltip: 'חזרה',
                onPressed: clear,
              )
            else
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
                child: m.searching
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                    : const Icon(Icons.search_rounded, color: Aurora.lilac),
              ),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                onSubmitted: _submit,
                onChanged: _changed,
                style: const TextStyle(fontFamily: 'Heebo', fontSize: 16, color: Aurora.text),
                cursorColor: Aurora.lilac,
                decoration: InputDecoration(
                  hintText: m.mode == Mode.similar && _text.text.isEmpty ? 'תמונות דומות' : 'חפש: ים, עוגה, נועה בקיץ…',
                  hintStyle: const TextStyle(color: Aurora.muted),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            if (_text.text.isEmpty)
              IconButton(tooltip: 'חיפוש לפי תמונה', onPressed: byImage, icon: const Icon(Icons.image_search)),
            if (showing && !_suggesting && _text.text.isNotEmpty)
              IconButton(
                tooltip: 'נעיצת חיפוש',
                onPressed: () => m.pin(_text.text.trim()),
                icon: Icon(m.pins.contains(_text.text.trim()) ? Icons.push_pin : Icons.push_pin_outlined),
              ),
            if (_text.text.isNotEmpty && (_suggesting || !showing))
              TextButton(onPressed: clear, child: const Text('נקה')),
            IconButton(
              icon: const Icon(Icons.mic_none_rounded, color: Aurora.lilac),
              tooltip: 'חיפוש קולי',
              onPressed: voice,
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ before searching

  List<Widget> _explore(AppModel m) {
    final out = <Widget>[];
    final people = [...m.people.people, ...m.people.groups.take(8)];
    if (people.isNotEmpty) {
      out.add(
        SliverToBoxAdapter(
          child: GlassSection('אנשים', action: 'הכל', onAction: () => AppShellState.of(context)?.go(2)),
        ),
      );
      out.add(
        SliverToBoxAdapter(
          child: _PeopleChain(people: people, onTap: (p) => openAlbum(context, p.name, p.photos)),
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
    if (cats.isNotEmpty || m.videos.isNotEmpty) {
      out.add(
        SliverToBoxAdapter(
          child: GlassSection(
            'אלבומים אוטומטיים',
            action: m.videos.isEmpty ? null : 'סרטונים',
            onAction: () => _push(AlbumPage(title: 'סרטונים', ids: m.videos)),
          ),
        ),
      );
      out.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 16,
              childAspectRatio: 1.45,
            ),
            delegate: SliverChildListDelegate(cats),
          ),
        ),
      );
    }
    if (m.recent.isNotEmpty || m.pins.isNotEmpty) {
      out.add(const SliverToBoxAdapter(child: GlassSection('חיפושים אחרונים')));
      out.add(
        const SliverToBoxAdapter(
          child: HintCard(
            id: 'search_history',
            icon: Icons.push_pin_outlined,
            text: 'לחיצה ארוכה נועצת חיפוש. החלקה ימינה מסירה אותו.',
          ),
        ),
      );
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final r in {...m.pins, ...m.recent})
                  Dismissible(
                    key: ValueKey('recent:$r'),
                    direction: DismissDirection.endToStart,
                    background: const Icon(Icons.delete_outline),
                    onDismissed: (_) {
                      final pinned = m.pins.contains(r);
                      m.forgetSearch(r);
                      toast(
                        context,
                        'החיפוש הוסר',
                        action: SnackBarAction(
                          label: 'ביטול',
                          onPressed: () {
                            m.remember(r);
                            if (pinned && !m.pins.contains(r)) m.pin(r);
                          },
                        ),
                      );
                    },
                    child: GestureDetector(
                      onLongPress: () => m.pin(r),
                      child: GlassChip(label: m.pins.contains(r) ? '★ $r' : r, onTap: () => searchFor(r)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (m.recent.isNotEmpty) out.add(const SliverToBoxAdapter(child: SizedBox(height: 26)));
    out.add(const SliverToBoxAdapter(child: GlassSection('רעיונות לחיפוש')));
    out.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final q in ideas) GlassChip(label: q, onTap: () => searchFor(q))],
          ),
        ),
      ),
    );
    return out;
  }

  List<Widget> _categories(AppModel m) {
    final s = m.suggestions;
    final out = <Widget>[];
    void add(String title, IconData icon, List<int> ids, VoidCallback onTap) {
      if (ids.isNotEmpty) out.add(_Category(title: title, icon: icon, ids: ids, onTap: onTap, seed: out.length));
    }

    if (s != null) {
      final docs = [for (final l in s.documents.values) ...l];

      add(
        'צילומי מסך',
        Icons.screenshot_outlined,
        s.screenshots,
        () => _push(AlbumPage(title: 'צילומי מסך', ids: s.screenshots)),
      );
      add('מסמכים וקבלות', Icons.receipt_long_rounded, docs, () => _push(const DocumentsPage()));
    }
    add('ביום הזה', Icons.history_edu_rounded, m.memories, () => openPhotos(context, m.memories, 0));
    if (s != null) {
      final wa = [for (final l in s.whatsapp.values) ...l];
      add('וואטסאפ', Icons.chat_outlined, wa, () => _push(AlbumPage(title: 'התקבלו בוואטסאפ', ids: wa)));
    }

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
    final wide = isLandscape(context);
    final actions = <Widget>[
      TextButton.icon(
        onPressed: () => addAlbum(context, ids),
        icon: const Icon(Icons.photo_album_outlined),
        label: const Text('שמירת תוצאות'),
      ),
      TextButton.icon(
        onPressed: () => shortcuts(context, 'הוספה לחיפוש', [
          for (final q in ['השנה', 'בקיץ שעבר', 'ליד הבית', 'בחו"ל', for (final p in m.people.people) p.name])
            (Icons.manage_search_rounded, q, () => searchFor('${m.query} $q')),
        ]),
        icon: const Icon(Icons.tune),
        label: const Text('סינון נוסף'),
      ),
    ];
    final out = <Widget>[
      if (ids.isNotEmpty && !m.selecting && !wide)
        SliverToBoxAdapter(
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: actions),
        ),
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
              // On its side the actions share the summary's row.
              if (wide && ids.isNotEmpty && !m.selecting) ...actions,
            ],
          ),
        ),
      ),
      if (m.senses.isNotEmpty)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView(
              key: const ValueKey('senses'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(Gap.l, 2, Gap.l, 6),
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: Gap.s, top: 10),
                  child: Text('התכוונת ל:', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                ),
                for (final (label, english) in m.senses)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: Gap.s),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text(label),
                      selected: m.meaning == english,
                      onSelected: (_) {
                        m.chooseMeaning(english);
                        _toTop();
                      },
                    ),
                  ),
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
    if (m.mode == Mode.search && m.searchWords.isNotEmpty && !m.selecting && ids.length > 3) {
      out.add(
        const SliverToBoxAdapter(
          child: HintCard(
            id: 'not_this_many',
            icon: Icons.thumb_down_alt_outlined,
            text: 'תמונות שלא שייכות? לחיצה ארוכה וגרירה בוחרת כמה יחד, ואז "לא זה" מסמן את כולן.',
          ),
        ),
      );
    }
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
        decoration: BoxDecoration(
          color: const Color(0x16FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x40CDBDFF)),
        ),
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
  const _Category({required this.title, required this.icon, required this.ids, required this.onTap, this.seed = 0});
  final String title;
  final IconData icon;
  final List<int> ids;
  final VoidCallback onTap;
  final int seed;

  @override
  Widget build(BuildContext context) {
    return Glass(
      shape: BlobShape(seed: seed * 5 + 2, wobble: 0.08, squircle: 2.55),
      glow: 0.3,
      onTap: onTap,
      image: ids.length < 3 || icon == Icons.history_edu_rounded || icon == Icons.receipt_long_rounded
          ? BigPhoto(ids.first, max: 480)
          : LayoutBuilder(
              builder: (context, box) {
                final chat = icon == Icons.chat_outlined;
                final columns = ids.length >= 12
                    ? 4
                    : ids.length >= 6
                    ? 3
                    : 2;
                final rows = (ids.length ~/ columns).clamp(1, 3);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!chat) ...[BigPhoto(ids.first, max: 360), const ColoredBox(color: Colors.black38)],
                    if (chat)
                      Column(
                        children: [
                          for (var row = 0; row < rows; row++)
                            Expanded(
                              child: Row(
                                children: [
                                  for (var j = 0; j < columns; j++)
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(.6),
                                        child: SizedBox.expand(child: PhotoThumb(ids[row * columns + j])),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      )
                    else
                      for (final i in [0, 2, 1])
                        Positioned(
                          left: box.maxWidth * (.14 + .2 * i),
                          top: box.maxHeight * (i == 1 ? .14 : .25),
                          width: box.maxWidth * .32,
                          height: box.maxHeight * .84,
                          child: Transform.rotate(
                            angle: (i - 1) * .18,
                            child: ClipRRect(borderRadius: BorderRadius.circular(5), child: PhotoThumb(ids[i])),
                          ),
                        ),
                  ],
                );
              },
            ),
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(21, 0, 8, 17),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: 15, shadows: const [Shadow(blurRadius: 8)]),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: onPhoto(12.5, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              Text(
                '${count(ids.length)} ${ids.length == 1 ? 'תמונה' : 'תמונות'}',
                style: onPhoto(10.5, weight: FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The people as round glass bubbles joined by glowing lines.
class _PeopleChain extends StatelessWidget {
  const _PeopleChain({required this.people, required this.onTap});
  final List<PersonInfo> people;
  final ValueChanged<PersonInfo> onTap;

  static const _size = 68.0, _pad = 23.0;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final n = people.length;
    final step = ((MediaQuery.sizeOf(context).width - _pad * 2 - _size) / 3).clamp(75.0, 110.0);
    double start(int i) => _pad + i * step + (i ~/ 4) * 25;
    final width = start(n - 1) + _size + _pad;
    double y(int i) => const [22.0, 0.0, 36.0, 9.0][i % 4];
    Offset center(int i) {
      final x = start(i) + _size / 2;
      return Offset(rtl ? width - x : x, y(i) + _size / 2);
    }

    return SizedBox(
      height: 132,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: SizedBox(
          width: width,
          height: 132,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: LinksPainter([
                    for (var i = 2; i < n; i++)
                      if (i % 4 >= 2) (center(i - 2), center(i)),
                    if (n == 2) (center(0), center(1)),
                  ], arch: true),
                ),
              ),
              for (var i = 0; i < n; i++)
                PositionedDirectional(
                  start: start(i) - 10,
                  top: y(i),
                  width: _size + 20,
                  child: GestureDetector(
                    onTap: () => onTap(people[i]),
                    child: Column(
                      children: [
                        SizedBox.square(
                          dimension: _size,
                          child: Glass(
                            shape: BlobShape.round(i + 11),
                            glow: .26,
                            rim: .75,
                            fade: false,
                            image: FaceAvatar(people[i].cover, size: _size),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          people[i].named ? people[i].name : 'מי זה?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Heebo',
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: people[i].named ? Aurora.text : Aurora.lilac,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The title and the search box; the title folds away when scrolling.
class _SearchHeader extends SliverPersistentHeaderDelegate {
  _SearchHeader({required this.top, required this.withTitle, required this.box});
  final double top;
  final bool withTitle;
  final Widget box;

  static const _box = 48.0 + 14, _title = 74.0;

  @override
  double get minExtent => top + _box;

  @override
  double get maxExtent => top + _box + (withTitle ? _title : 0);

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final fold = withTitle ? (shrinkOffset / _title).clamp(0.0, 1.0) : 1.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Aurora.night.withValues(alpha: 0.96 * (withTitle ? fold : 1)),
            Aurora.night.withValues(alpha: 0.85 * (withTitle ? fold : 1)),
            Aurora.night.withValues(alpha: 0),
          ],
          stops: const [0, 0.75, 1],
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Keys keep the search box (and its keyboard) alive when the title
          // goes away as typing starts.
          if (withTitle)
            Positioned(
              key: const ValueKey('title'),
              top: -shrinkOffset.clamp(0.0, _title),
              left: 0,
              right: 0,
              child: Opacity(opacity: 1 - fold, child: const ScreenTitle('חיפוש')),
            ),
          Positioned(key: const ValueKey('box'), left: 24, right: 24, bottom: 10, child: box),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_SearchHeader old) => true;
}

/// A soft glass chip, for recent searches and ideas.
class GlassChip extends StatelessWidget {
  const GlassChip({super.key, required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x24FFFFFF), Color(0x0AFFFFFF)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0x22CDBDFF)),
          boxShadow: [BoxShadow(color: Aurora.violet.withValues(alpha: 0.07), blurRadius: 10)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 16, color: Aurora.lilac), const SizedBox(width: 6)],
            Text(
              label,
              style: const TextStyle(fontFamily: 'Heebo', fontSize: 12, color: Aurora.text),
            ),
          ],
        ),
      ),
    ),
  );
}

class _BestMatches extends StatelessWidget {
  const _BestMatches({required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      Widget tile(int i, double size) => SizedBox(
        width: size,
        height: size,
        child: PhotoTile(ids: ids, index: i, radius: 16),
      );
      // On its side the screen is low: the three best matches stand in one row.
      if (w > 600) {
        final size = math.min((w - 24 - 12) / 3, 220.0);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [for (var i = 0; i < 3; i++) tile(i, size)],
          ),
        );
      }
      final small = (w - 24 - 12) / 3;
      final big = small * 2 + 6;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: SizedBox(
          height: big,
          child: Row(
            children: [
              tile(0, big),
              const SizedBox(width: 6),
              Column(children: [tile(1, small), const SizedBox(height: 6), tile(2, small)]),
            ],
          ),
        ),
      );
    },
  );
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
