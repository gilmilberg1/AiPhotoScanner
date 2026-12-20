// The app's frame: four places at the bottom (photos, search, people,
// cleanup), like the photo apps people already know.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_hub.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'model.dart';
import 'obsidian.dart';
import 'people_page.dart';
import 'photos_tab.dart';
import 'search_tab.dart';
import 'story.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final Animation<double> _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
  static const _shown = AlwaysStoppedAnimation<double>(1);
  int tab = 0;
  final _search = GlobalKey<SearchTabState>();

  static AppShellState? of(BuildContext context) => context.findAncestorStateOfType<AppShellState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    model.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from settings or the camera: re-check access and new photos.
    if (state == AppLifecycleState.resumed) model.refreshAccess(startScan: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _anim.dispose();
    super.dispose();
  }

  void go(int i) {
    if (model.selecting) model.endSelecting();
    if (i != tab) HapticFeedback.selectionClick();
    if (i == 1 && tab == 1) _search.currentState?.focus();
    if (i != tab) _anim.forward(from: 0);
    setState(() => tab = i);
    if (i == 1 || i == 3) model.analyze();
    if (i == 1 || i == 2) model.loadPeople();
  }

  /// Opens the search tab and searches for [text].
  void searchFor(String text) {
    go(1);
    _search.currentState?.searchFor(text);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final m = model;
        if (m.pendingAction == 'memories' && m.memories.isNotEmpty) {
          m.pendingAction = null;
          final now = DateTime.now();
          final today = [
            for (final id in m.memories)
              if (m.dateOf(id) case final d? when d.month == now.month && d.day == now.day) id,
          ];
          final ids = today.isEmpty ? List<int>.of(m.memories) : today;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) openStory(context, spread(ids, 30), title: 'ביום הזה', subtitle: 'בשנים קודמות');
          });
        }
        return PopScope(
          canPop: !m.selecting && tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (m.selecting) {
              m.endSelecting();
            } else if (tab == 1 && m.mode != Mode.gallery) {
              _search.currentState?.clear();
            } else {
              go(0);
            }
          },
          child: Scaffold(
            backgroundColor: Aurora.night,
            extendBody: true,
            body: Stack(
              children: [
                const Positioned.fill(child: AuroraBackground()),
                Positioned.fill(
                  child: Builder(
                    builder: (context) => IndexedStack(
                      index: tab,
                      children: [
                        for (final (i, w) in [
                          const PhotosTab(),
                          SearchTab(key: _search),
                          const PeoplePage(embedded: true),
                          const CleanupHub(),
                        ].indexed)
                          // Only the visible tab's photos fly into the full-screen view.
                          HeroMode(
                            enabled: i == tab,
                            child: FadeTransition(opacity: i == tab ? _fade : _shown, child: w),
                          ),
                      ],
                    ),
                  ),
                ),
                const Positioned(top: 0, left: 0, right: 0, child: StatusScrim()),
              ],
            ),
            // The keyboard covers the tabs instead of pushing them up.
            bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
                ? null
                : GlassNavBar(key: const ValueKey('nav'), index: tab, onTap: go),
          ),
        );
      },
    );
  }
}

