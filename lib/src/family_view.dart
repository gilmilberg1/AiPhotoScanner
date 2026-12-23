import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'album.dart';
import 'assign_person.dart';
import 'family.dart';
import 'family_map.dart';
import 'glass.dart';
import 'native.dart';
import 'layout.dart';
import 'nasi.dart';
import 'obsidian.dart';
import 'people.dart';
import 'tree_export.dart';

class FamilyView extends StatefulWidget {
  const FamilyView({super.key, required this.people, required this.open});
  final List<PersonInfo> people;
  final ValueChanged<PersonInfo> open;
  @override
  State<FamilyView> createState() => _FamilyViewState();
}

class _FamilyViewState extends State<FamilyView> {
  Family? family;
  bool error = false, saving = false;
  String? focus, nasi;
  List<String> order = const [];
  final canvas = GlobalKey();
  final shot = GlobalKey();
  bool exporting = false;
  FamilyMap? shown;
  Size? shownView;
  static const orderKey = 'family.order.v1';
  @override
  void initState() {
    super.initState();
    familyRevision.addListener(load);
    load();
  }

  Future<void> load() async {
    try {
      final savedNasi = await Native.getPref(nasiKey);
      final f = Family.decode(await Native.getPref(Family.key));
      List<String> saved = const [];
      try {
        final raw = await Native.getPref(orderKey);
        if (raw != null && raw.isNotEmpty) saved = (jsonDecode(raw) as List).cast<String>();
      } catch (_) {}
      if (mounted) {
        setState(() {
          family = f;
          order = saved;
          nasi = savedNasi;
          error = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = true);
    }
  }

  /// A sideways drag inside one row moves the person to where it was
  /// dropped. Only the order is kept; relations stay as they are.
  Future<void> move(PersonInfo p, Offset global, FamilyMap map) async {
    final box = canvas.currentContext?.findRenderObject() as RenderBox?;
    final from = map.points[p.id];
    if (box == null || from == null) return;
    final at = box.globalToLocal(global);
    if ((at.dy - from.dy).abs() > 70) return;
    final row = map.points.keys.where((id) => (map.points[id]!.dy - from.dy).abs() < 1).toList()
      ..sort((a, b) => map.points[a]!.dx.compareTo(map.points[b]!.dx));
    row.remove(p.id);
    final index = row.where((id) => map.points[id]!.dx < at.dx).length;
    row.insert(index, p.id);
    final next = [...order.where((id) => !row.contains(id)), ...row];
    setState(() => order = next);
    try {
      await Native.setPref(orderKey, jsonEncode(next));
    } catch (_) {
      if (mounted) message('השמירה נכשלה. נסו שוב');
    }
  }

  void message(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> save(Family next) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await Native.setPref(Family.key, next.encode());
      if (mounted) setState(() => family = next);
    } catch (_) {
      if (mounted) message('השמירה נכשלה. נסו שוב');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<T?> choose<T>(String title, List<Widget> entries) => showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          ),
          ...entries,
        ],
      ),
    ),
  );

  Widget option<T>(String label, T result, {bool selected = false, Widget? icon}) => Builder(
    builder: (ctx) => ListTile(
      leading: icon,
      title: Text(label),
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: () => Navigator.pop(ctx, result),
    ),
  );

  Future<void> actions(PersonInfo a) async {
    if (saving) return;
    final self = family!.me == a.id;
    final assigned = a.id == nasi;
    final choice = await choose<String>(a.name, [
      if (!self)
        option(
          assigned ? 'הסרת הסימון ״נשיא הדור״' : 'הגדרה כנשיא הדור',
          'nasi',
          icon: const Icon(Icons.wb_sunny_outlined, color: Color(0xffffd28b)),
        ),
      if (!assigned) option(self ? 'ביטול הסימון ״זה אני״' : 'זה אני', 'self', icon: const Icon(Icons.person_outline)),
      if (!assigned && widget.people.length > 1)
        option('הגדרת קשר משפחתי', 'link', icon: const Icon(Icons.people_outline)),
      if (family!.neighbors(a.id).isNotEmpty) ...[
        option('הקשרים של ${a.name}', 'ties', icon: const Icon(Icons.link_off)),
        option('הוצאה מהעץ', 'out', icon: const Icon(Icons.person_remove_outlined)),
      ],
      option('לכל התמונות', 'photos', icon: const Icon(Icons.photo_library_outlined)),
    ]);
    if (!mounted) return;
    if (choice == 'nasi') {
      if (!assigned && (family!.neighbors(a.id).isNotEmpty || widget.people.any((p) => p.id == nasi))) {
        final confirm = await choose<bool>('להציג את ${a.name} כנשיא הדור במקום בועת משפחה? הקשרים הקיימים יישמרו.', [
          option('אישור', true),
          option('ביטול', false),
        ]);
        if (!mounted || confirm != true) return;
      }
      final next = assigned ? '' : a.id;
      setState(() => saving = true);
      try {
        await Native.setPref(nasiKey, next);
        if (mounted) {
          nasi = next;
          select(null);
        }
      } catch (_) {
        if (mounted) message('השמירה נכשלה. נסו שוב');
      } finally {
        if (mounted) setState(() => saving = false);
      }
      return;
    }
    if (choice == 'ties') return disconnect(a);
    if (choice == 'out') return removeFromTree(a);
    if (choice == 'photos') widget.open(a);
    if (choice == 'self') await save(family!.identify(self ? null : a.id));
    if (choice != 'link') return;
    final b = await choose<PersonInfo>('עם מי להגדיר קשר?', [
      for (final p in widget.people)
        if (p.id != a.id && p.id != nasi) option(p.name, p, icon: FaceAvatar(p.cover, size: 38)),
    ]);
    if (mounted && b != null) await edit(a, b);
  }

  String nameOf(String id) => widget.people.where((p) => p.id == id).firstOrNull?.name ?? 'אדם ללא שם';

  /// Every relation of [a], including people the folded tree hides, each
  /// one tap from being undone.
  Future<void> disconnect(PersonInfo a) async {
    final ties = family!.neighbors(a.id);
    final b = await choose<String>('הקשרים של ${a.name}', [
      for (final e in ties.entries)
        option('ניתוק מ${nameOf(e.key)} · ${e.value.reverse.label}', e.key, icon: const Icon(Icons.link_off)),
    ]);
    if (!mounted || b == null) return;
    await save(family!.edit(a.id, b, null));
    if (mounted) message('הקשר בין ${a.name} ל${nameOf(b)} נותק');
  }

  Future<void> removeFromTree(PersonInfo a) async {
    final ties = family!.neighbors(a.id).keys.toList();
    final ok = await choose<bool>(
      'להוציא את ${a.name} מהעץ? ${ties.length == 1 ? 'קשר אחד ינותק' : '${ties.length} קשרים ינותקו'}.',
      [option('הוצאה מהעץ', true, icon: const Icon(Icons.person_remove_outlined)), option('ביטול', false)],
    );
    if (!mounted || ok != true) return;
    var next = family!;
    for (final b in ties) {
      next = next.edit(a.id, b, null);
    }
    await save(next);
    if (mounted) message('הקשרים של ${a.name} נותקו, וכל התמונות נשארו');
  }

  Future<void> edit(PersonInfo a, PersonInfo b) async {
    if (saving || a.id == b.id) return;
    final current = family!.relation(a.id, b.id);
    final pick = await choose<String>('מה הקשר בין ${a.name} ל${b.name}?', [
      if (current != null) option('הסרת הקשר', 'remove', icon: const Icon(Icons.link_off)),
      for (final k in Kin.values)
        option(k.delta == 0 ? k.label : '${a.name} — ${k.label} של ${b.name}', k.name, selected: current == k),
    ]);
    if (!mounted || pick == null) return;
    try {
      final next = family!.edit(a.id, b.id, pick == 'remove' ? null : Kin.values.byName(pick));
      await save(next);
      if (mounted && family == next && pick != 'remove') {
        await propose({
          for (final p in widget.people)
            if (p.id != nasi) p.id: p,
        });
      }
    } on FormatException {
      message('הקשר סותר את סדר הדורות הקיים. בדקו את הקשרים שסימנתם');
    }
  }

  final expanded = <String>{};
  bool all = false;
  final camera = TransformationController();
  String? framing;
  @override
  void dispose() {
    familyRevision.removeListener(load);
    camera.dispose();
    super.dispose();
  }

  void select(String? id) {
    setState(() {
      focus = id;
      expanded.clear();
      all = false;
      framing = null;
    });
  }

  Future<void> propose(Map<String, PersonInfo> people) async {
    for (final (p, c) in family!.suggestions()) {
      if (!people.containsKey(p) || !people.containsKey(c)) continue;
      final answer = await choose<bool>('האם ${people[p]!.name} גם הורה של ${people[c]!.name}?', [
        option('כן, לחבר', true),
        option('לא', false),
      ]);
      if (!mounted || answer == null) return;
      await save(answer ? family!.edit(p, c, Kin.parent) : family!.decline(p, c));
      if (!mounted) return;
    }
  }

  Future<void> shared(List<(String, String)> pairs, Map<String, PersonInfo> people) async {
    if (pairs.isEmpty) return;
    final pair = pairs.length == 1
        ? pairs.single
        : await choose<(String, String)>('תמונות משותפות', [
            for (final (a, b) in pairs) option('${people[a]!.name} · ${people[b]!.name}', (a, b)),
          ]);
    if (!mounted || pair == null) return;
    final a = people[pair.$1]!, b = people[pair.$2]!;
    final ids = a.photos.toSet().intersection(b.photos.toSet()).toList();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AlbumPage(title: '${a.name} · ${b.name}', ids: ids),
      ),
    );
  }

  /// Nobody in the family yet: one tap to say who the user is, or a link
  /// from the people tab.
  Widget start(Family f) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.family_restroom, size: 44, color: Aurora.lilac),
          const SizedBox(height: 12),
          const Text(
            'עוד אין כאן אף אחד',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Aurora.text),
          ),
          const SizedBox(height: 6),
          const Text(
            'כאן מופיעים רק בני משפחה. אפשר להתחיל ממך, או לבחור אדם בטאב אנשים ואז "קשר משפחתי".',
            textAlign: TextAlign.center,
            style: TextStyle(color: Aurora.muted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    final me = await pickPerson(context, title: 'מי זה אתה?', among: widget.people);
                    if (mounted && me != null) await save(f.identify(me.id));
                  },
            child: const Text('זה אני'),
          ),
        ],
      ),
    ),
  );

  /// Saves the tree as one picture, as it is shown (folded or whole), all of
  /// it, even what is off the screen; then Android's share sheet opens.
  Future<void> exportImage() async {
    final map = shown, view = shownView;
    if (map == null || view == null) return;
    final before = camera.value.clone();
    final b = map.bounds.inflate(18);
    final scale = math.min(1.0, math.min(view.width / b.width, view.height / b.height));
    setState(() => exporting = true);
    camera.value = Matrix4.identity()
      ..translateByDouble(view.width / 2 - b.center.dx * scale, view.height / 2 - b.center.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    var done = false;
    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await WidgetsBinding.instance.endOfFrame;
      final tree = await captureTree(shot, fitScale: scale);
      if (tree == null) return;
      final png = await composeTreeImage(tree, pixelRatio: (2.6 / scale).clamp(3.0, 6.0));
      tree.dispose();
      if (png == null) return;
      done = await Native.saveAndShareImage(png, 'family-tree');
    } catch (_) {
      done = false;
    } finally {
      camera.value = before;
      if (mounted) setState(() => exporting = false);
    }
    if (!done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('לא הצלחתי לשמור את העץ כתמונה')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error) {
      return Center(
        child: TextButton(onPressed: load, child: const Text('טעינת הקשרים נכשלה · נסו שוב')),
      );
    }
    final f = family;
    if (f == null) return const Center(child: CircularProgressIndicator());
    if (widget.people.isEmpty) return const Center(child: Text('תנו שמות לאנשים כדי להוסיף אותם למשפחה'));
    // Only family: people with a family tie, the user, and the head of the
    // generation. Everyone else stays in the people tab.
    final linked = {
      for (final t in f.ties) ...[t.from, t.to],
    };
    final people = {
      for (final p in widget.people)
        if (linked.contains(p.id) || p.id == f.me || p.id == nasi) p.id: p,
    };
    final leader = people.remove(nasi);
    if (people.isEmpty) return start(f);
    final root = people[focus]?.id ?? people[f.me]?.id;
    final pending = f.suggestions().where((pair) => people.containsKey(pair.$1) && people.containsKey(pair.$2)).length;
    final wide = isLandscape(context);
    final toolbar = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (root != null && focus != null)
          TextButton(
            onPressed: () => select(null),
            child: Text(
              focus == f.me
                  ? 'חזרה לעץ'
                  : f.me == null
                  ? 'חזרה'
                  : 'חזרה אליי',
            ),
          ),
        if (pending > 0) TextButton(onPressed: () => propose(people), child: Text('הצעות ($pending)')),
        Flexible(
          child: TextButton.icon(
            icon: Icon(all ? Icons.unfold_less : Icons.unfold_more, size: 17),
            onPressed: () => setState(() {
              all = !all;
              framing = null;
              expanded.clear();
            }),
            label: Text(all ? 'קיפול' : 'כולם', maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'שמירה כתמונה',
          icon: const Icon(Icons.ios_share_rounded),
          onPressed: exporting ? null : exportImage,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'מרכוז',
          icon: const Icon(Icons.center_focus_strong),
          onPressed: () => setState(() => framing = null),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'איך משתמשים?',
          icon: const Icon(Icons.help_outline),
          onPressed: () => choose<void>('מפת המשפחה', const [
            ListTile(
              title: Text('לחיצה ארוכה להגדרה כנשיא הדור. לחצו על הדיוקן להארת הקשרים ועל הכיתוב לפתיחת האלבום.'),
            ),
            ListTile(
              title: Text('לחיצה על אדם מעבירה אליו את מרכז המפה. לחיצה ארוכה מאפשרת לסמן ״זה אני״ או לערוך קשר.'),
            ),
            ListTile(
              title: Text(
                'החזיקו וגררו מאדם לאדם להגדרת קשר. לחצו על קו לתמונות משותפות. אפשר להזיז את המפה ולצבוט להגדלה.',
              ),
            ),
          ]),
        ),
      ],
    );
    final tree = LayoutBuilder(
      builder: (context, box) {
        final header = leader == null ? 0.0 : (box.maxHeight * .205).clamp(76.0, 108.0);
        final view = Size(box.maxWidth, math.max(1, box.maxHeight - header));
        final map = FamilyMap(
          f,
          people.keys.toList(),
          root,
          expanded,
          all,
          view,
          focusSelf: focus != null && focus == f.me,
          order: order,
        );
        shown = map;
        shownView = view;
        final key = '$root/$view/${map.center}/${map.size}/$all/$expanded';
        if (framing != key) {
          framing = key;
          // Centred on what is drawn, every time the tree changes:
          // opening, folding, a branch, another person in the middle.
          // The user's own pinch or drag stays until the next change.
          // Readable first: a big tree keeps faces and names readable,
          // and the rest is a drag or a pinch away.
          final b = map.bounds;
          // On its side there is less height, so the tree may start a little smaller.
          final readable = wide ? .7 : .86;
          final scale = math.min(1.0, math.max(readable, math.min(view.width / b.width, view.height / b.height)));
          final dx = view.width / 2 - b.center.dx * scale;
          final dy = b.height * scale <= view.height ? view.height / 2 - b.center.dy * scale : 8 - b.top * scale;
          camera.value = Matrix4.identity()
            ..translateByDouble(dx, dy, 0, 1)
            ..scaleByDouble(scale, scale, 1, 1);
        }
        final viewer = Directionality(
          textDirection: TextDirection.ltr,
          child: InteractiveViewer(
            transformationController: camera,
            constrained: false,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            minScale: .32,
            maxScale: 3,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox.fromSize(
                key: canvas,
                size: map.size,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => shared(map.hit(d.localPosition), people),
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey((root, focus)),
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 650),
                          builder: (_, progress, _) => CustomPaint(painter: FamilyThreads(map, progress)),
                        ),
                      ),
                    ),
                    for (final id in map.points.keys)
                      AnimatedPositioned(
                        key: ValueKey(id),
                        duration: const Duration(milliseconds: 310),
                        curve: Curves.easeOutCubic,
                        left: map.points[id]!.dx - 46,
                        top: map.points[id]!.dy - map.sizes[id]! / 2,
                        width: 92,
                        child: _Relative(
                          person: people[id]!,
                          size: map.sizes[id]!,
                          self: id == f.me,
                          selected: id == root,
                          kin: map.relatives[id],
                          actions: actions,
                          edit: edit,
                          move: (p, at) => move(p, at, map),
                          household: f
                              .neighbors(id)
                              .entries
                              .any(
                                (e) =>
                                    map.points.containsKey(e.key) && (e.value == Kin.parent || e.value == Kin.partner),
                              ),
                          onTap: () => select(id == focus ? null : id),
                        ),
                      ),
                    if (!all && !exporting)
                      for (final id in map.branches)
                        Positioned(
                          left: map.points[id]!.dx + map.sizes[id]! / 2 - 10,
                          top: map.points[id]!.dy - 49,
                          child: IconButton.filledTonal(
                            tooltip: 'ענף ${people[id]!.name}',
                            visualDensity: VisualDensity.compact,
                            iconSize: 17,
                            icon: Icon(expanded.contains(id) ? Icons.unfold_less : Icons.unfold_more),
                            onPressed: () => setState(() {
                              if (!expanded.add(id)) expanded.remove(id);
                            }),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (leader == null) return viewer;
        return NasiScene(
          person: leader,
          map: map,
          camera: camera,
          height: header,
          album: () => widget.open(leader),
          actions: () => actions(leader),
          child: viewer,
        );
      },
    );
    final picture = RepaintBoundary(key: shot, child: tree);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Column(
        children: [
          if (!wide) toolbar,
          if (root == null)
            const Text(
              'לחיצה ארוכה לסימון ״זה אני״ · גרירה בין בועות לקישור',
              style: TextStyle(color: Aurora.muted, fontSize: 12),
            ),
          Expanded(
            child: wide
                ? Stack(
                    children: [
                      Positioned.fill(child: picture),
                      // On its side the buttons float over the tree's corner.
                      PositionedDirectional(end: 0, top: 0, width: 340, child: toolbar),
                    ],
                  )
                : picture,
          ),
          Padding(
            padding: EdgeInsets.only(bottom: wide ? 6 : 32),
            child: Wrap(
              spacing: 12,
              alignment: WrapAlignment.center,
              children: [
                for (final (label, color) in [
                  ('זוגיות', rose),
                  ('ילדים', violet),
                  ('אחים', mint),
                  ('הורים', blue),
                  ('סבים', gold),
                  ('דודים', peach),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 7, color: color),
                      const SizedBox(width: 3),
                      Text(label, style: const TextStyle(color: Aurora.muted, fontSize: 11)),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Relative extends StatefulWidget {
  const _Relative({
    required this.person,
    required this.size,
    required this.self,
    required this.selected,

    required this.kin,
    required this.actions,
    required this.edit,
    required this.move,
    required this.household,
    required this.onTap,
  });
  final PersonInfo person;
  final double size;
  final bool self, selected;
  final Kin? kin;
  final ValueChanged<PersonInfo> actions;
  final void Function(PersonInfo, PersonInfo) edit;
  final void Function(PersonInfo, Offset) move;

  /// Has a partner or children on the tree, who move along when dragged.
  final bool household;
  final VoidCallback onTap;
  @override
  State<_Relative> createState() => _RelativeState();
}

class _RelativeState extends State<_Relative> {
  double distance = 0;
  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    return DragTarget<PersonInfo>(
      onWillAcceptWithDetails: (d) => d.data.id != p.id,
      onAcceptWithDetails: (d) => widget.edit(d.data, p),
      builder: (ctx, candidates, rejected) {
        final target = candidates.isNotEmpty;
        return LongPressDraggable<PersonInfo>(
          data: p,
          maxSimultaneousDrags: 1,
          onDragStarted: () => distance = 0,
          onDragUpdate: (d) => distance += d.delta.distance,
          onDragEnd: (d) {
            if (!mounted || d.wasAccepted) return;
            if (distance < 12) {
              widget.actions(p);
            } else {
              widget.move(p, d.offset);
            }
          },
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Transform.translate(
            offset: const Offset(-32, -70),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaceAvatar(p.cover, size: 64),
                if (widget.household)
                  Material(
                    color: const Color(0xff201a31),
                    borderRadius: BorderRadius.circular(16),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: Text('יחד עם המשפחה', style: TextStyle(fontSize: 11, color: Aurora.lilac)),
                    ),
                  ),
              ],
            ),
          ),
          childWhenDragging: Opacity(opacity: .32, child: FaceAvatar(p.cover, size: widget.size)),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: target ? 0.85 : 1,
            child: Semantics(
              button: true,
              onLongPress: () => widget.actions(p),
              child: GestureDetector(
                onTap: widget.onTap,
                child: Column(
                  children: [
                    AnimatedScale(
                      scale: target ? 1.09 : 1,
                      duration: const Duration(milliseconds: 160),
                      child: SizedBox.square(
                        dimension: widget.size,
                        child: PebbleGlass(
                          pebble: Pebble.tracedHero,
                          glow: target || widget.selected ? 0.85 : .26,
                          image: FaceAvatar(p.cover, size: widget.size),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    ColoredBox(
                      color: const Color(0xff0b0913),
                      child: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                    if (widget.self || widget.kin != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xff201a31),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          [if (widget.self) 'זה אני', if (widget.kin != null) widget.kin!.label].join(' · '),
                          style: TextStyle(color: kinColor(widget.kin), fontSize: 10),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
