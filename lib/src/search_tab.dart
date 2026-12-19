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
    _debounce = Timer(const Duration(milliseconds: 900), () => model.search(v).then((_) => _toTop()));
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

  @override
  Widget build(BuildContext context) {
    final m = model;
    final showing = m.mode != Mode.gallery;
    return SafeArea(
      bottom: false,
      child: PinchColumns(
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            if (m.selecting && showing)
              SelectionBar(ids: m.results)
            else
              SliverPersistentHeader(pinned: true, delegate: _BoxHeader(child: _box(m))),
            if (showing) ..._results(m) else ..._explore(m),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _box(AppModel m) {
    final cs = Theme.of(context).colorScheme;
    final active = _text.text.isNotEmpty || m.mode != Mode.gallery;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        child: Row(
          children: [
            if (active)
              IconButton(icon: const Icon(Icons.arrow_back_rounded), tooltip: 'חזרה', onPressed: clear)
            else
              Padding(
                padding: const EdgeInsetsDirectional.only(start: Gap.l, end: Gap.s),
                child: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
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
                  contentPadding: EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
            if (m.searching)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
              )
            else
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
    final split = m.strong;
    if (split > 0 && split < ids.length) {
      out.addAll(photoGrid(context, ids.sublist(0, split)));
      out.add(const SliverToBoxAdapter(child: GridHeading('קרובות פחות')));
      out.addAll(photoGrid(context, ids.sublist(split)));
    } else {
      out.addAll(photoGrid(context, ids));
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

class _BoxHeader extends SliverPersistentHeaderDelegate {
  _BoxHeader({required this.child});
  final Widget child;

  @override
  double get minExtent => 72;
  @override
  double get maxExtent => 72;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      ColoredBox(color: Theme.of(context).colorScheme.surface, child: child);

  @override
  bool shouldRebuild(_BoxHeader old) => true;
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
