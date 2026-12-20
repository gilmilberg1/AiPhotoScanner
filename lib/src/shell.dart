// The app's frame: four places at the bottom (photos, search, people,
// cleanup), like the photo apps people already know.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'cleanup_hub.dart';
import 'format.dart';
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
            body: IndexedStack(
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
            // The keyboard covers the tabs instead of pushing them up.
            bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
                ? null
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: m.selecting ? const _SelectionActions() : _nav(),
                  ),
          ),
        );
      },
    );
  }

  Widget _nav() => NavigationBar(
    key: const ValueKey('nav'),
    selectedIndex: tab,
    onDestinationSelected: go,
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.photo_library_outlined),
        selectedIcon: Icon(Icons.photo_library_rounded),
        label: 'תמונות',
      ),
      NavigationDestination(icon: Icon(Icons.search_rounded), label: 'חיפוש'),
      NavigationDestination(icon: Icon(Icons.face_outlined), selectedIcon: Icon(Icons.face_rounded), label: 'אנשים'),
      NavigationDestination(
        icon: Icon(Icons.auto_awesome_outlined),
        selectedIcon: Icon(Icons.auto_awesome_rounded),
        label: 'ניקוי',
      ),
    ],
  );
}

/// Share and delete for the selected photos, where the tabs usually are.
class _SelectionActions extends StatelessWidget {
  const _SelectionActions();

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: model, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final m = model;
    final n = m.selected.length;
    final cs = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, VoidCallback? onTap, {bool danger = false}) => Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: onTap == null ? cs.onSurface.withValues(alpha: 0.38) : (danger ? cs.error : cs.onSurface),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: onTap == null ? cs.onSurface.withValues(alpha: 0.38) : (danger ? cs.error : cs.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Material(
      key: const ValueKey('selection'),
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            action(
              Icons.share_outlined,
              'שתף',
              n == 0
                  ? null
                  : () {
                      if (n > 100) toast(context, 'אפשר לשתף עד 100 תמונות בכל פעם');
                      sharePhotos(context, m.selected.take(100).toList());
                    },
            ),
            action(
              Icons.delete_outline_rounded,
              n == 0 ? 'מחק' : 'מחק ${count(n)}',
              n == 0
                  ? null
                  : () async {
                      final gone = await deletePhotos(context, m.selected.toList());
                      if (gone.isNotEmpty) m.endSelecting();
                    },
              danger: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// The top bar while choosing photos: how many, select all, done.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    final m = model;
    final n = m.selected.length;
    return SliverAppBar(
      pinned: true,
      leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: m.endSelecting, tooltip: 'סיום'),
      title: Text(n == 0 ? 'בחר תמונות' : 'נבחרו ${count(n)}'),
      actions: [
        TextButton(
          onPressed: () {
            for (final id in ids.take(200)) {
              if (!m.selected.contains(id)) m.toggle(id);
            }
          },
          child: const Text('בחר הכל'),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}
