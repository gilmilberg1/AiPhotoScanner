import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'format.dart';
import 'model.dart';
import 'people.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'grid.dart';
import 'memories.dart';
import 'native.dart';
import 'photos_tab.dart';
import 'shell.dart';
import 'story.dart';

/// Everyone found in the photos: named people, faces still without a name,
/// and "is this the same person?" questions.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.embedded = false});

  /// Shown as a tab of the app rather than a page of its own.
  final bool embedded;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.loadPeople());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final p = model.people;
        final s = model.scan;
        final t = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        final nothing = p.people.isEmpty && p.groups.isEmpty;
        final bar = SliverAppBar(
          toolbarHeight: 64,
          title: widget.embedded ? const TabTitle('אנשים') : const Text('אנשים'),
          automaticallyImplyLeading: !widget.embedded,
        );
        return Scaffold(
          body: nothing
              ? CustomScrollView(
                  slivers: [
                    bar,
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: s.findingFaces || model.peopleLoading || s.running
                          ? EmptyState(
                              icon: Icons.face_retouching_natural_rounded,
                              title: 'מזהה אנשים בתמונות',
                              subtitle: s.facesTotal > 0
                                  ? '${count(s.facesDone)} מתוך ${count(s.facesTotal)} תמונות. אפשר לסגור את האפליקציה, זה ממשיך ברקע.'
                                  : 'זה מתחיל אחרי סריקת הגלריה.',
                            )
                          : const EmptyState(
                              icon: Icons.face_rounded,
                              title: 'עוד לא נמצאו אנשים',
                              subtitle: 'כשהסריקה תסתיים, הפנים בתמונות יקובצו כאן לפי אדם.',
                            ),
                    ),
                  ],
                )
              : CustomScrollView(
                  slivers: [
                    bar,
                    if (s.findingFaces)
                      SliverToBoxAdapter(
                        child: StatusCard(
                          icon: Icons.face_retouching_natural_rounded,
                          title: 'עדיין מזהה אנשים',
                          subtitle: '${count(s.facesDone)} מתוך ${count(s.facesTotal)}',
                          progress: s.facesTotal == 0 ? -1 : s.facesDone / s.facesTotal,
                        ),
                      ),
                    if (p.questions.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _QuestionCard(q: p.questions.first, people: p, left: p.questions.length),
                      ),
                    if (p.people.isNotEmpty) ...[
                      const SliverToBoxAdapter(child: SectionTitle('עם שם')),
                      _grid(context, p.people),
                    ],
                    if (p.groups.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('מי זה?', style: t.titleMedium),
                              Text(
                                'לחץ על פנים כדי לראות את התמונות ולתת שם',
                                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _grid(context, p.groups),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
                  ],
                ),
        );
      },
    );
  }

  Widget _grid(BuildContext context, List<PersonInfo> list) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = (width / 100).floor().clamp(3, 6);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.m),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: Gap.m,
          crossAxisSpacing: Gap.s,
          childAspectRatio: 0.78,
        ),
        delegate: SliverChildBuilderDelegate((context, i) => _PersonTile(p: list[i]), childCount: list.length),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.p});
  final PersonInfo p;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonPage(id: p.id))),
      child: Column(
        children: [
          const SizedBox(height: Gap.xs),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) =>
                  Center(child: FaceAvatar(p.cover, size: (c.maxWidth < c.maxHeight ? c.maxWidth : c.maxHeight) - 8)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            p.named ? p.name : 'מי זה?',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.titleSmall?.copyWith(color: p.named ? cs.onSurface : cs.primary),
          ),
          Text('${count(p.count)} תמונות', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Asks for a name; the names already used are offered as chips.
/// Asks for a name; returns it when one was given.
Future<String?> askName(BuildContext context, PersonInfo p) async {
  final names = [for (final x in model.people.people) x.name];
  final ctl = TextEditingController(text: p.named ? p.name : '');
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final t = Theme.of(sheet).textTheme;
      return Padding(
        padding: EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, MediaQuery.viewInsetsOf(sheet).bottom + Gap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FaceAvatar(p.cover, size: 56),
                const SizedBox(width: Gap.l),
                Expanded(child: Text(p.named ? 'שינוי שם' : 'מי זה?', style: t.titleLarge)),
              ],
            ),
            const SizedBox(height: Gap.l),
            TextField(
              controller: ctl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.pop(sheet, v),
              decoration: InputDecoration(
                hintText: 'שם',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            if (names.isNotEmpty && !p.named) ...[
              const SizedBox(height: Gap.m),
              Text('או אחד מאלה:', style: t.bodySmall),
              const SizedBox(height: Gap.xs),
              Wrap(
                spacing: Gap.s,
                children: [for (final n in names) ActionChip(label: Text(n), onPressed: () => Navigator.pop(sheet, n))],
              ),
            ],
            const SizedBox(height: Gap.l),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.pop(sheet, ctl.text), child: const Text('שמור')),
            ),
          ],
        ),
      );
    },
  );
  if (name == null || name.trim().isEmpty) return null;
  await model.namePerson(p.id, name.trim());
  return name.trim();
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.q, required this.people, required this.left});
  final SameQuestion q;
  final PeopleSummary people;
  final int left;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final name = people.byId(q.person)?.name ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
      child: Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('זה $name?', style: t.titleLarge?.copyWith(color: cs.onPrimaryContainer)),
                  ),
                  if (left > 1) Text('עוד ${left - 1}', style: t.labelLarge?.copyWith(color: cs.onPrimaryContainer)),
                ],
              ),
              const SizedBox(height: Gap.l),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _face(context, q.a, 'התמונה הזו'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                    child: Icon(Icons.compare_arrows_rounded, color: cs.onPrimaryContainer),
                  ),
                  _face(context, q.b, name),
                ],
              ),
              const SizedBox(height: Gap.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        model.answerSame(q, false);
                      },
                      child: const Text('לא'),
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        model.answerSame(q, true);
                      },
                      child: const Text('כן'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _face(BuildContext context, FaceRef f, String label) => Column(
    children: [
      FaceAvatar(f, size: 88),
      const SizedBox(height: 6),
      Text(label, style: Theme.of(context).textTheme.labelLarge),
    ],
  );
}

