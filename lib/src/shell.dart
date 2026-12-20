// The app's frame: four places at the bottom (photos, search, people,
// cleanup), like the photo apps people already know.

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

/// The bottom bar: a solid curved panel of dark glass. The open place is a
/// small glowing bubble raised a little above it, with its name under it.
/// From the right: photos, search, people, cleanup.
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({super.key, required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  static const height = 80.0;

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
      child: Stack(
        children: [
          const Positioned.fill(
            top: 14,
            child: RepaintBoundary(child: CustomPaint(painter: _BarPainter())),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: _NavItem(
                        seed: i,
                        active: i == index,
                        icon: items[i].$1,
                        label: items[i].$2,
                        onTap: () => onTap(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final top = Path()
      ..moveTo(0, 20)
      ..quadraticBezierTo(w / 2, -8, w, 20);
    final body = Path.from(top)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    final r = Offset.zero & size;
    canvas.drawPath(
      body,
      Paint()
        ..color = Aurora.violet.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 14),
    );
    canvas.drawPath(body, Paint()..color = const Color(0xFF14111E));
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x26CDBDFF), Color(0x08CDBDFF)],
        ).createShader(r),
    );
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Aurora.violet.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(
      top,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          colors: [
            Aurora.lilac.withValues(alpha: 0.15),
            Aurora.lilac.withValues(alpha: 0.85),
            Aurora.lilac.withValues(alpha: 0.15),
          ],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) => false;
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.seed,
    required this.active,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final int seed;
  final bool active;
  final Widget Function(Color, double) icon;
  final String label;
  final VoidCallback onTap;

  static const _blob = 46.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: active ? 1 : 0),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          builder: (context, a, _) {
            final c = Color.lerp(Aurora.muted, Colors.white, a)!;
            return SizedBox(
              height: GlassNavBar.height,
              child: Stack(
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                children: [
                  if (a > 0.02)
                    Positioned(
                      top: 4 + (1 - a) * 14,
                      child: Opacity(
                        opacity: a,
                        child: SizedBox.square(
                          dimension: _blob,
                          child: Glass(
                            shape: BlobShape.round(seed + 3),
                            glow: 0.55,
                            tint: Aurora.lilac,
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment(-0.3, -0.4),
                                  radius: 0.95,
                                  colors: [Color(0xCCB9A2FF), Color(0x998E6BFF), Color(0x665B3FD6)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(top: 4 + _blob / 2 - 12 + (1 - a) * 12, child: icon(c, 24)),
                  Positioned(
                    top: 56,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Heebo',
                        fontSize: 12.5,
                        fontWeight: a > 0.5 ? FontWeight.w800 : FontWeight.w500,
                        color: c,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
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
