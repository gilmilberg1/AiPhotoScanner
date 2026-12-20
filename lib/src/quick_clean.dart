// Quick cleanup as a short daily game: 20 suggested photos, one card at a
// time. Swipe left to delete, right to keep. Nothing is deleted until the
// end, and then Android asks once for all of them.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'format.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
import 'ui.dart';

const _session = 20;

/// Days in a row with a finished quick cleanup, kept on the phone.
class Streak {
  Streak(this.last, this.days, this.best);
  final String last;
  final int days, best;

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  static Future<Streak> load() async {
    final v = (await Native.getPref('quickStreak').catchError((_) => null)) ?? '';
    final p = v.split('|');
    if (p.length != 3) return Streak('', 0, 0);
    return Streak(p[0], int.tryParse(p[1]) ?? 0, int.tryParse(p[2]) ?? 0);
  }

  /// The streak as it reads today (0 when a day was missed).
  int get current {
    final now = DateTime.now();
    if (last == _day(now) || last == _day(now.subtract(const Duration(days: 1)))) return days;
    return 0;
  }

  bool get doneToday => last == _day(DateTime.now());

  Future<Streak> finishToday() async {
    final now = DateTime.now();
    if (doneToday) return this;
    final n = last == _day(now.subtract(const Duration(days: 1))) ? days + 1 : 1;
    final s = Streak(_day(now), n, math.max(n, best));
    await Native.setPref('quickStreak', '${s.last}|${s.days}|${s.best}').catchError((_) {});
    return s;
  }
}

/// Photos already kept in a quick cleanup, so they don't come back.
class _Seen {
  static Future<Set<int>> load() async {
    final v = (await Native.getPref('quickSeen').catchError((_) => null)) ?? '';
    return {for (final s in v.split(',')) ?int.tryParse(s)};
  }

  static Future<void> add(Iterable<int> ids) async {
    final all = [...await load(), ...ids];
    final keep = all.length > 4000 ? all.sublist(all.length - 4000) : all;
    await Native.setPref('quickSeen', keep.join(',')).catchError((_) {});
  }
}

/// Today's cards: what the cleanup suggests, photos without people first.
Future<List<(int, String)>> quickPool() async {
  final s = model.suggestions;
  final a = model.analysis;
  if (s == null) return const [];
  final seen = await _Seen.load();
  final out = <int, String>{};
  void add(Iterable<int> ids, String why) {
    for (final id in ids) {
      if (model.keptIds.contains(id) || seen.contains(id)) continue;
      out.putIfAbsent(id, () => why);
    }
  }

  add(s.bad[Bad.accident] ?? const [], 'צולמה בטעות');
  add(s.bad[Bad.blurry] ?? const [], 'מטושטשת');
  add(s.bad[Bad.dark] ?? const [], 'חשוכה מדי');
  add([for (final g in s.duplicates) ...g.extra], 'יש כמעט אותה');
  add(s.oldScreenshots, 'צילום מסך ישן');
  add(s.whatsapp[WaKind.greeting] ?? const [], 'ברכה מוואטסאפ');
  add(s.whatsapp[WaKind.meme] ?? const [], 'מם מוואטסאפ');
  add(s.screenshots, 'צילום מסך');
  final list = out.entries.map((e) => (e.key, e.value)).toList();
  bool people(int id) => a?.mayShowPeople(id) ?? true;
  list.sort((x, y) => (people(x.$1) ? 1 : 0).compareTo(people(y.$1) ? 1 : 0));
  return list.take(_session).toList();
}

/// The entry card on the cleanup tab.
class QuickCleanCard extends StatefulWidget {
  const QuickCleanCard({super.key});

  @override
  State<QuickCleanCard> createState() => _QuickCleanCardState();
}

