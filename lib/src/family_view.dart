import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'family.dart';
import 'glass.dart';
import 'native.dart';
import 'obsidian.dart';
import 'people.dart';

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
  String? focus;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final f = Family.decode(await Native.getPref(Family.key));
      if (mounted) {
        setState(() {
          family = f;
          error = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = true);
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
    final choice = await choose<String>(a.name, [
      option(self ? 'ביטול הסימון ״זה אני״' : 'זה אני', 'self', icon: const Icon(Icons.person_outline)),
      if (widget.people.length > 1) option('הגדרת קשר משפחתי', 'link', icon: const Icon(Icons.people_outline)),
      option('לכל התמונות', 'photos', icon: const Icon(Icons.photo_library_outlined)),
    ]);
    if (!mounted) return;
    if (choice == 'photos') widget.open(a);
    if (choice == 'self') await save(family!.identify(self ? null : a.id));
    if (choice != 'link') return;
    final b = await choose<PersonInfo>('עם מי להגדיר קשר?', [
      for (final p in widget.people)
        if (p.id != a.id) option(p.name, p, icon: FaceAvatar(p.cover, size: 38)),
    ]);
    if (mounted && b != null) await edit(a, b);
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
      await save(family!.edit(a.id, b.id, pick == 'remove' ? null : Kin.values.byName(pick)));
    } on FormatException {
      message('הקשר סותר את סדר הדורות הקיים. בדקו את הקשרים שסימנתם');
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
    final people = {for (final p in widget.people) p.id: p};
    final active = people[focus];
    final ties = f.ties.where((t) => people.containsKey(t.from) && people.containsKey(t.to)).toList();
    final linked = {
      for (final t in ties) ...[t.from, t.to],
      if (people.containsKey(f.me)) f.me!,
    };
    final levels = Family(ties: ties).levels();
    final rows = <int, List<String>>{};
    for (final id in linked) {
      (rows[levels[id] ?? 0] ??= []).add(id);
    }
    final loose = people.keys.where((id) => !linked.contains(id)).toList();
    final width = MediaQuery.sizeOf(context).width;
    final columns = math.max(2, (width / 115).floor());
    final step = width / columns;
    final size = math.min(106.0, step - 10);
    final positions = <String, Offset>{};
    double y = 0;
    void place(List<String> ids) {
      for (var i = 0; i < ids.length; i += columns) {
        final n = math.min(columns, ids.length - i);
        for (var j = 0; j < n; j++) {
          positions[ids[i + j]] = Offset(width / 2 + ((n - 1) / 2 - j) * step, y + size / 2 + (j.isOdd ? 10 : 0));
        }
        y += size + 49;
      }
    }

    for (final level in rows.keys.toList()..sort()) {
      place(rows[level]!);
    }
    final divider = y;
    if (linked.isNotEmpty && loose.isNotEmpty) y += 37;
    place(loose);
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 32),
      children: [
        if (active == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Text(
              people.isEmpty
                  ? 'תנו שמות לאנשים בכרטיס ״מי זה?״ כדי להוסיף אותם למשפחה'
                  : 'לחיצה ארוכה להגדרת ״זה אני״ או קשר משפחתי. אפשר גם להחזיק ולגרור בועה לבועה אחרת.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Aurora.muted, fontSize: 13),
            ),
          ),
        if (active != null)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: TextButton(
                  onPressed: () => widget.open(active),
                  child: Text('לתמונות של ${active.name}', overflow: TextOverflow.ellipsis),
                ),
              ),
              IconButton(
                tooltip: 'הצגת כולם',
                onPressed: () => setState(() => focus = null),
                icon: const Icon(Icons.groups_rounded),
              ),
            ],
          ),
        SizedBox(
          height: y,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: _Threads(positions, ties, active?.id))),
              ),
              if (linked.isNotEmpty && loose.isNotEmpty)
                Positioned(
                  top: divider,
                  right: 22,
                  child: const Text('טרם חוברו', style: TextStyle(color: Aurora.muted)),
                ),
              for (final entry in positions.entries)
                AnimatedPositioned(
                  key: ValueKey(entry.key),
                  duration: const Duration(milliseconds: 390),
                  curve: Curves.easeOutCubic,
                  left: entry.value.dx - size / 2,
                  top: entry.value.dy - size / 2,
                  width: size,
                  child: _Relative(
                    person: people[entry.key]!,
                    size: size,
                    self: f.me == entry.key,
                    selected: active?.id == entry.key,
                    kin: active == null ? null : f.relation(entry.key, active.id),
                    filtering: active != null,
                    onTap: () => setState(() => focus = focus == entry.key ? null : entry.key),
                    actions: actions,
                    edit: edit,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Relative extends StatefulWidget {
  const _Relative({
    required this.person,
    required this.size,
    required this.self,
    required this.selected,
    required this.filtering,
    required this.kin,
    required this.actions,
    required this.edit,
    required this.onTap,
  });
  final PersonInfo person;
  final double size;
  final bool self, selected, filtering;
  final Kin? kin;
  final ValueChanged<PersonInfo> actions;
  final void Function(PersonInfo, PersonInfo) edit;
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
            if (mounted && !d.wasAccepted && distance < 12) widget.actions(p);
          },
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Transform.translate(offset: const Offset(-32, -70), child: FaceAvatar(p.cover, size: 64)),
          childWhenDragging: Opacity(opacity: .32, child: FaceAvatar(p.cover, size: widget.size)),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: widget.filtering && !widget.selected && widget.kin == null && !target ? 0.35 : 1,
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
                          child: Align(
                            alignment: const Alignment(0, .68),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: onPhoto(13)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (widget.self || widget.kin != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xff201a31),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          [if (widget.self) 'זה אני', if (widget.kin != null) widget.kin!.label].join(' · '),
                          style: const TextStyle(color: Aurora.lilac, fontSize: 12),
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

class _Threads extends CustomPainter {
  _Threads(this.positions, this.ties, this.focus);
  final Map<String, Offset> positions;
  final List<Tie> ties;
  final String? focus;
  @override
  void paint(Canvas canvas, Size size) {
    for (final t in ties) {
      final a = positions[t.from]!, b = positions[t.to]!;
      final color = switch (t.kin) {
        Kin.partner => const Color(0xFFFFDA93),
        Kin.sibling => const Color(0xFF99DAEE),
        _ => Aurora.lilac,
      };
      final bright = focus == t.from || focus == t.to;
      final opacity = bright
          ? 1.0
          : focus == null
          ? 0.68
          : .12;
      final path = Path()..moveTo(a.dx, a.dy);
      if ((a.dy - b.dy).abs() < 20) {
        path.cubicTo(a.dx, a.dy - 56, b.dx, b.dy - 56, b.dx, b.dy);
      } else {
        final mid = (a.dy + b.dy) / 2;
        path.cubicTo(a.dx + 28, mid, b.dx - 28, mid, b.dx, b.dy);
      }
      final paint = Paint()..style = PaintingStyle.stroke;
      canvas.drawPath(
        path,
        paint
          ..strokeWidth = 5
          ..color = color.withValues(alpha: opacity * .15),
      );
      canvas.drawPath(
        path,
        paint
          ..strokeWidth = bright ? 2 : 1.3
          ..color = color.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(_Threads old) => old.focus != focus || old.positions != positions || old.ties != ties;
}
