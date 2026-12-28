import 'shortcuts.dart';

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'album.dart';
import 'assign_person.dart';
import 'family.dart';
import 'family_view.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'memories.dart';
import 'layout.dart';
import 'model.dart';
import 'nasi.dart';
import 'native.dart';
import 'obsidian.dart';
import 'people.dart';
import 'people_query.dart';
import 'photos_tab.dart';
import 'profile_photo.dart';
import 'quiet.dart';
import 'shell.dart';
import 'story.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'undo_bar.dart';

part 'people_tools.dart';

/// Everyone found in the photos: named people, faces still without a name,
/// and "is this the same person?" questions.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.embedded = false});

  /// Shown as a tab of the app rather than a page of its own.
  final bool embedded;

  @override
  State<PeoplePage> createState() => PeoplePageState();
}

class PeoplePageState extends State<PeoplePage> with _PeopleTools {
  bool familyMode = false;
  Future<void> _nameQueue(List<PersonInfo> groups) async {
    for (final (i, g) in groups.indexed) {
      final p = model.people.byId(g.id);
      if (p == null || p.named) continue;
      final result = await askName(context, p, progress: '${i + 1} מתוך ${groups.length}');
      if (!mounted || result == null) return;
    }
    if (mounted) toast(context, 'סיימנו את הסבב');
  }

  bool cancelChoice() {
    if (chosen.isEmpty) return false;
    setState(chosen.clear);
    return true;
  }

  final _scroll = ScrollController();
  final deferred = <String>{};
  @override
  void dispose() {
    familyRevision.removeListener(_loadTools);
    _scroll.dispose();
    super.dispose();
  }

  void top() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void jump(int i) {
    top();
    search.clear();
    setState(() {
      chosen.clear();
      query = '';
      familyMode = i == 2;
      filter = familyMode ? 0 : i;
    });
    if (!familyMode) _loadTools();
  }

  void personMenu(PersonInfo p) {
    shortcuts(context, p.named ? p.name : 'ללא שם', [
      (Icons.check_circle_outline, 'בחירה מרובה', () => _toggle(p)),
      (Icons.edit, p.named ? 'שינוי שם' : 'מתן שם', () => askName(context, p)),
      if (p.named) (Icons.account_circle_outlined, 'תמונת פרופיל', () => editProfilePhoto(context, p)),
      (Icons.people, 'תמונות משותפות', () => _toggle(p)),
      if (p.named) (Icons.family_restroom, 'קשר משפחתי', () => _linkFamily(p)),
      if (p.named) (Icons.wb_sunny_outlined, 'הגדרה כנשיא הדור', () => _makeNasi(p)),
      if (ready)
        for (final set in [stars, hidden])
          (
            set == stars ? Icons.star_outline : Icons.visibility_off,
            set == stars
                ? (set.contains(p.id) ? 'הסרה מהמועדפים' : 'נעיצה במועדפים')
                : (set.contains(p.id) ? 'הצגה מחדש' : 'הסתרה'),
            () {
              setState(() {
                if (!set.add(p.id)) set.remove(p.id);
              });
              _save();
              if (identical(set, hidden)) {
                final wasHidden = hidden.contains(p.id);
                toast(
                  context,
                  wasHidden ? 'האדם הוסתר' : 'האדם הוצג מחדש',
                  action: SnackBarAction(
                    label: 'ביטול',
                    onPressed: () {
                      if (!mounted) return;
                      setState(() {
                        if (wasHidden) {
                          hidden.remove(p.id);
                        } else {
                          hidden.add(p.id);
                        }
                      });
                      _save();
                    },
                  ),
                );
              }
            },
          ),
    ], preview: Center(child: FaceAvatar(p.cover, size: 84)));
  }

  void combine(PersonInfo a, PersonInfo b) async {
    if (!ready) return;
    setState(() => chosen = {a.id, b.id});
    await _merge();
    if (mounted) setState(chosen.clear);
  }

  @override
  void initState() {
    super.initState();
    _loadTools();
    // A restore from a backup brings pins and saved people searches too.
    familyRevision.addListener(_loadTools);
    WidgetsBinding.instance.addPostFrameCallback((_) => model.loadPeople());
  }