class _QuickCleanCardState extends State<QuickCleanCard> {
  Streak? _streak;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await Streak.load();
    if (mounted) setState(() => _streak = s);
  }

  Future<void> _start() async {
    final pool = await quickPool();
    if (!mounted) return;
    if (pool.isEmpty) {
      toast(context, 'אין כרגע תמונות להציע. כל הכבוד!');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuickCleanPage(cards: pool)));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = _streak;
    final days = s?.current ?? 0;
    final done = s?.doneToday ?? false;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
      child: Material(
        color: const Color(0xFF2B2250),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _start,
          child: Stack(
            children: [
              // A fanned stack of three cards as the picture.
              PositionedDirectional(end: 14, top: 16, bottom: 16, width: 86, child: _Fan()),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(Gap.xl, Gap.l, 110, Gap.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      done ? 'עוד סבב?' : 'ניקוי מהיר',
                      style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$_session תמונות, החלקה ימינה או שמאלה. דקה ביום.',
                      style: t.bodySmall?.copyWith(color: Colors.white70),
                    ),
                    const SizedBox(height: Gap.m),
                    Wrap(
                      spacing: Gap.s,
                      runSpacing: Gap.s,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Badge(
                          icon: Icons.local_fire_department_rounded,
                          color: const Color(0xFFFF9A3D),
                          text: days == 0 ? 'התחל רצף' : 'רצף $days ${days == 1 ? 'יום' : 'ימים'}',
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF2B2250),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: _start,
                          child: const Text('התחל'),
                        ),
                      ],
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

class _Fan extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ids = (model.suggestions?.screenshots ?? const <int>[]).take(3).toList();
    final bad = [for (final l in model.suggestions?.bad.values ?? const <List<int>>[]) ...l];
    final shown = [...bad.take(3), ...ids].take(3).toList();
    Widget card(int k) => Transform.rotate(
      angle: (k - 1) * 0.16,
      child: Container(
        width: 62,
        height: 84,
        decoration: BoxDecoration(
          color: const Color(0xFF4A3D80),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: k < shown.length ? PhotoThumb(shown[k], background: false) : null,
        ),
      ),
    );
    return Stack(alignment: Alignment.center, children: [card(0), card(2), card(1)]);
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

class QuickCleanPage extends StatefulWidget {
  const QuickCleanPage({super.key, required this.cards});
  final List<(int, String)> cards;

  @override
  State<QuickCleanPage> createState() => _QuickCleanPageState();
}

class _QuickCleanPageState extends State<QuickCleanPage> with TickerProviderStateMixin {
  final _delete = <int>{};
  final _keep = <int>{};
  final _history = <int>[];
  int _i = 0;
  Offset _drag = Offset.zero;
  late final AnimationController _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  Offset _flyFrom = Offset.zero, _flyTo = Offset.zero;
  Streak? _streak;
  bool _deleting = false;
  Deleted? _deleted;

  @override
  void initState() {
    super.initState();
    _fly.addListener(() {
      setState(() => _drag = Offset.lerp(_flyFrom, _flyTo, Curves.easeOutCubic.transform(_fly.value))!);
    });
    Streak.load().then((s) {
      if (mounted) setState(() => _streak = s);
    });
  }

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  int get _n => widget.cards.length;
  bool get _done => _i >= _n;

  Future<void> _decide(bool delete) async {
    if (_done || _fly.isAnimating) return;
    delete ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
    final w = MediaQuery.sizeOf(context).width;
    _flyFrom = _drag;
    _flyTo = Offset(delete ? -w * 1.4 : w * 1.4, _drag.dy + 40);
    await _fly.forward(from: 0);
    final id = widget.cards[_i].$1;
    setState(() {
      (delete ? _delete : _keep).add(id);
      _history.add(id);
      _i++;
      _drag = Offset.zero;
    });
    if (_done) {
      final s = await (_streak ?? await Streak.load()).finishToday();
      await _Seen.add(_keep);
      if (mounted) setState(() => _streak = s);
      HapticFeedback.heavyImpact();
    }
  }

  void _undo() {
    if (_history.isEmpty || _deleted != null) return;
    HapticFeedback.selectionClick();
    final id = _history.removeLast();
    setState(() {
      _delete.remove(id);
      _keep.remove(id);
      _i--;
      _drag = Offset.zero;
    });
  }

  int _bytes(Iterable<int> ids) {
    final a = model.analysis;
    return a == null ? 0 : ids.fold(0, (n, id) => n + a.size(id));
  }

  Future<void> _deleteNow() async {
    setState(() => _deleting = true);
    try {
      final d = await model.deletePhotos(_delete.toList());
      if (mounted) setState(() => _deleted = d);
    } on PlatformException catch (e) {
      if (mounted) {
        toast(context, e.code == 'old' ? 'מחיקה מתוך האפליקציה דורשת אנדרואיד 11 ומעלה' : 'המחיקה נכשלה: ${e.message}');
      }
    } catch (e) {
      if (mounted) toast(context, 'המחיקה נכשלה: $e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final days = _streak?.current ?? 0;
    return Theme(
      data: appTheme(Brightness.dark),
      child: Scaffold(
        backgroundColor: const Color(0xFF15122A),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          title: Text(_done ? 'סיימת!' : 'ניקוי מהיר'),
          actions: [
            if (days > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: _Badge(icon: Icons.local_fire_department_rounded, color: const Color(0xFFFF9A3D), text: '$days'),
              ),
            IconButton(
              tooltip: 'חזרה אחת',
              onPressed: _history.isEmpty || _deleted != null ? null : _undo,
              icon: const Icon(Icons.undo_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _i / _n),
                  duration: const Duration(milliseconds: 300),
                  builder: (_, v, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: v,
                      minHeight: 6,
                      color: const Color(0xFF8C7CFF),
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ),
              ),
              Expanded(child: _done ? _end(cs) : _deck()),
              if (!_done) _buttons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deck() {
    final w = MediaQuery.sizeOf(context).width;
    final p = (_drag.dx / (w * 0.3)).clamp(-1.0, 1.0);
    final cards = <Widget>[];
    for (var k = math.min(_i + 2, _n - 1); k >= _i; k--) {
      final depth = k - _i;
      final (id, why) = widget.cards[k];
      // The cards behind move up as the top one leaves.
      final lift = depth == 0 ? 0.0 : (depth - p.abs()).clamp(0.0, 2.0);
      Widget card = _SwipeCard(key: ValueKey(id), id: id, why: why, size: _bytes([id]));
      if (depth == 0) {
        card = Transform.translate(
          offset: _drag,
          child: Transform.rotate(
            angle: p * 0.14,
            child: Stack(
              fit: StackFit.expand,
              children: [
                card,
                if (p.abs() > 0.04) _Stamp(delete: p < 0, strength: p.abs()),
              ],
            ),
          ),
        );
      } else {
        card = Transform.translate(
          offset: Offset(0, 16 * lift),
          child: Transform.scale(scale: 1 - 0.05 * lift, child: card),
        );
      }
      cards.add(card);
    }
    return GestureDetector(
      onPanUpdate: (d) => setState(() => _drag += d.delta),
      onPanEnd: (d) {
        final v = d.velocity.pixelsPerSecond.dx;
        if (_drag.dx < -w * 0.25 || v < -900) {
          _decide(true);
        } else if (_drag.dx > w * 0.25 || v > 900) {
          _decide(false);
        } else {
          _flyFrom = _drag;
          _flyTo = Offset.zero;
          _fly.forward(from: 0);
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: Stack(fit: StackFit.expand, children: cards),
      ),
    );
  }

  Widget _buttons() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
    child: Directionality(
      // Each button sits on the side of its swipe: delete left, keep right.
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _RoundButton(
            icon: Icons.delete_outline_rounded,
            color: const Color(0xFFFF5A6A),
            label: 'למחיקה',
            onTap: () => _decide(true),
          ),
          Text(
            '${_i + 1} / $_n',
            style: const TextStyle(color: Colors.white60, fontWeight: FontWeight.w600),
          ),
          _RoundButton(
            icon: Icons.favorite_rounded,
            color: const Color(0xFF3DDC97),
            label: 'לשמור',
            onTap: () => _decide(false),
          ),
        ],
      ),
    ),
  );

  Widget _end(ColorScheme cs) {
    final d = _deleted;
    final days = _streak?.current ?? 0;
    final t = Theme.of(context).textTheme;
    final white = t.bodyLarge?.copyWith(color: Colors.white70);
    return Stack(
      children: [
        const Positioned.fill(child: _Burst()),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.4, end: 1),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.elasticOut,
                  builder: (_, v, child) => Transform.scale(scale: v, child: child),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [Color(0xFFFF9A3D), Color(0xFFFF5A6A)]),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 40),
                        Text(
                          '$days',
                          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  days <= 1 ? 'התחלת רצף!' : 'רצף של $days ימים',
                  style: t.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (d != null)
                  Text(
                    d.ids.isEmpty
                        ? 'שום תמונה לא נמחקה.'
                        : 'נמחקו ${count(d.ids.length)} תמונות ופינית ${bytesText(d.bytes)}.',
                    style: white,
                    textAlign: TextAlign.center,
                  )
                else
                  Text(
                    _delete.isEmpty
                        ? 'שמרת את כולן. אין מה למחוק היום.'
                        : 'סימנת ${count(_delete.length)} למחיקה, שיפנו ${bytesText(_bytes(_delete))}. '
                              'אנדרואיד יבקש אישור אחד לכולן.',
                    style: white,
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 26),
                if (d == null && _delete.isNotEmpty)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF5A6A),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(240, 52),
                    ),
                    onPressed: _deleting ? null : _deleteNow,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: Text('מחק ${count(_delete.length)} תמונות'),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(d == null && _delete.isNotEmpty ? 'בלי למחוק' : 'סיום'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SwipeCard extends StatefulWidget {
  const _SwipeCard({super.key, required this.id, required this.why, required this.size});
  final int id;
  final String why;
  final int size;

  @override
  State<_SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<_SwipeCard> {
  Uint8List? _full;

  @override
  void initState() {
    super.initState();
    Native.image(widget.id, 1400)
        .then((b) {
          if (mounted && b != null) setState(() => _full = b);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final d = model.dateOf(widget.id);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF241F42)),
            PhotoThumb(widget.id, fit: BoxFit.contain, background: false),
            if (_full != null) Image.memory(_full!, fit: BoxFit.contain, gaplessPlayback: true),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 120,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xCC000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              start: 18,
              end: 18,
              bottom: 16,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      widget.why,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    [if (d != null) dayLabel(d), if (widget.size > 0) bytesText(widget.size)].join(' · '),
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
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

/// The word that shows while dragging: "למחיקה" on the left, "לשמור" on the right.
class _Stamp extends StatelessWidget {
  const _Stamp({required this.delete, required this.strength});
  final bool delete;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final color = delete ? const Color(0xFFFF5A6A) : const Color(0xFF3DDC97);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              color: color.withValues(alpha: 0.18 * strength),
              border: Border.all(color: color.withValues(alpha: strength), width: 4),
            ),
          ),
          Align(
            alignment: delete ? Alignment.topRight : Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Transform.rotate(
                angle: delete ? 0.22 : -0.22,
                child: Opacity(
                  opacity: strength,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(delete ? Icons.delete_outline_rounded : Icons.favorite_rounded, color: Colors.white),
                        const SizedBox(width: 6),
                        Text(
                          delete ? 'למחיקה' : 'לשמור',
                          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.color, required this.label, required this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Material(
        color: color.withValues(alpha: 0.16),
        shape: CircleBorder(side: BorderSide(color: color, width: 2)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(dimension: 68, child: Icon(icon, color: color, size: 32)),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
      ),
    ],
  );
}

/// Soft coloured dots flying out once, for the end of a round.
class _Burst extends StatefulWidget {
  const _Burst();

  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) => CustomPaint(painter: _BurstPainter(_c.value)),
    ),
  );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t);
  final double t;
  static const _colors = [
    Color(0xFFFF9A3D),
    Color(0xFF8C7CFF),
    Color(0xFF3DDC97),
    Color(0xFFFFD166),
    Color(0xFFFF5A6A),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.32);
    final rnd = math.Random(3);
    final e = Curves.easeOutCubic.transform(t);
    for (var i = 0; i < 46; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final dist = (90 + rnd.nextDouble() * size.width * 0.55) * e;
      final fall = 160 * t * t;
      final p = c + Offset(math.cos(a) * dist, math.sin(a) * dist + fall);
      final r = 3.0 + rnd.nextDouble() * 5;
      final paint = Paint()..color = _colors[i % _colors.length].withValues(alpha: (1 - t).clamp(0.0, 1.0));
      canvas.drawCircle(p, r, paint);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}
