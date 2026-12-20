// The app's frame: four places at the bottom (photos, search, people,
// cleanup), like the photo apps people already know.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_hub.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'model.dart';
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

  static const height = 84.0;
  static const _side = 22.0;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final items = <(Widget Function(Color, double), String)>[
      ((c, s) => Icon(Icons.wb_sunny_outlined, color: c, size: s), 'תמונות'),
      ((c, s) => Icon(Icons.search_rounded, color: c, size: s), 'חיפוש'),
      ((c, s) => Icon(Icons.people_outline_rounded, color: c, size: s), 'אנשים'),
      ((c, s) => WandIcon(color: c, size: s - 2), 'ניקוי'),
    ];
    return SizedBox(
      height: height + bottom,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: index.toDouble()),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
        builder: (context, at, _) => LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final slot = (w - _side * 2) / items.length;
            // From the right, as Hebrew reads.
            double xOf(double i) => w - _side - slot * (i + 0.5);
            final sx = xOf(at);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(child: CustomPaint(painter: _BarPainter(sx))),
                ),
                for (var i = 0; i < items.length; i++)
                  Positioned(
                    left: xOf(i.toDouble()) - slot / 2,
                    width: slot,
                    top: 0,
                    height: height,
                    child: _NavItem(
                      near: (1 - (at - i).abs()).clamp(0.0, 1.0),
                      icon: items[i].$1,
                      label: items[i].$2,
                      iconTop: _BarPainter.bubbleCenterY(xOf(i.toDouble()), w) - 12,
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

class _BarPainter extends CustomPainter {
  _BarPainter(this.sx);

  /// Where the bubble is, across.
  final double sx;

  static const _r = 23.0, _bump = 14.0;

  /// The height of the arch at [x] (without the bump).
  static double archY(double x, double w) {
    final t = (x / w) * 2 - 1;
    return 12 + 22 * t * t;
  }

  static double bubbleCenterY(double x, double w) => archY(x, w) + _r - _bump + 3;

  /// The rim: the arch, rising smoothly around the bubble.
  static double rimY(double x, double w, double sx) {
    final d = (x - sx) / (_r * 1.25);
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
    canvas.drawPath(
      body,
      Paint()
        ..color = Aurora.violet.withValues(alpha: 0.2)
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 14),
    );
    canvas.drawPath(body, Paint()..color = const Color(0xFF13101C));
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x24CDBDFF), Color(0x06CDBDFF)],
        ).createShader(r),
    );
    // A soft light in the middle of the arch.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w / 2, archY(w / 2, w) + 4), width: w * 0.7, height: 46),
      Paint()
        ..shader = RadialGradient(colors: [Aurora.violet.withValues(alpha: 0.28), Aurora.violet.withValues(alpha: 0)])
            .createShader(Rect.fromCenter(center: Offset(w / 2, archY(w / 2, w)), width: w * 0.7, height: 46)),
    );
    // The bubble.
    final c = Offset(sx, bubbleCenterY(sx, w));
    canvas.drawCircle(
      c,
      _r + 6,
      Paint()
        ..color = Aurora.violet.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawCircle(
      c,
      _r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1,
          colors: [Color(0xFFC9B6FF), Color(0xFF9273FF), Color(0xFF5E43C9)],
        ).createShader(Rect.fromCircle(center: c, radius: _r)),
    );
    canvas.drawCircle(
      c.translate(-6, -8),
      9,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // The glowing rim, brightest in the middle and over the bubble.
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Aurora.violet.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = LinearGradient(
          colors: [
            Aurora.lilac.withValues(alpha: 0.1),
            Aurora.lilac.withValues(alpha: 0.95),
            Aurora.lilac.withValues(alpha: 0.1),
          ],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.sx != sx;
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.near,
    required this.icon,
    required this.label,
    required this.iconTop,
    required this.onTap,
  });

  /// 1 when the bubble is on this place, 0 when it is a place away or more.
  final double near;
  final Widget Function(Color, double) icon;
  final String label;
  final double iconTop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Color.lerp(Aurora.muted, Colors.white, near)!;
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
            Positioned(top: iconTop + 2 * (1 - near), child: icon(c, 24)),
            Positioned(
              top: 60,
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Heebo',
                  fontSize: 12.5,
                  fontWeight: near > 0.5 ? FontWeight.w800 : FontWeight.w500,
                  color: c,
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
