import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about.dart';
import 'actions.dart';
import 'cleanup.dart';
import 'cleanup_logic.dart' show bytesText;
import 'documents.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
import 'viewer.dart';

String count(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() => setState(() {}));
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
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _submit(String v) {
    _debounce?.cancel();
    _focus.unfocus();
    model.remember(v);
    model.search(v).then((_) => _toTop());
  }

  void _changed(String v) {
    _debounce?.cancel();
    if (v.trim().isEmpty) {
      model.clear();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 900), () => model.search(v).then((_) => _toTop()));
  }

  void _clear() {
    _debounce?.cancel();
    _text.clear();
    model.clear();
    _toTop();
  }

  void _open(int index) => _openIds(List<int>.of(model.visible), index);

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _openIds(List<int> ids, int index) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => Viewer(ids: ids, index: index),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final m = model;
        if (m.pendingAction == 'memories' && m.memories.isNotEmpty) {
          m.pendingAction = null;
          final ids = List<int>.of(m.memories);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openIds(ids, 0);
          });
        }
        return PopScope(
          canPop: !m.selecting && m.mode == Mode.gallery,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (m.selecting) {
              m.endSelecting();
            } else {
              _clear();
            }
          },
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Expanded(
                    child: Listener(
                      onPointerDown: _pinchDown,
                      onPointerMove: _pinchMove,
                      onPointerUp: _pinchUp,
                      onPointerCancel: _pinchUp,
                      child: RefreshIndicator(
                        onRefresh: () async {
                          await m.loadGallery();
                          await m.rescan();
                        },
                        child: CustomScrollView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            if (m.selecting) _selectionBar(m) else const SliverToBoxAdapter(child: SizedBox(height: 8)),
                            ..._banners(m),
                            ..._grid(m),
                            const SliverToBoxAdapter(child: SizedBox(height: 16)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!m.selecting) _searchBar(m),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _searchBar(AppModel m) {
    final cs = Theme.of(context).colorScheme;
    final showRecent = m.recent.isNotEmpty && (_focus.hasFocus || m.mode == Mode.gallery);
    return Material(
      color: cs.surfaceContainer,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submit,
                      onChanged: _changed,
                      decoration: InputDecoration(
                        hintText: 'חפש… למשל פרלינים, ים בקיץ שעבר',
                        filled: true,
                        fillColor: cs.surfaceContainerHighest,
                        prefixIcon: m.searching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.4),
                                ),
                              )
                            : const Icon(Icons.search_rounded),
                        suffixIcon: _text.text.isEmpty && m.mode == Mode.gallery
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.arrow_back_rounded),
                                onPressed: _clear,
                                tooltip: 'חזרה לגלריה',
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.mic_none_rounded), tooltip: 'חיפוש קולי', onPressed: _voice),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (v) {
                      switch (v) {
                        case 'select':
                          m.startSelecting();
                        case 'scan':
                          m.rescan();
                        case 'cleanup':
                          _push(const CleanupPage());
                        case 'docs':
                          _push(const DocumentsPage());
                        case 'memories':
                          m.setMemoriesReminder(!m.memoriesReminder);
                        case 'dark':
                          m.setTheme(ThemeMode.dark);
                        case 'light':
                          m.setTheme(ThemeMode.light);
                        case 'system':
                          m.setTheme(ThemeMode.system);
                        case 'about':
                          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'select',
                        child: ListTile(leading: Icon(Icons.checklist_rounded), title: Text('בחירת כמה תמונות')),
                      ),
                      const PopupMenuItem(
                        value: 'scan',
                        child: ListTile(leading: Icon(Icons.sync_rounded), title: Text('חפש תמונות חדשות')),
                      ),
                      const PopupMenuItem(
                        value: 'cleanup',
                        child: ListTile(leading: Icon(Icons.cleaning_services_outlined), title: Text('ניקוי הגלריה')),
                      ),
                      const PopupMenuItem(
                        value: 'docs',
                        child: ListTile(leading: Icon(Icons.receipt_long_outlined), title: Text('מסמכים וקבלות')),
                      ),
                      CheckedPopupMenuItem(
                        value: 'memories',
                        checked: m.memoriesReminder,
                        child: const Text('תזכורת "ביום הזה" בבוקר'),
                      ),
                      const PopupMenuDivider(),
                      CheckedPopupMenuItem(
                        value: 'dark',
                        checked: m.themeMode == ThemeMode.dark,
                        child: const Text('מצב כהה'),
                      ),
                      CheckedPopupMenuItem(
                        value: 'light',
                        checked: m.themeMode == ThemeMode.light,
                        child: const Text('מצב בהיר'),
                      ),
                      CheckedPopupMenuItem(
                        value: 'system',
                        checked: m.themeMode == ThemeMode.system,
                        child: const Text('לפי הטלפון'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'about',
                        child: ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('אודות')),
                      ),
                    ],
                  ),
                ],
              ),
              if (showRecent)
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(top: 6, right: 4, left: 4),
                    itemCount: m.recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => ActionChip(
                      avatar: const Icon(Icons.history_rounded, size: 16),
                      label: Text(m.recent[i]),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _text.text = m.recent[i];
                        _submit(m.recent[i]);
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _voice() async {
    _debounce?.cancel();
    final heard = await Native.listen();
    if (!mounted) return;
    if (heard == null) {
      toast(context, 'לא נמצא בטלפון זיהוי דיבור. אפשר להפעיל אותו בהגדרות של Google.');
      return;
    }
    if (heard.trim().isEmpty) return;
    _text.text = heard.trim();
    _submit(heard);
  }

  // Pinch on the grid: two fingers apart for bigger photos, together for smaller.
  final _pointers = <int, Offset>{};
  double? _pinchStart;

  double _spread() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  void _pinchDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    _pinchStart = _pointers.length == 2 ? _spread() : null;
  }

  void _pinchMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _pinchStart;
    if (_pointers.length != 2 || start == null || start < 1) return;
    final ratio = _spread() / start;
    final cols = _columns();
    if (ratio > 1.3 && cols > 2) {
      model.setColumns(cols - 1);
      _pinchStart = _spread();
      HapticFeedback.selectionClick();
    } else if (ratio < 0.77 && cols < 8) {
      model.setColumns(cols + 1);
      _pinchStart = _spread();
      HapticFeedback.selectionClick();
    }
  }

  void _pinchUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    _pinchStart = _pointers.length == 2 ? _spread() : null;
  }

  int _columns() {
    final width = MediaQuery.sizeOf(context).width;
    return model.columns ?? (width / 130).floor().clamp(3, 8);
  }

  Widget _selectionBar(AppModel m) {
    final n = m.selected.length;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 64,
      leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: m.endSelecting, tooltip: 'סיום'),
      title: Text(n == 0 ? 'בחר תמונות' : 'נבחרו ${count(n)}'),
      actions: [
        IconButton(
          icon: const Icon(Icons.select_all_rounded),
          tooltip: 'בחר הכל',
          onPressed: () {
            final ids = m.visible.take(100);
            for (final id in ids) {
              if (!m.selected.contains(id)) m.toggle(id);
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.copy_rounded),
          tooltip: 'העתק',
          onPressed: n == 1 ? () => copyPhoto(context, m.selected.first, offerMore: false) : null,
        ),
        IconButton(
          icon: const Icon(Icons.share_outlined),
          tooltip: 'שתף',
          onPressed: n == 0
              ? null
              : () {
                  if (n > 100) toast(context, 'אפשר לשתף עד 100 תמונות בכל פעם');
                  sharePhotos(context, m.selected.take(100).toList());
                },
        ),
      ],
    );
  }

  List<Widget> _banners(AppModel m) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final out = <Widget>[];
    Widget card(Widget child) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Card.filled(
          color: cs.surfaceContainer,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    );

    if (m.access == 'none') {
      out.add(
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('צריך גישה לתמונות', style: t.titleMedium),
              const SizedBox(height: 6),
              const Text(
                'האפליקציה סורקת את הגלריה בטלפון עצמו כדי שתוכל לחפש בעברית. '
                'שום תמונה לא יוצאת מהטלפון, ושום תמונה לא נמחקת בלי שתבחר ותאשר.',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: m.requestAccess,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('אפשר גישה לתמונות'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(onPressed: Native.openSettings, child: const Text('הגדרות')),
                ],
              ),
            ],
          ),
        ),
      );
      return out;
    }
    if (m.access == 'partial') {
      out.add(
        card(
          Row(
            children: [
              const Icon(Icons.lock_outline_rounded),
              const SizedBox(width: 12),
              const Expanded(child: Text('יש גישה רק לחלק מהתמונות, אז החיפוש רואה רק אותן.')),
              TextButton(onPressed: m.requestAccess, child: const Text('אפשר הכל')),
            ],
          ),
        ),
      );
    }

    final s = m.scan;
    if (s.running) {
      final left = s.total - s.done;
      out.add(
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.total == 0 ? 'מתכונן לסריקה…' : 'סורק את הגלריה · ${count(s.done)} מתוך ${count(s.total)}',
                      style: t.titleSmall,
                    ),
                  ),
                  TextButton(onPressed: m.stopScan, child: const Text('עצור')),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: s.fraction, minHeight: 6),
              ),
              const SizedBox(height: 8),
              Text(
                left > 0 ? 'אפשר כבר לחפש בתמונות שנסרקו. הסריקה ממשיכה גם ברקע.' : 'כמעט סיימתי…',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    } else if (s.error != null) {
      out.add(
        card(
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: cs.error),
              const SizedBox(width: 12),
              Expanded(child: Text('הסריקה נעצרה: ${s.error}')),
              TextButton(onPressed: m.rescan, child: const Text('נסה שוב')),
            ],
          ),
        ),
      );
    } else if (s.total > 0 && s.done < s.total && m.mode == Mode.gallery) {
      out.add(
        card(
          Row(
            children: [
              const Icon(Icons.pause_circle_outline_rounded),
              const SizedBox(width: 12),
              Expanded(child: Text('נסרקו ${count(s.done)} מתוך ${count(s.total)} תמונות.')),
              TextButton(onPressed: m.rescan, child: const Text('המשך')),
            ],
          ),
        ),
      );
    }

    if (m.message != null) {
      out.add(
        card(
          Row(
            children: [
              Icon(Icons.info_outline_rounded, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(m.message!)),
              if (m.needLocation)
                TextButton(
                  onPressed: () async {
                    await m.requestLocation();
                    if (!m.needLocation && m.query.isNotEmpty) await m.search(m.query);
                  },
                  child: const Text('אפשר'),
                ),
            ],
          ),
        ),
      );
    }

    if (m.mode == Mode.gallery && !m.selecting) {
      out.add(
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: Text(m.freedBytes > 0 ? 'ניקוי הגלריה · פינית ${bytesText(m.freedBytes)}' : 'ניקוי הגלריה'),
                  onPressed: () => _push(const CleanupPage()),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('מסמכים וקבלות'),
                  onPressed: () => _push(const DocumentsPage()),
                ),
              ],
            ),
          ),
        ),
      );
      if (m.memories.isNotEmpty) out.add(_memories(m));
    }

    if (m.mode == Mode.search && (m.searchedFor.isNotEmpty || m.filterLabel.isNotEmpty)) {
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  m.searchedFor.isEmpty
                      ? '${count(m.results.length)} תמונות'
                      : m.strong > 0
                      ? '${count(m.strong)} התאמות טובות'
                      : 'אין התאמה חזקה, אלה הכי קרובות',
                  style: t.titleSmall,
                ),
                if (m.searchedFor.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.translate_rounded, size: 16),
                    label: Text(m.searchedFor, textDirection: TextDirection.ltr),
                    visualDensity: VisualDensity.compact,
                  ),
                if (m.filterLabel.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.event_outlined, size: 16),
                    label: Text(m.filterLabel),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (m.mode == Mode.similar && m.similarTo != null) {
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(width: 44, height: 44, child: PhotoThumb(m.similarTo!)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('תמונות דומות', style: t.titleMedium)),
                TextButton(onPressed: _clear, child: const Text('חזרה לגלריה')),
              ],
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _memories(AppModel m) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final ids = m.memories;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Card.filled(
          color: cs.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.history_rounded, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text('ביום הזה בשנים קודמות', style: t.titleMedium)),
                    Text('${count(ids.length)} תמונות', style: t.bodySmall),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: ids.length.clamp(0, 20),
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => GestureDetector(
                      onTap: () => _openIds(List<int>.of(ids), i),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(width: 96, child: PhotoThumb(ids[i])),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _grid(AppModel m) {
    final t = Theme.of(context).textTheme;
    final ids = m.visible;
    if (m.access == 'none') return const [];
    if (ids.isEmpty) {
      final text = !m.galleryLoaded
          ? null
          : m.mode == Mode.gallery
          ? 'לא נמצאו תמונות בטלפון'
          : null;
      if (text == null) return const [];
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: Text(text, style: t.bodyLarge)),
        ),
      ];
    }
    final columns = _columns();
    SliverGrid grid(int from, int to) => SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, i) => _tile(m, ids, from + i),
        childCount: to - from,
        addAutomaticKeepAlives: false,
      ),
    );
    Widget padded(Widget s) => SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 3), sliver: s);

    final split = m.mode == Mode.gallery ? 0 : m.strong;
    if (split <= 0 || split >= ids.length) return [padded(grid(0, ids.length))];
    return [
      padded(grid(0, split)),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text('קרובות פחות', style: t.titleSmall),
        ),
      ),
      padded(grid(split, ids.length)),
    ];
  }

  Widget _tile(AppModel m, List<int> ids, int i) {
    final id = ids[i];
    final cs = Theme.of(context).colorScheme;
    final selected = m.selected.contains(id);
    return GestureDetector(
      onTap: () => m.selecting ? m.toggle(id) : _open(i),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        if (m.selecting) {
          m.toggle(id);
        } else {
          copyPhoto(context, id);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 14 : 4),
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 120),
              padding: EdgeInsets.all(selected ? 8 : 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(selected ? 10 : 0),
                child: Hero(tag: 'photo-$id', child: PhotoThumb(id)),
              ),
            ),
          ),
          if (m.selecting)
            PositionedDirectional(
              top: 6,
              start: 6,
              child: Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: selected ? cs.primary : Colors.white,
                shadows: const [Shadow(blurRadius: 4)],
              ),
            ),
        ],
      ),
    );
  }
}