/// One person as a profile: a blurred cover, their face, "over the years"
/// faces by year, and their photos by month.
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.id});
  final String id;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late String _id = widget.id;

  /// The clearest face of each year, newest year first.
  List<(int, FaceRef, List<int>)> _years = const [];

  /// This person's face in each photo, for the close-up view.
  Map<int, FaceRef> _faces = const {};

  /// Faces close up (to check who it is) or whole photos.
  bool? _faceMode;

  @override
  void initState() {
    super.initState();
    _loadFaces();
  }

  @override
  void dispose() {
    if (model.selecting) WidgetsBinding.instance.addPostFrameCallback((_) => model.endSelecting());
    super.dispose();
  }

  Future<void> _loadFaces() async {
    try {
      final faces = await Native.personFaces(_id);
      final best = <int, (FaceRef, double)>{};
      final photos = <int, List<int>>{};
      final byPhoto = <int, FaceRef>{};
      for (final f in faces) {
        final photo = (f['photo'] as num).toInt();
        final ref = FaceRef(photo, [for (final v in (f['box'] as List)) (v as num).toDouble()]);
        byPhoto[photo] = ref;
        final d = model.dateOf(photo);
        if (d == null) continue;
        final q = (f['q'] as num?)?.toDouble() ?? 0;
        final px = (f['px'] as num?)?.toDouble() ?? 0;
        final score = q * 1000 + px;
        photos.putIfAbsent(d.year, () => []).add(photo);
        if (best[d.year] == null || score > best[d.year]!.$2) best[d.year] = (ref, score);
      }
      final years = best.keys.toList()..sort((a, b) => b.compareTo(a));
      if (mounted) {
        setState(() {
          _faces = byPhoto;
          _years = [for (final y in years) (y, best[y]!.$1, photos[y]!..sort(_cmp))];
        });
      }
    } catch (_) {}
  }

  static int _cmp(int a, int b) {
    final da = model.dateOf(a), db = model.dateOf(b);
    if (da == null || db == null) return 0;
    return da.compareTo(db);
  }

  /// After a change the group may be found under a new id: the one that holds
  /// most of [photos].
  void _follow(List<int> photos) {
    final all = [...model.people.people, ...model.people.groups];
    if (all.any((p) => p.id == _id)) return;
    final want = photos.toSet();
    PersonInfo? best;
    var most = 0;
    for (final p in all) {
      final n = p.photos.where(want.contains).length;
      if (n > most) {
        most = n;
        best = p;
      }
    }
    if (best != null) setState(() => _id = best!.id);
  }

  Future<bool> _notThis(BuildContext context, List<int> picked) async {
    final p = model.people.byId(_id);
    if (p == null) return false;
    final rest = p.photos.where((x) => !picked.contains(x)).toList();
    await model.notThisPerson(_id, picked);
    if (!mounted) return true;
    _follow(rest);
    _loadFaces();
    if (context.mounted) {
      toast(
        context,
        picked.length == 1
            ? 'הוצאתי את התמונה מ${p.named ? p.name : 'הקבוצה'}'
            : 'הוצאתי ${count(picked.length)} תמונות מ${p.named ? p.name : 'הקבוצה'}',
      );
    }
    return true;
  }

  Future<void> _name(PersonInfo p) async {
    final photos = List<int>.of(p.photos);
    final name = await askName(context, p);
    if (name == null || !mounted) return;
    final named = model.people.people.where((x) => x.name == name).toList();
    if (named.isNotEmpty) {
      setState(() => _id = named.first.id);
    } else {
      _follow(photos);
    }
    _loadFaces();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final p = model.people.byId(_id);
        final t = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        if (p == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.face_rounded, title: 'האדם הזה כבר לא ברשימה'),
          );
        }
        final faceMode = _faceMode ?? !p.named;
        // Newest first, with the month above each month.
        final ids = [...p.photos]..sort((a, b) => _cmp(b, a));
        final dates = [for (final id in ids) model.dateOf(id)?.millisecondsSinceEpoch ?? 0];
        final dated = ids.where((id) => model.dateOf(id) != null).toList().reversed.toList();
        final since = dated.isEmpty ? null : model.dateOf(dated.first)!.year;
        final name = p.named ? p.name : 'מי זה?';
        final action = PhotoAction(Icons.person_remove_outlined, p.named ? 'זה לא ${p.name}' : 'לא אותו אדם', _notThis);
        return PopScope(
          canPop: !model.selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) model.endSelecting();
          },
          child: GridScope(
            action: action,
            faceOf: faceMode ? (id) => _faces[id] : null,
            child: Scaffold(
              body: PinchColumns(
                child: CustomScrollView(
                  slivers: [
                    if (model.selecting) SelectionBar(ids: ids) else _header(context, p, name, ids.length, since),
                    if (!model.selecting) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.m),
                          child: Row(
                            children: [
                              if (!p.named) ...[
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () => _name(p),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('תן שם'),
                                  ),
                                ),
                                const SizedBox(width: Gap.s),
                              ],
                              Expanded(
                                child: (p.named ? FilledButton.icon : FilledButton.tonalIcon)(
                                  onPressed: dated.isEmpty
                                      ? null
                                      : () => openStory(
                                          context,
                                          byYears(dated),
                                          title: name,
                                          subtitle: since == null ? '' : 'מאז $since',
                                        ),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('סיפור'),
                                ),
                              ),
                              if (p.named) ...[
                                const SizedBox(width: Gap.s),
                                Expanded(
                                  child: FilledButton.tonalIcon(
                                    onPressed: () => searchFromAnywhere(context, p.name),
                                    icon: const Icon(Icons.search_rounded),
                                    label: const Text('חיפוש'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (p.named && _years.length > 1) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.s),
                            child: Text(
                              '${p.name} לאורך השנים',
                              style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 118,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                              itemCount: _years.length,
                              separatorBuilder: (_, _) => const SizedBox(width: Gap.m),
                              itemBuilder: (context, i) {
                                final (year, face, photos) = _years[i];
                                return InkWell(
                                  borderRadius: BorderRadius.circular(40),
                                  onTap: () => openStory(context, spread(photos, 30), title: name, subtitle: '$year'),
                                  child: Column(
                                    children: [
                                      FaceAvatar(face, size: 80),
                                      const SizedBox(height: 6),
                                      Text('$year', style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.named ? 'כל התמונות' : 'אותו אדם בכולן?',
                                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              SegmentedButton<bool>(
                                showSelectedIcon: false,
                                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                                segments: const [
                                  ButtonSegment(
                                    value: true,
                                    label: Text('פנים'),
                                    icon: Icon(Icons.face_outlined, size: 18),
                                  ),
                                  ButtonSegment(
                                    value: false,
                                    label: Text('תמונות'),
                                    icon: Icon(Icons.image_outlined, size: 18),
                                  ),
                                ],
                                selected: {faceMode},
                                onSelectionChanged: (v) => setState(() => _faceMode = v.first),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, 0),
                          child: Text(
                            p.named
                                ? 'לחיצה ארוכה וגרירה בוחרות תמונות. אחר כך "זה לא ${p.name}" מוציא אותן.'
                                : 'לחיצה ארוכה וגרירה בוחרות את מה שלא שייך. אחר כך "לא אותו אדם", ורק בסוף "תן שם".',
                            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                    ...photoGrid(context, ids, dates: dates, headings: GridHeadings.months),
                    const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, PersonInfo p, String name, int n, int? since) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 300,
      foregroundColor: Colors.white,
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      title: const SizedBox.shrink(),
      actions: [
        PopupMenuButton<String>(
          iconColor: Colors.white,
          onSelected: (v) async {
            if (v == 'rename') await _name(p);
            if (v == 'forget') {
              await model.forgetPerson(p.id);
              if (context.mounted) Navigator.pop(context);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'rename',
              child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(p.named ? 'שינוי שם' : 'מתן שם')),
            ),
            if (p.named)
              const PopupMenuItem(
                value: 'forget',
                child: ListTile(leading: Icon(Icons.person_remove_outlined), title: Text('הסר את השם')),
              ),
          ],
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14),
        title: LayoutBuilder(
          builder: (context, box) => AnimatedOpacity(
            opacity: box.maxHeight < 80 ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: Text(name, style: t.titleLarge?.copyWith(color: cs.onSurface)),
          ),
        ),
        background: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22, tileMode: TileMode.mirror),
              child: Transform.scale(scale: 1.2, child: PhotoThumb(p.cover.photo)),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withValues(alpha: 0.35), Colors.black.withValues(alpha: 0.15), cs.surface],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [cs.primary, cs.tertiary]),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: cs.surface),
                      child: FaceAvatar(p.cover, size: 104),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(name, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text(
                    ['${count(n)} תמונות', if (since != null) 'מאז $since'].join(' · '),
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
