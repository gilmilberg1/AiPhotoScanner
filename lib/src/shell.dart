import 'shortcuts.dart';
// The app's frame: four places at the bottom (photos, search, people,
// cleanup), like the photo apps people already know.

import 'assign_person.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'baked.dart';

import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_hub.dart';
import 'cleanup.dart';
import 'format.dart';
import 'glass.dart';
import 'grid.dart';
import 'model.dart';
import 'layout.dart';
import 'obsidian.dart';
import 'people_page.dart';
import 'photos_tab.dart';
import 'quiet.dart';
import 'search_tab.dart';
import 'story.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// Where the strip of the four screens is: 0 photos, 1 search, 2 people,
  /// 3 cleanup, and between while it moves. The bar's orb follows it.
  late final AnimationController _pos = AnimationController.unbounded(vsync: this, value: 0);
  int tab = 0;
  final _photos = GlobalKey<PhotosTabState>();
  final _people = GlobalKey<PeoplePageState>();
  final _cleanup = ScrollController();
  final _search = GlobalKey<SearchTabState>();

  /// Made on every build: the search screen follows the app's state through
  /// its parent.
  /// One widget each, made once, so a change elsewhere does not rebuild them.
  late final List<Widget> _screens = [
    PhotosTab(key: _photos),
    SearchTab(key: _search),
    PeoplePage(key: _people, embedded: true),
    CleanupHub(controller: _cleanup),
  ];
  List<Widget> _pages() => _screens;

  /// Whether each screen is out of sight, so it waits with its updates.
  final _hidden = [for (var i = 0; i < 4; i++) ValueNotifier<bool>(i != 0)];

  void _syncHidden() {
    final at = _pos.value;
    for (var i = 0; i < 4; i++) {
      final shown = (at - i).abs() < 1 || i == tab || (_dragging && (tab - i).abs() <= 1);
      _hidden[i].value = !shown;
    }
  }

  /// One move between screens, as in TOUCH: one slide of the whole strip,
  /// landing with a slight give.
  static const _travel = Duration(milliseconds: 380);
  static const _land = Cubic(0.25, 1.2, 0.4, 1);

  /// A drag changes screen past this many points, or on a quick flick.
  static const _swipe = 50.0, _flick = 450.0;

  final _fingers = <int>{};

  /// Screens made so far. A screen is first made when it comes into view, so
  /// opening the app loads the photos screen alone; once made it is kept.
  final _seen = <int>{0};
  bool _dragging = false;
  double _dragFrom = 0;

  static AppShellState? of(BuildContext context) => context.findAncestorStateOfType<AppShellState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    model.similarReady.addListener(_openSimilar);
    model.init();
    _pos.addListener(_syncHidden);
    _warmLater(const Duration(seconds: 5));
  }

  void _openSimilar() {
    if (!mounted) return;
    _search.currentState?.showSimilar();
    if (tab != 1) go(1);
  }

  Timer? _warm;

  /// The other screens are made while nothing happens, one at a time, so
  /// the first move to a screen only slides a finished picture.
  void _warmLater(Duration after) {
    _warm?.cancel();
    _warm = Timer(after, () {
      if (!mounted) return;
      final next = [
        for (var i = 0; i < 4; i++)
          if (!_seen.contains(i)) i,
      ];
      if (next.isEmpty) return;
      if (_fingers.isNotEmpty || _pos.isAnimating || model.selecting) {
        _warmLater(const Duration(milliseconds: 800));
        return;
      }
      setState(() => _seen.add(next.first));
      _warmLater(const Duration(milliseconds: 1500));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from settings or the camera: re-check access and new photos.
    if (state == AppLifecycleState.resumed) model.refreshAccess(startScan: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _warm?.cancel();
    model.similarReady.removeListener(_openSimilar);
    _cleanup.dispose();
    _pos.dispose();
    for (final h in _hidden) {
      h.dispose();
    }
    super.dispose();
  }

  void tabMenu(int i) {
    void jump(VoidCallback f) {
      setState(() => _seen.add(i));
      go(i);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) f();
      });
    }

    shortcuts(context, ['תמונות', 'חיפוש', 'אנשים', 'ניקוי'][i], switch (i) {
      0 => [
        (Icons.calendar_month, 'בחירת תאריך', () => calendar(context)),
        (Icons.touch_app, 'מדריך מחוות', () => gestureHelp(context)),
        (Icons.photo_album, 'האלבומים שלי', () => collections(context)),
        (Icons.favorite, 'מועדפים', () => openAlbum(context, 'מועדפים', model.favorites)),
      ],
      1 => [
        (Icons.mic, 'חיפוש קולי', () => jump(() => _search.currentState?.voice())),
        (Icons.image_search, 'חיפוש לפי תמונה', () => jump(() => _search.currentState?.byImage())),
        for (final q in {...model.pins, ...model.recent}) (Icons.history, q, () => searchFor(q)),
      ],
      2 => [
        for (final (j, label) in ['כל האנשים', 'מועדפים', 'עץ המשפחה', 'ללא שם'].indexed)
          (Icons.people_outline, label, () => jump(() => _people.currentState?.jump(j))),
      ],
      _ => [
        for (final (j, label) in ['כפולות ודומות', 'לא מוצלחות', 'צילומי מסך', 'וואטסאפ'].indexed)
          (
            Icons.cleaning_services_outlined,
            label,
            () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CleanupPage(initialTab: j))),
          ),
      ],
    });
  }

  void go(int i) {
    if (tab == 2 && i != 2) _people.currentState?.cancelChoice();
    if (tab == i) {
      if (i == 0) _photos.currentState?.top();
      if (i == 1) _search.currentState?.top();
      if (i == 2) _people.currentState?.top();
      if (i == 3 && _cleanup.hasClients) _cleanup.jumpTo(0);
    }
    if (model.selecting) model.endSelecting();

    if (i != tab) {
      FocusManager.instance.primaryFocus?.unfocus();
      HapticFeedback.selectionClick();
      setState(() => tab = i);
      _syncHidden();
      // The screen asks for what it shows once the move has landed, so an
      // answer never redraws the screens in the middle of the slide.
      Future.delayed(_travel + const Duration(milliseconds: 60), () {
        if (!mounted || tab != i) return;
        if (i == 1 || i == 3) model.analyze();
        if (i == 1 || i == 2) model.loadPeople(fresh: false);
      });
    }
    _slideTo(i);
  }

  /// Slides the strip to screen [i], landing with a slight give between
  /// screens and softly at either end.
  void _slideTo(int i) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pos.value = i.toDouble();
      return;
    }
    final edge = i == 0 || i == 3;
    _pos.animateTo(i.toDouble(), duration: _travel, curve: edge ? Curves.easeOutCubic : _land);
  }

  /// Which way the next screen lies on the screen: in Hebrew it is to the
  /// left (-1), as in a Hebrew book, so a finger moving right brings it in.
  double _dir(BuildContext context) => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  bool get _canDrag => !model.selecting && MediaQuery.viewInsetsOf(context).bottom == 0;

  void _dragStart(DragStartDetails d) {
    if (!_canDrag || _fingers.length > 1) return;
    _pos.stop();
    _dragging = true;
    _dragFrom = _pos.value;
    _syncHidden();
  }

  void _dragUpdate(DragUpdateDetails d, double width) {
    if (!_dragging) return;
    if (_fingers.length > 1) {
      _dragCancel();
      return;
    }
    var v = _pos.value - _dir(context) * d.delta.dx / width;
    // Past the first or last screen it gives a little and no more.
    if (v < 0) v = _pos.value + (v - _pos.value) * 0.3;
    if (v > 3) v = _pos.value + (v - _pos.value) * 0.3;
    _pos.value = v.clamp(-0.12, 3.12);
  }

  void _dragEnd(DragEndDetails d, double width) {
    if (!_dragging) return;
    _dragging = false;
    _syncHidden();
    final moved = (_pos.value - _dragFrom) * width;
    final speed = -_dir(context) * (d.primaryVelocity ?? 0);
    var to = tab;
    if (moved > _swipe || speed > _flick) {
      to = (tab + 1).clamp(0, 3);
    } else if (moved < -_swipe || speed < -_flick) {
      to = (tab - 1).clamp(0, 3);
    }
    go(to);
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _syncHidden();
    _slideTo(tab);
  }

  /// Opens the search tab and searches for [text].
  void searchFor(String text) {
    go(1);
    final s = _search.currentState;
    if (s != null) {
      s.searchFor(text);
      return;
    }
    // The search screen is made in the next frame.
    setState(() => _seen.add(1));
    WidgetsBinding.instance.addPostFrameCallback((_) => _search.currentState?.searchFor(text));
  }

  /// The four screens side by side. Each is drawn on its own layer, so a
  /// move only shifts finished pictures; a screen out of sight keeps its
  /// place and state but is not drawn.
  Widget _strip(BuildContext context) {
    final pages = _pages();
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return Listener(
          onPointerDown: (e) {
            _fingers.add(e.pointer);
            // Each touch puts off making the other screens until things are quiet.
            if (_seen.length < 4) _warmLater(const Duration(milliseconds: 2500));
          },
          onPointerUp: (e) => _fingers.remove(e.pointer),
          onPointerCancel: (e) => _fingers.remove(e.pointer),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _dragStart,
            onHorizontalDragUpdate: (d) => _dragUpdate(d, w),
            onHorizontalDragEnd: (d) => _dragEnd(d, w),
            onHorizontalDragCancel: _dragCancel,
            child: AnimatedBuilder(
              animation: _pos,
              builder: (context, _) {
                final at = _pos.value;
                final dir = _dir(context);
                for (var i = 0; i < pages.length; i++) {
                  if ((at - i).abs() < 1) _seen.add(i);
                }
                return Stack(
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      if (!_seen.contains(i))
                        const SizedBox.shrink()
                      else
                        Positioned.fill(
                          // Out of sight a screen neither animates nor takes touches.
                          child: Visibility(
                            // Drawn: the screens in view, the one being moved
                            // to and those beside it, so a slide never has to
                            // draw a whole screen halfway. The others wait,
                            // made but not drawn.
                            visible: (at - i).abs() < 1 || (tab - i).abs() <= 1,
                            maintainState: true,
                            child: TickerMode(
                              enabled: (at - i).abs() < 1,
                              child: IgnorePointer(
                                ignoring: i != tab,
                                child: ExcludeSemantics(
                                  excluding: (at - i).abs() >= 1,
                                  child: Transform.translate(
                                    offset: Offset(dir * (i - at).clamp(-1.5, 1.5) * w, 0),
                                    child: HeroMode(
                                      enabled: i == tab,
                                      child: RepaintBoundary(
                                        child: OutOfSight(hidden: _hidden[i], child: pages[i]),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final m = model;
        final wide = isLandscape(context);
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
            if (tab == 2 && (_people.currentState?.cancelChoice() ?? false)) return;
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
                // On its side the tabs run down the right edge, beside the screens.
                if (wide) ...[
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    right: GlassNavRail.width,
                    child: ClipRect(child: _strip(context)),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: GlassNavRail.width,
                    child: GlassNavRail(index: tab, position: _pos, onTap: go),
                  ),
                ] else
                  Positioned.fill(child: _strip(context)),
                const Positioned(top: 0, left: 0, right: 0, child: StatusScrim()),
              ],
            ),
            // The keyboard covers the tabs instead of pushing them up.
            bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
                ? null
                : m.selecting
                ? SelectionDock(key: ValueKey(m.selected.length))
                : wide
                ? null
                : GlassNavBar(key: const ValueKey('nav'), index: tab, position: _pos, onTap: go),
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
  const GlassNavBar({super.key, required this.index, required this.onTap, this.position});
  final int index;

  /// Where the screens are while they move; the orb travels with them.
  final Animation<double>? position;
  final ValueChanged<int> onTap;

  /// The bar's height above the phone's own bottom strip, as in gil's design.
  static const height = 72.0;

  /// From the screen edge to the middle of the outer tab, and from one tab to
  /// the next, on a phone 360 wide.
  static const _first = 73.3, _slot = 71.1;

  /// Builds with the orb's place: the moving screens' place when given,
  /// otherwise its own slide to [index].
  Widget _follow(Widget Function(BuildContext, double) build) {
    final p = position;
    if (p != null) {
      return AnimatedBuilder(animation: p, builder: (context, _) => build(context, p.value.clamp(0.0, 3.0)));
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: index.toDouble()),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeInOutCubic,
      builder: (context, at, _) => build(context, at),
    );
  }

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
      child: _follow(
        (context, at) => LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final k = w / 360;
            final slot = _slot * k;
            // Measure from the right for both the tabs and the moving orb.
            double xOf(double i) => w - (_first + _slot * i) * k;
            final sx = xOf(at);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // The bar's glass is painted, not a live blur of what scrolls
                // under it, which a simple phone would redo on every frame.
                Positioned.fill(
                  child: RepaintBoundary(
                    child: (at - at.round()).abs() < 0.001
                        ? BakedPaint(margin: 40, painter: _BarPainter(sx))
                        : CustomPaint(painter: _BarPainter(sx, moving: true)),
                  ),
                ),
                for (var i = 0; i < items.length; i++)
                  Positioned(
                    left: xOf(i.toDouble()) - slot / 2,
                    width: slot,
                    top: 0,
                    height: height + 24,
                    child: GestureDetector(
                      onLongPress: () => AppShellState.of(context)?.tabMenu(i),
                      child: _NavItem(
                        near: (1 - (at - i).abs()).clamp(0.0, 1.0),
                        icon: items[i].$1,
                        label: items[i].$2,
                        arc: _BarPainter.archY(xOf(i.toDouble()), w),
                        onTap: () => onTap(i),
                      ),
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

/// The bar: dark frosted glass from edge to edge, its top a smooth arc
/// rising to the middle with a thin lavender light along it. The open tab
/// sits in a glowing lavender orb of glass whose top is the bar's own arc,
/// rising around it, and the orb slides along the arc.
class _BarPainter extends CustomPainter {
  _BarPainter(this.sx, {this.moving = false});

  /// Where the orb is, across.
  final double sx;

  /// While the orb slides the bar is drawn on every frame, so the soft blurs
  /// are left out then (a weak phone pays for each blur on each frame); at
  /// rest the full bar is drawn once and kept as a picture.
  final bool moving;

  /// The orb's radius, and the radius of the rim that wraps over it.
  static const _r = 22.0, _rim = 24.5;

  /// How far below the arc the orb's middle sits: most of it rises above the
  /// arc, and the rim lifts to hold it.
  static const lift = 8.0;

  /// How softly the rim leaves the arc and climbs onto the orb.
  static const _soft = 14.0;

  /// The height of the arc at [x] (without the orb), measured from the design.
  static double archY(double x, double w) {
    final t = (x / w) * 2 - 1;
    return 1 + 30 * t * t;
  }

  static double bubbleCenterY(double x, double w) => archY(x, w) + lift;

  /// The rim: the arc itself, which climbs over the orb so that its top is
  /// the orb's top, joining the arc again with soft shoulders on each side.
  static double rimY(double x, double w, double sx) {
    final a = archY(x, w);
    final dx = x - sx;
    if (dx.abs() >= _rim + _soft * 2) return a;
    final cy = bubbleCenterY(sx, w);
    final b = dx.abs() < _rim ? cy - math.sqrt(_rim * _rim - dx * dx) : a + _soft * 2;
    // A smooth minimum: whichever is higher on screen, with rounded joins.
    final hh = (0.5 + 0.5 * (b - a) / _soft).clamp(0.0, 1.0);
    return b + (a - b) * hh - _soft * hh * (1 - hh);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final top = Path()..moveTo(0, rimY(0, w, sx));
    for (var x = 1.0; x <= w; x += 1) {
      top.lineTo(x, rimY(x, w, sx));
    }
    final body = Path.from(top)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    final r = Offset.zero & size;
    // A faint lavender light spilling up from the arc.
    if (!moving) {
      canvas.drawPath(
        body,
        Paint()
          ..color = Obsidian.glow.withValues(alpha: 0.16)
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 16),
      );
    }
    canvas.drawPath(body, Paint()..color = const Color(0xF20F0E16));
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x0EC5B4E3), Color(0x00C5B4E3)],
          stops: [0, 0.6],
        ).createShader(r),
    );
    // A soft light in the middle of the arc.
    canvas.save();
    canvas.translate(w / 2, archY(w / 2, w) + 1);
    canvas.scale(w / 58, 1);
    final mid = Rect.fromCircle(center: Offset.zero, radius: 14);
    canvas.drawOval(
      mid,
      Paint()..shader = const RadialGradient(colors: [Color(0x48CCB9FF), Color(0x00A890D8)]).createShader(mid),
    );
    canvas.restore();
    // The orb of glass: a soft pebble, turned a little, with light on its top rim.
    final c = Offset(sx, bubbleCenterY(sx, w));
    final orb = Pebble.tracedSecondary.path(const Size(43, 46)).shift(const Offset(-21.5, -23));
    if (moving) {
      final glow = Rect.fromCircle(center: c, radius: _r + 20);
      canvas.drawCircle(
        c,
        _r + 20,
        Paint()
          ..shader = RadialGradient(
            colors: [Obsidian.glow.withValues(alpha: 0.5), Obsidian.glow.withValues(alpha: 0)],
            stops: const [0.45, 1],
          ).createShader(glow),
      );
    } else {
      canvas.drawCircle(
        c,
        _r + 4,
        Paint()
          ..color = Obsidian.glow.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }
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
          colors: [Color(0xCC9B81C9), Color(0xB366518F), Color(0x995A428A)],
          stops: [0, 0.55, 1],
        ).createShader(box),
    );
    if (!moving) {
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
          ..color = Colors.white.withValues(alpha: 0.12)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.restore();
    }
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
            Colors.white.withValues(alpha: 0.63),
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
        ..strokeWidth = 5
        ..shader = LinearGradient(
          colors: [
            Obsidian.glow.withValues(alpha: 0),
            Obsidian.glow.withValues(alpha: 0.78),
            Obsidian.glow.withValues(alpha: 0),
          ],
        ).createShader(r)
        ..maskFilter = moving ? null : const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = LinearGradient(
          colors: [
            Obsidian.lavender.withValues(alpha: 0.05),
            Obsidian.lavender.withValues(alpha: 1),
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
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.sx != sx || old.moving != moving;
}

/// The tabs on a phone turned on its side: the same bar of glass, standing
/// along the right edge with its glowing arc facing the screens. Photos is at
/// the top, as it is rightmost on the bar; the orb slides up and down.
class GlassNavRail extends StatelessWidget {
  const GlassNavRail({super.key, required this.index, required this.onTap, this.position});
  final int index;
  final Animation<double>? position;
  final ValueChanged<int> onTap;

  static const width = sideRailWidth;

  @override
  Widget build(BuildContext context) {
    final items = <(Widget Function(Color, double), String)>[
      ((c, s) => LineIconView(LineIcon.photos, color: c, size: s), 'תמונות'),
      ((c, s) => LineIconView(LineIcon.search, color: c, size: s), 'חיפוש'),
      ((c, s) => LineIconView(LineIcon.people, color: c, size: s), 'אנשים'),
      ((c, s) => LineIconView(LineIcon.clean, color: c, size: s), 'ניקוי'),
    ];
    return GlassNavBar(index: index, onTap: onTap, position: position)._follow(
      (context, at) => LayoutBuilder(
        builder: (context, box) {
          final h = box.maxHeight;
          final k = h / 360;
          final slot = GlassNavBar._slot * k;
          // Along the bar from its right end, which is the rail's top.
          double along(double i) => (GlassNavBar._first + GlassNavBar._slot * i) * k;
          final sx = h - along(at);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _RailPainter(_BarPainter(sx, moving: (at - at.round()).abs() >= 0.001))),
                ),
              ),
              for (var i = 0; i < items.length; i++)
                Positioned(
                  left: 0,
                  width: width,
                  top: along(i.toDouble()) - slot / 2,
                  height: slot,
                  child: GestureDetector(
                    onLongPress: () => AppShellState.of(context)?.tabMenu(i),
                    child: _RailItem(
                      near: (1 - (at - i).abs()).clamp(0.0, 1.0),
                      icon: items[i].$1,
                      label: items[i].$2,
                      arc: _BarPainter.archY(h - along(i.toDouble()), h),
                      onTap: () => onTap(i),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The bar's painter turned a quarter: its top edge, the arc, faces left.
class _RailPainter extends CustomPainter {
  _RailPainter(this.bar);
  final _BarPainter bar;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(0, size.height);
    canvas.rotate(-math.pi / 2);
    bar.paint(canvas, Size(size.height, size.width));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RailPainter old) => bar.shouldRepaint(old.bar);
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.near,
    required this.icon,
    required this.label,
    required this.arc,
    required this.onTap,
  });
  final double near;
  final Widget Function(Color, double) icon;
  final String label;
  final double arc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Color.lerp(Obsidian.muted, Colors.white, near)!;
    final t = Curves.easeOut.transform(near);
    final size = 25 - 2 * t;
    // Across the rail: the icon moves into the orb, which sits on the arc.
    final iconX = arc + 40 + (_BarPainter.lift - 40) * t;
    final nameX = arc + 40 - 14 * t;
    return Semantics(
      button: true,
      selected: near > 0.5,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final mid = box.maxHeight / 2;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(left: iconX - size / 2, top: mid - size / 2 - 8 * (1 - t), child: icon(c, size)),
                Positioned(
                  left: nameX - 30,
                  width: 60,
                  top: mid + 14 + 10 * t,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Heebo',
                      fontSize: 11,
                      height: 1.35,
                      fontWeight: near > 0.5 ? FontWeight.w700 : FontWeight.w400,
                      color: Color.lerp(Obsidian.muted, Obsidian.text, near),
                    ),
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
    final size = 25 - 2 * t;
    // Keep labels on the arc while the selected icon rises into the orb.
    final iconMid = arc + 30 + (_BarPainter.lift - 30) * t + 3 * (arc / 12) * (1 - t);
    final nameMid = arc + 50 + 3 * t;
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
                  fontSize: 11,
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
class SelectionDock extends StatelessWidget {
  const SelectionDock({super.key, this.transfer, this.remove, this.removeLabel, this.album});
  final VoidCallback? transfer, remove;
  final String? removeLabel, album;
  @override
  Widget build(BuildContext context) {
    Widget tool(IconData icon, String label, String tip, VoidCallback tap, {Key? key, VoidCallback? hold}) => Expanded(
      child: Tooltip(
        message: tip,
        child: InkWell(
          key: key,
          onTap: tap,
          onLongPress: hold,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: icon == Icons.delete_outline ? const Color(0xffffa8ae) : null),
                const SizedBox(height: 3),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
    final ids = model.selected.toList();
    final favorite = model.favorites.containsAll(ids);

    final person = transfer != null;
    void share() => sharePhotos(context, ids);
    void favoriteTap() => model.toggleFavorites(ids);
    void save() => addAlbum(context, ids);
    void similar() {
      model.endSelecting();
      Navigator.of(context).popUntil((route) => route.isFirst);
      model.findSimilar(ids.single);
    }

    void shareOptions() => shortcuts(context, 'שיתוף', [
      (Icons.share_outlined, 'שיתוף דרך המכשיר', share),
      if (ids.length == 1) (Icons.copy, 'העתקה', () => copyPhoto(context, ids.single)),
      (Icons.photo_album_outlined, 'שמירה באלבום', save),
    ]);
    void more() => shortcuts(context, 'נבחרו ${count(ids.length)}', [
      (Icons.photo_library_outlined, 'צפייה בבחירה', () => openAlbum(context, 'התמונות שנבחרו', ids, preview: true)),
      if (person || ids.length == 2)
        (Icons.favorite_outline, favorite ? 'הסרה מהמועדפים' : 'הוספה למועדפים', favoriteTap),
      if (person || ids.length == 1) (Icons.photo_album_outlined, 'הוספה לאלבום', save),
      if (person && ids.length == 2) (Icons.compare, 'השוואה', () => compare(context, ids)),
      if (ids.length == 1) ...[
        (Icons.info_outline, 'פרטים', () => showInfo(context, ids.single)),
        (Icons.copy, 'העתקה', () => copyPhoto(context, ids.single)),
        (Icons.open_in_new, 'פתיחה בגלריה', () => openPhoto(context, ids.single)),
        if (person) (Icons.auto_awesome_outlined, 'תמונות דומות', similar),
      ],
      if (album != null) (Icons.remove_circle_outline, 'הסרה מהאלבום', () => removeFromAlbum(context, album!, ids)),
    ]);
    return Material(
      color: const Color(0xff211b34),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!person && model.albums.isNotEmpty)
              ValueListenableBuilder(
                valueListenable: DragSelect.dragging,
                builder: (_, dragging, _) => !dragging
                    ? const SizedBox.shrink()
                    : SizedBox(
                        height: 48,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final name in model.albums.keys.toList().reversed.take(5))
                              PhotoDropZone(
                                onDrop: (id) {
                                  saveToAlbum(context, [...model.selected, if (!model.selected.contains(id)) id], name);
                                  model.endSelecting();
                                },
                                builder: (_, over) => Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  margin: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: over ? Colors.deepPurple : Colors.white12,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text('אל $name'),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            Row(
              children: [
                if (ids.isEmpty)
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('לבחירה מהירה לחצו וגררו על התמונות', textAlign: TextAlign.center),
                    ),
                  )
                else ...[
                  tool(Icons.delete_outline, 'מחיקה', 'מחיקה מהמכשיר', () => deletePhotos(context, ids)),
                  if (person) ...[
                    tool(Icons.drive_file_move_outline, 'העברה', 'העברה לאדם אחר', transfer!),
                    tool(Icons.person_remove_outlined, 'לא שייך', removeLabel!, remove!),
                  ],
                  tool(Icons.share_outlined, 'שיתוף', 'שיתוף', share, hold: shareOptions),
                  if (!person) ...[
                    if (ids.length == 2)
                      tool(Icons.compare, 'השוואה', 'השוואת תמונות', () => compare(context, ids))
                    else
                      tool(
                        favorite ? Icons.favorite : Icons.favorite_outline,
                        'מועדפים',
                        favorite ? 'הסרה מהמועדפים' : 'הוספה למועדפים',
                        favoriteTap,
                      ),
                    if (ids.length == 1)
                      tool(Icons.auto_awesome_outlined, 'דומות', 'חיפוש תמונות דומות', similar)
                    else
                      tool(Icons.photo_album_outlined, 'אלבום', 'הוספה לאלבום', save),
                  ],
                  tool(Icons.more_horiz, 'עוד', 'עוד פעולות', more),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    final m = model;
    final n = m.selected.length;
    final action = GridScope.of(context)?.action;
    final single = GridScope.of(context)?.single;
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
      title: InkWell(
        onTap: n == 0 ? null : () => openAlbum(context, 'התמונות שנבחרו', m.selected, preview: true),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(n == 0 ? 'בחר' : 'נבחרו ${count(n)}', style: const TextStyle(fontSize: 18)),
        ),
      ),
      actions: [
        if (single != null && n == 1)
          IconButton(
            tooltip: single.label,
            icon: Icon(single.icon),
            onPressed: () async {
              if (await single.run(context, m.selected.toList())) m.endSelecting();
            },
          ),
        if (action != null && single == null && n > 0)
          TextButton.icon(
            icon: Icon(action.icon, size: 18),
            label: Text(action.label),
            onPressed: () async {
              if (await action.run(context, m.selected.toList())) m.endSelecting();
            },
          ),
        if (n > 0 && m.people.people.isNotEmpty && single == null)
          IconButton(
            key: const ValueKey('assign-person'),
            tooltip: 'לשייך לאדם',
            icon: const Icon(Icons.how_to_reg_rounded),
            onPressed: () async {
              if (await assignPhotos(context, m.selected.toList())) m.endSelecting();
            },
          ),
        TextButton(
          onPressed: ids.isEmpty ? null : () => m.toggleGroup(ids),
          child: Text(ids.isNotEmpty && m.selected.containsAll(ids) ? 'בטל הכל' : 'בחר הכל'),
        ),
      ],
    );
  }
}