/// The bottom bar: a solid arched panel of dark glass with a glowing rim.
/// One round bubble marks the open place; its top is the rim itself, which
/// rises around it, and it slides along the arch from place to place.
/// From the right: photos, search, people, cleanup.
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({super.key, required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  /// The bar's height above the phone's own bottom strip, as in gil's design.
  static const height = 72.0;

  /// From the screen edge to the middle of the outer tab, and from one tab to
  /// the next, on a phone 360 wide.
  static const _first = 73.3, _slot = 71.1;

  /// The bar's whole height: the design keeps at least 24 below the names.
  static double total(BuildContext context) => height + math.max(MediaQuery.paddingOf(context).bottom, 24);

  @override
  Widget build(BuildContext context) {
    final items = <(Widget Function(Color, double), String)>[
      ((c, s) => LineIconView(LineIcon.photos, color: c, size: s), 'תמונות'),
      ((c, s) => LineIconView(LineIcon.search, color: c, size: s), 'חיפוש'),
      ((c, s) => LineIconView(LineIcon.people, color: c, size: s), 'אנשים'),
      ((c, s) => LineIconView(LineIcon.clean, color: c, size: s), 'ניקוי'),
    ];
    return SizedBox(
      height: total(context),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: index.toDouble()),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
        builder: (context, at, _) => LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final k = w / 360;
            final slot = _slot * k;
            // From the right, as Hebrew reads: tab centres measured from the design.
            double xOf(double i) => w - (_first + _slot * i) * k;
            final sx = xOf(at);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Real frosted glass: what scrolls under the bar is blurred.
                Positioned.fill(
                  child: ClipPath(
                    clipper: _BarClip(sx),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: RepaintBoundary(child: CustomPaint(painter: _BarPainter(sx))),
                ),
                for (var i = 0; i < items.length; i++)
                  Positioned(
                    left: xOf(i.toDouble()) - slot / 2,
                    width: slot,
                    top: 0,
                    height: height + 24,
                    child: _NavItem(
                      near: (1 - (at - i).abs()).clamp(0.0, 1.0),
                      icon: items[i].$1,
                      label: items[i].$2,
                      arc: _BarPainter.archY(xOf(i.toDouble()), w),
                      onTap: () => onTap(i),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BarClip extends CustomClipper<Path> {
  const _BarClip(this.sx);
  final double sx;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final p = Path()..moveTo(0, _BarPainter.rimY(0, w, sx));
    for (var x = 4.0; x <= w; x += 4) {
      p.lineTo(x, _BarPainter.rimY(x, w, sx));
    }
    return p
      ..lineTo(w, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_BarClip old) => old.sx != sx;
}

/// The bar: dark frosted glass from edge to edge, its top a smooth arc
/// rising to the middle with a thin lavender light along it. The open tab
/// sits in a glowing lavender orb of glass whose top is the bar's own arc,
/// rising around it, and the orb slides along the arc.
class _BarPainter extends CustomPainter {
  _BarPainter(this.sx);

  /// Where the orb is, across.
  final double sx;

  static const _r = 22.0, _bump = 6.0;

  /// The height of the arc at [x] (without the orb), measured from the design.
  static double archY(double x, double w) {
    final t = (x / w) * 2 - 1;
    return 1 + 23.7 * t * t;
  }

  static double bubbleCenterY(double x, double w) => archY(x, w) + 21;

  /// The rim: the arc, rising smoothly around the orb so it holds the orb's top.
  static double rimY(double x, double w, double sx) {
    final d = (x - sx) / (_r * 1.05);
    return archY(x, w) - _bump * math.exp(-d * d);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final top = Path()..moveTo(0, rimY(0, w, sx));
    for (var x = 2.0; x <= w; x += 2) {
      top.lineTo(x, rimY(x, w, sx));
    }
    final body = Path.from(top)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    final r = Offset.zero & size;
    // A faint lavender light spilling up from the arc.
    canvas.drawPath(
      body,
      Paint()
        ..color = Obsidian.glow.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 16),
    );
    canvas.drawPath(body, Paint()..color = const Color(0xC715131C));
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x26C5B4E3), Color(0x00C5B4E3)],
          stops: [0, 0.6],
        ).createShader(r),
    );
    // A soft light in the middle of the arc.
    final mid = Rect.fromCenter(center: Offset(w / 2, archY(w / 2, w) + 2), width: w * 0.8, height: 40);
    canvas.drawOval(
      mid,
      Paint()
        ..shader = RadialGradient(colors: [Obsidian.glow.withValues(alpha: 0.2), Obsidian.glow.withValues(alpha: 0)])
            .createShader(mid),
    );
    // The orb of glass: a soft pebble, turned a little, with light on its top rim.
    final c = Offset(sx, bubbleCenterY(sx, w));
    final orb = Pebble.tracedSecondary.path(const Size(43, 46)).shift(const Offset(-21.5, -23));
    canvas.drawCircle(
      c,
      _r + 4,
      Paint()
        ..color = Obsidian.glow.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.16);
    final box = Rect.fromCircle(center: Offset.zero, radius: _r);
    canvas.drawPath(
      orb,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.45),
          radius: 1.05,
          colors: [Color(0xD9E2D7F4), Color(0xB3A790D8), Color(0x996C57A6)],
          stops: [0, 0.55, 1],
        ).createShader(box),
    );
    canvas.save();
    canvas.clipPath(orb);
    canvas.drawPath(
      orb,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..color = Colors.white.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-5, -12), width: 26, height: 11),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();
    // The bright top rim: white over the top, fading to lavender and away.
    canvas.drawPath(
      orb,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.95),
            Obsidian.lavender.withValues(alpha: 0.55),
            Obsidian.lavender.withValues(alpha: 0.08),
          ],
          stops: const [0, 0.45, 0.9],
        ).createShader(box),
    );
    canvas.restore();
    // The arc's thin light: brightest in the middle, gone at the edges.
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..shader = LinearGradient(
          colors: [
            Obsidian.glow.withValues(alpha: 0),
            Obsidian.glow.withValues(alpha: 0.5),
            Obsidian.glow.withValues(alpha: 0),
          ],
        ).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          colors: [
            Obsidian.lavender.withValues(alpha: 0.05),
            Obsidian.lavender.withValues(alpha: 0.9),
            Obsidian.lavender.withValues(alpha: 0.05),
          ],
        ).createShader(r),
    );
    // Over the orb the arc is its rim: a little brighter.
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = RadialGradient(colors: [Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: _r * 1.6)),
    );
    // The small glowing dot under the open tab's name.
    final dot = Offset(sx, archY(sx, w) + 66.5);
    canvas.drawCircle(
      dot,
      4,
      Paint()
        ..color = Obsidian.glow.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(dot, 1.5, Paint()..color = Obsidian.text);
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.sx != sx;
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.near, required this.icon, required this.label, required this.arc, required this.onTap});

  /// 1 when the orb is on this place, 0 when it is a place away or more.
  final double near;
  final Widget Function(Color, double) icon;
  final String label;

  /// The height of the bar's arc over this tab.
  final double arc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Color.lerp(Obsidian.muted, Colors.white, near)!;
    final t = Curves.easeOut.transform(near);
    final size = 26 - 2 * t;
    // Measured from the design: icons 30.7 under the arc (21 in the orb),
    // names 51.6 under it (54.4 for the open tab).
    final iconMid = arc + 30.7 + (21 - 30.7) * t;
    final nameMid = arc + 51.6 + 2.8 * t;
    return Semantics(
      button: true,
      selected: near > 0.5,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            Positioned(top: iconMid - size / 2, child: icon(c, size)),
            Positioned(
              top: nameMid - 9,
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Heebo',
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: near > 0.5 ? FontWeight.w700 : FontWeight.w400,
                  color: Color.lerp(Obsidian.muted, Obsidian.text, near),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top bar while choosing photos, the same on every screen: how many,
/// this screen's own action (like "not this"), share, delete and select all.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    final m = model;
    final n = m.selected.length;
    final action = GridScope.of(context)?.action;
    final cs = Theme.of(context).colorScheme;
    return SliverAppBar(
      pinned: true,
      backgroundColor: const Color(0xFF1E1830),
      foregroundColor: Aurora.text,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
        side: BorderSide(color: Color(0x40CDBDFF)),
      ),
      leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: m.endSelecting, tooltip: 'סיום'),
      titleSpacing: 0,
      title: Text(n == 0 ? 'בחר' : 'נבחרו ${count(n)}', style: const TextStyle(fontSize: 18)),
      actions: [
        if (action != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 2),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Aurora.lilac,
                backgroundColor: const Color(0x22CDBDFF),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: Icon(action.icon, size: 18),
              label: Text(action.label),
              onPressed: n == 0
                  ? null
                  : () async {
                      final picked = m.selected.toList();
                      if (await action.run(context, picked)) m.endSelecting();
                    },
            ),
          ),
        IconButton(
          tooltip: 'שתף',
          icon: const Icon(Icons.share_outlined),
          onPressed: n == 0
              ? null
              : () {
                  if (n > 100) toast(context, 'אפשר לשתף עד 100 תמונות בכל פעם');
                  sharePhotos(context, m.selected.take(100).toList());
                },
        ),
        IconButton(
          tooltip: 'מחק',
          icon: Icon(Icons.delete_outline_rounded, color: n == 0 ? null : cs.error),
          onPressed: n == 0
              ? null
              : () async {
                  final gone = await deletePhotos(context, m.selected.toList());
                  if (gone.isNotEmpty) m.endSelecting();
                },
        ),
        IconButton(
          tooltip: 'בחר הכל',
          icon: const Icon(Icons.select_all_rounded),
          onPressed: () => m.setSelected({...m.selected, ...ids.take(500)}),
        ),
      ],
    );
  }
}