  void _open(PersonInfo p) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonPage(id: p.id)));

  @override
  Widget build(BuildContext context) {
    return ModelBuilder(
      builder: (context) {
        final p = _filtered(model.people);
        final pending = p.questions.where((q) => !deferred.contains(q.group)).toList();
        final s = model.scan;
        final nothing = model.people.people.isEmpty && model.people.groups.isEmpty;
        final wide = isLandscape(context);
        final segments = SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('אנשים')),
            ButtonSegment(value: true, label: Text('משפחה')),
          ],
          selected: {familyMode},
          onSelectionChanged: (s) {
            setState(() {
              familyMode = s.single;
              chosen.clear();
            });
            if (!familyMode) _loadTools();
          },
        );
        // On its side the choice between people and family sits in the
        // title's row, leaving the height for the faces and the tree.
        final title = Column(
          children: [
            ScreenTitle(
              'אנשים',
              subtitle: p.people.isEmpty ? null : 'המשפחה שלנו  ·  ${count(model.people.people.length)} אנשים מזוהים',
              actions: [if (wide) segments, if (!widget.embedded) const BackButton()],
            ),
            if (!wide) segments,
          ],
        );
        final bottom = SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24));
        return Scaffold(
          backgroundColor: widget.embedded ? Colors.transparent : Aurora.night,
          bottomNavigationBar: chosen.isEmpty ? null : _bar(),
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: familyMode
                ? Column(
                    children: [
                      title,
                      Expanded(
                        child: FamilyView(people: model.people.people, open: _open),
                      ),
                    ],
                  )
                : nothing
                ? CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: title),
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: s.findingFaces || model.peopleLoading || s.running
                            ? ValueListenableBuilder(
                                valueListenable: model.scanProgress,
                                builder: (context, s, _) => EmptyState(
                                  icon: Icons.face_retouching_natural_rounded,
                                  title: 'מזהה אנשים בתמונות',
                                  subtitle: s.facesTotal > 0
                                      ? '${count(s.facesDone)} מתוך ${count(s.facesTotal)} תמונות. אפשר לסגור את האפליקציה, זה ממשיך ברקע.'
                                      : 'זה מתחיל אחרי סריקת הגלריה.',
                                ),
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
                    controller: _scroll,
                    slivers: [
                      SliverToBoxAdapter(child: title),
                      if (s.findingFaces)
                        SliverToBoxAdapter(
                          child: ValueListenableBuilder(
                            valueListenable: model.scanProgress,
                            builder: (context, s, _) => StatusCard(
                              icon: Icons.face_retouching_natural_rounded,
                              title: 'עדיין מזהה אנשים',
                              subtitle: '${count(s.facesDone)} מתוך ${count(s.facesTotal)}',
                              progress: s.facesTotal == 0 ? -1 : s.facesDone / s.facesTotal,
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(child: _toolbar(p)),
                      if (review && chosen.isEmpty && p.questions.isNotEmpty && pending.isEmpty)
                        SliverToBoxAdapter(
                          child: TextButton(
                            onPressed: () => setState(deferred.clear),
                            child: const Text("חזרה להצעות שדילגתי עליהן"),
                          ),
                        ),
                      if (review && pending.isNotEmpty && chosen.isEmpty)
                        SliverToBoxAdapter(
                          child: _QuestionCard(
                            q: pending.first,
                            people: p,
                            left: pending.length,
                            skip: () => setState(() => deferred.add(pending.first.group)),
                          ),
                        ),
                      if (p.people.isEmpty && p.groups.isEmpty)
                        const SliverToBoxAdapter(child: Center(child: Text('אין אנשים מתאימים'))),
                      // Faces still without a name stay first, as before.
                      if (p.groups.isNotEmpty && chosen.isEmpty)
                        SliverToBoxAdapter(
                          child: GestureDetector(
                            onLongPress: () => _toggle(p.groups.first),
                            child: _WhoCard(groups: p.groups, onOpen: _open, onQueue: () => _nameQueue(p.groups)),
                          ),
                        ),
                      if (p.people.isNotEmpty && !dense && chosen.isEmpty)
                        SliverToBoxAdapter(
                          child: _BubbleCloud(
                            people: p.people,
                            onOpen: _open,
                            onHold: _toggle,
                            menu: personMenu,
                            combine: combine,
                            stars: stars,
                          ),
                        )
                      else if (p.people.isNotEmpty)
                        _grid(p.people, _open),
                      if (p.groups.length > 1 || (chosen.isNotEmpty && p.groups.isNotEmpty)) _grid(p.groups, _open),
                      bottom,
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// "מי זה?": faces still without a name, as one glass capsule.
class _WhoCard extends StatelessWidget {
  const _WhoCard({required this.groups, required this.onOpen, required this.onQueue});
  final VoidCallback onQueue;
  final List<PersonInfo> groups;
  final ValueChanged<PersonInfo> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = groups.take(3).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
      child: SizedBox(
        height: 117,
        child: Glass(
          shape: const FeatureShape.identify(),
          glow: 0.10,
          rim: .55,
          onTap: () => onOpen(groups.first),
          padding: const EdgeInsets.symmetric(horizontal: 19),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: 56.0 + 42 * (shown.length - 1),
                    height: 64,
                    child: Stack(
                      children: [
                        for (final i in [0, 2, 1])
                          if (i < shown.length)
                            PositionedDirectional(
                              start: i * 42.0,
                              top: i == 1 ? 7 : 0,
                              child: SizedBox.square(
                                dimension: 56,
                                child: Glass(
                                  shape: BlobShape.round(i),
                                  fade: false,
                                  glow: .42,
                                  onTap: () => onOpen(shown[i]),
                                  image: FaceAvatar(shown[i].cover, size: 56),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'מי זה?',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Aurora.text),
                      ),
                      Text(
                        groups.length == 1 ? 'אדם אחד מחכה לזיהוי' : '${count(groups.length)} אנשים מחכים לזיהוי',
                        style: const TextStyle(fontSize: 12, color: Aurora.muted),
                      ),
                      const SizedBox(height: 7),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Aurora.lilac,
                          foregroundColor: Aurora.night,
                          minimumSize: const Size(106, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        // Naming starts with a look at the group's photos, as
                        // the owner chose; quick naming in a row sits beside it.
                        onPressed: () => onOpen(groups.first),
                        child: const Text('תן שם'),
                      ),
                      if (groups.length > 1)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: onQueue,
                          child: const Text('שמות ברצף', style: TextStyle(color: Aurora.lilac)),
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

/// Named people as glass bubbles: bigger for more photos, joined by lines.
class _BubbleCloud extends StatelessWidget {
  const _BubbleCloud({
    required this.people,
    required this.onOpen,
    required this.onHold,
    required this.menu,
    required this.combine,
    required this.stars,
  });
  final List<PersonInfo> people;
  final ValueChanged<PersonInfo> onOpen;
  final ValueChanged<PersonInfo> onHold, menu;
  final void Function(PersonInfo, PersonInfo) combine;
  final Set<String> stars;

  // Left, top and diameter on a 360 logical pixel canvas.
  static const slots = [
    (149, 13, 189),
    (22, 67, 108),
    (43, 194, 157),
    (223, 218, 115),
    (173, 341, 103),
    (43, 378, 109),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // The pattern is drawn for a phone 360 wide; on its side the patterns
        // stand side by side, starting from the right.
        final cols = math.max(1, (box.maxWidth / 360).round());
        final k = box.maxWidth / (360 * cols);
        final n = people.length;
        int slot(int i) {
          final local = i % slots.length;
          // Reserve the two largest bubbles for the most frequent people.
          if (i - local + 2 < n && (local == 1 || local == 2)) return 3 - local;
          return local;
        }

        Rect bounds(int i) {
          final (x, y, d) = slots[slot(i)];
          final tile = i ~/ 6, col = cols - 1 - tile % cols, row = tile ~/ cols;
          return Rect.fromLTWH((x + 360 * col) * k, (y + 498 * row) * k, d * k, d * k);
        }

        final height = [for (var i = 0; i < n; i++) bounds(i).bottom].reduce(math.max) + 16;
        Offset at(int i) => bounds(i).center;
        final links = <(Offset, Offset)>[
          for (var i = 1; i < n; i++) (at(i - 1), at(i)),
          for (var i = 0; i + 3 < n; i += 6) ...[
            (at(i), at(i + 2)),
            (at(i + 1), at(i + 3)),
            if (i + 4 < n) (at(i + 1), at(i + 4)),
          ],
        ];
        return SizedBox(
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: CustomPaint(painter: LinksPainter(links, alpha: 0.42))),
              for (var i = 0; i < people.length; i++)
                Positioned.fromRect(
                  rect: bounds(i),
                  child: DragTarget<PersonInfo>(
                    onWillAcceptWithDetails: (d) => d.data.id != people[i].id,
                    onAcceptWithDetails: (d) => combine(d.data, people[i]),
                    builder: (_, over, _) => LongPressDraggable<PersonInfo>(
                      data: people[i],
                      feedback: Material(type: MaterialType.transparency, child: FaceAvatar(people[i].cover, size: 80)),
                      onDragEnd: (d) {
                        if (!d.wasAccepted) onHold(people[i]);
                      },
                      childWhenDragging: Opacity(opacity: .4, child: FaceAvatar(people[i].cover, size: 70)),
                      child: AnimatedScale(
                        duration: const Duration(milliseconds: 120),
                        scale: over.isEmpty ? 1 : 1.08,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Stack(
                              fit: StackFit.expand,
                              children: [
                                _Bubble(
                                  person: people[i],
                                  seed: slot(i),
                                  glow: slot(i) == 0 ? .42 : .22,
                                  onOpen: onOpen,
                                ),
                                if (stars.contains(people[i].id))
                                  const Align(
                                    alignment: Alignment.topCenter,
                                    child: Icon(Icons.star, color: Colors.amber),
                                  ),
                              ],
                            ),
                            PositionedDirectional(
                              top: 5,
                              end: 5,
                              child: IconButton(
                                tooltip: 'פעולות עבור ${people[i].name}',
                                icon: const DecoratedBox(
                                  decoration: BoxDecoration(color: Color(0xAA251B37), shape: BoxShape.circle),
                                  child: Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(Icons.more_horiz, color: Colors.white, size: 20),
                                  ),
                                ),
                                onPressed: () => menu(people[i]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// The featured person has a high, right-of-centre crown and a low
// left shoulder. Keep it independent of the Photos memory silhouette.
const _personShape = SvgPebble([
  .56, 0, //
  .74, 0, .85, .11, .93, .30,
  .975, .40, 1, .46, 1, .555,
  1, .74, .855, .885, .665, .955,
  .59, .982, .505, 1, .425, 1,
  .235, 1, .114, .86, .048, .676,
  .014, .58, 0, .528, 0, .46,
  0, .284, .105, .153, .263, .093,
  .372, .052, .46, 0, .56, 0,
]);

class _Bubble extends StatelessWidget {
  const _Bubble({required this.person, required this.seed, required this.glow, required this.onOpen});
  final PersonInfo person;
  final int seed;
  final double glow;
  final ValueChanged<PersonInfo> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final d = c.maxWidth;
      return PebbleGlass(
        pebble: seed == 0
            ? _personShape
            : seed.isEven
            ? Pebble.tracedHero
            : Pebble.tracedSecondary,
        clear: seed != 0,
        glow: glow,
        onTap: () => onOpen(person),
        image: BigPhoto(person.cover.photo, focus: person.cover.focus, max: 560),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 0, 10, d * 0.15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: onPhoto((d * .125).clamp(12, 19).toDouble(), weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                if (seed == 0 || seed == 2)
                  CountPill('${count(person.count)} תמונות', size: 9.5)
                else
                  Text('${count(person.count)} תמונות', style: onPhoto(10, weight: FontWeight.w400)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Asks for a name; the names already used are offered as chips.
/// Asks for a name; returns it when one was given.
Future<String?> askName(BuildContext context, PersonInfo p, {String? progress}) async {
  final names = model.people.people;
  final ctl = TextEditingController(text: p.named ? p.name : '');
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      final t = Theme.of(sheet).textTheme;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, MediaQuery.viewInsetsOf(sheet).bottom + Gap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FaceAvatar(p.cover, size: progress == null ? 56 : 94),
                const SizedBox(width: Gap.l),
                Expanded(
                  child: Text(
                    p.named
                        ? 'שינוי שם'
                        : progress == null
                        ? 'מי זה?'
                        : 'מי זה? · $progress',
                    style: t.titleLarge,
                  ),
                ),
                if (progress != null) TextButton(onPressed: () => Navigator.pop(sheet, ''), child: const Text('דילוג')),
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
                children: [
                  for (final n in names)
                    ActionChip(
                      avatar: FaceAvatar(n.cover, size: 24),
                      label: Text(n.name),
                      onPressed: () => Navigator.pop(sheet, n.name),
                    ),
                ],
              ),
            ],
            const SizedBox(height: Gap.l),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(sheet, ctl.text),
                child: Text(progress == null ? 'שמור' : 'שמירה והמשך'),
              ),
            ),
          ],
        ),
      );
    },
  );
  if (progress != null && name != null && name.trim().isEmpty) return '';
  if (name == null || name.trim().isEmpty) return null;
  final existing = names.where((x) => x.id != p.id && x.name == name.trim());
  if (existing.isNotEmpty) {
    if (!context.mounted) return null;
    if (p.named || existing.length > 1) {
      toast(context, 'השם כבר קיים. אפשר לבחור את שתי הקבוצות ולאחד אותן במסך אנשים');
      return null;
    }
    if (!await _edit(context, [p.id], target: existing.single.id)) return null;
  } else {
    await model.namePerson(p.id, name.trim());
  }
  return name.trim();
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.q, required this.people, required this.left, required this.skip});
  final VoidCallback skip;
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
      child: Glass(
        shape: const BlobShape(seed: 31, wobble: 0.04, squircle: 3.2),
        glow: 0.36,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 26, 30, 24),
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
                        _edit(context, [q.group], target: q.person, reject: true);
                      },
                      child: const Text('לא'),
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _edit(context, [q.group], target: q.person);
                      },
                      child: const Text('כן'),
                    ),
                  ),
                ],
              ),
              TextButton(onPressed: skip, child: const Text('לא עכשיו')),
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

  Future<void> _neighbor(DragEndDetails details) async {
    final v = details.primaryVelocity ?? 0;
    if (v.abs() < 200 || model.selecting) return;
    Map pref;
    try {
      pref = jsonDecode(await Native.getPref('people.tools.v1') ?? '{}') as Map;
    } catch (_) {
      return;
    }
    if (!mounted || model.selecting) return;
    final hidden = Set<String>.from(pref['hidden'] ?? []);
    final people = model.people.people.where((x) => !hidden.contains(x.id)).toList();
    final index = people.indexWhere((x) => x.id == _id);
    if (index < 0 || people.length < 2) return;
    HapticFeedback.selectionClick();
    setState(() {
      _id = people[(index + (v > 0 ? 1 : -1)) % people.length].id;
      _years = [];
      _faces = {};
      _faceMode = null;
    });
    _loadFaces();
  }

  @override
  void dispose() {
    if (model.selecting) WidgetsBinding.instance.addPostFrameCallback((_) => model.endSelecting());
    super.dispose();
  }

  Future<void> _loadFaces() async {
    try {
      final current = _id;
      final faces = await Native.personFaces(current);
      if (!mounted || current != _id) return;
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

  Future<bool> _notThis(BuildContext context, List<int> picked, {bool direct = false}) async {
    final p = model.people.byId(_id);
    if (p == null) return false;
    final rest = p.photos.where((x) => !picked.contains(x)).toList();
    final ok = direct ? await _edit(context, [p.id], photos: picked) : await _correct(context, p, picked);
    if (!ok || !mounted) return ok;
    _follow(rest);
    _loadFaces();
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
        final action = PhotoAction(Icons.person_remove_outlined, 'תיקון שיוך', _notThis);
        return PopScope(
          canPop: !model.selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) model.endSelecting();
          },
          child: GridScope(
            action: action,
            single: p.named
                ? PhotoAction(Icons.account_circle_outlined, 'תמונת פרופיל', (context, picked) async {
                    await setProfilePhoto(context, p, picked.first);
                    return true;
                  })
                : null,
            faceOf: faceMode ? (id) => _faces[id] : null,
            child: Scaffold(
              bottomNavigationBar: model.selecting
                  ? SelectionDock(
                      transfer: () async {
                        if (await _notThis(context, model.selected.toList())) model.endSelecting();
                      },
                      removeLabel: 'הסרת השיוך ל$name',
                      remove: () async {
                        if (await _notThis(context, model.selected.toList(), direct: true)) model.endSelecting();
                      },
                    )
                  : null,
              body: Stack(
                children: [
                  PinchColumns(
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
                                      onLongPress: () => openAlbum(context, '$name · $year', photos),
                                      onTap: () =>
                                          openStory(context, spread(photos, 30), title: name, subtitle: '$year'),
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
                                    ? 'לחיצה ארוכה וגרירה בוחרות תמונות. בחרו "העברה" או "לא שייך" בסרגל התחתון.'
                                    : 'לחיצה ארוכה וגרירה בוחרות את מה שלא שייך. לחצו על "לא שייך" ואז על "תן שם".',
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
                  if (p.named) _DropTarget(person: p),
                ],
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
    // On its side the cover is lower, so the photos start on the first screen.
    final wide = isLandscape(context);
    return SliverAppBar(
      pinned: true,
      expandedHeight: wide ? 210 : 300,
      foregroundColor: Colors.white,
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      title: const SizedBox.shrink(),
      actions: [
        IconButton(
          tooltip: 'מעבר לאדם אחר',
          icon: const Icon(Icons.people_outline),
          onPressed: () async {
            final prefs = jsonDecode(await Native.getPref('people.tools.v1') ?? '{}');
            if (!context.mounted) return;
            final hidden = Set<String>.from(prefs['hidden'] ?? []);
            final id = await _destination(
              context,
              'מעבר לאדם אחר',
              model.people.people.where((x) => x.id != _id && !hidden.contains(x.id)),
              create: false,
            );
            if (id == null || !mounted) return;
            setState(() {
              _id = id;
              _years = [];
              _faces = {};
              _faceMode = null;
            });
            _loadFaces();
          },
        ),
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
        background: GestureDetector(
          onHorizontalDragEnd: _neighbor,
          child: Stack(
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
                    GestureDetector(
                      onTap: p.named ? () => editProfilePhoto(context, p) : null,
                      child: Stack(
                        clipBehavior: Clip.none,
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
                              child: FaceAvatar(p.cover, size: wide ? 84 : 104),
                            ),
                          ),
                          if (p.named)
                            PositionedDirectional(
                              end: 0,
                              bottom: 2,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Aurora.lilac,
                                  border: Border.all(color: cs.surface, width: 2.5),
                                ),
                                child: const Icon(Icons.photo_camera_outlined, size: 17, color: Aurora.night),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => _name(p),
                      child: Text(name, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    InkWell(
                      onTap: () => openAlbum(context, name, p.photos),
                      child: Text(
                        ['${count(n)} תמונות', if (since != null) 'מאז $since'].join(' · '),
                        style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// While a photo is long-pressed, the person's circle floats at the top:
/// letting go on it makes that photo their profile photo.
class _DropTarget extends StatelessWidget {
  const _DropTarget({required this.person});
  final PersonInfo person;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 84;
    return ValueListenableBuilder<bool>(
      valueListenable: DragSelect.dragging,
      builder: (context, on, _) => Positioned(
        top: top - 24,
        left: 0,
        right: 0,
        child: IgnorePointer(
          ignoring: !on,
          child: AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: AnimatedScale(
              scale: on ? 1 : 0.85,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xF209080E), Color(0xD909080E), Color(0x0009080E)],
                    stops: [0, 0.7, 1],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 28),
                  child: Center(
                    child: PhotoDropZone(
                      onDrop: (photo) => setProfilePhoto(context, person, photo),
                      builder: (context, over) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: EdgeInsets.all(over ? 6 : 4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const SweepGradient(colors: [Aurora.lilac, Aurora.violet, Aurora.lilac]),
                              boxShadow: [
                                BoxShadow(
                                  color: Aurora.violet.withValues(alpha: over ? 0.75 : 0.4),
                                  blurRadius: over ? 30 : 18,
                                ),
                              ],
                            ),
                            child: ValueListenableBuilder<int?>(
                              valueListenable: DragSelect.lifted,
                              builder: (context, photo, _) => over && photo != null
                                  // Over the circle: the circle shows the held photo.
                                  ? ClipOval(child: SizedBox.square(dimension: 92, child: PhotoThumb(photo)))
                                  : FaceAvatar(person.cover, size: over ? 92 : 80),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xE61E1830),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0x40CDBDFF)),
                            ),
                            child: Text(
                              over ? 'אפשר לעזוב' : 'גרור לכאן לתמונת פרופיל',
                              style: const TextStyle(color: Aurora.text, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
