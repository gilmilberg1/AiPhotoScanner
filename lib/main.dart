import 'dart:async';

import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'src/actions.dart';
import 'src/engine/api.dart';

const appVersion = '0.2.1';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;
  LicenseRegistry.addLicense(() async* {
    for (final name in ['CLIP', 'PicQuery']) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/$name-LICENSE'));
    }
  });
  runApp(const PhotoSearch());
}

const _seed = Color(0xff00796b);

ThemeData _theme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: _seed, brightness: b);
  final dark = b == Brightness.dark;
  final background = dark ? const Color(0xff0f1413) : scheme.surface;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    searchBarTheme: SearchBarThemeData(
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

class PhotoSearch extends StatefulWidget {
  const PhotoSearch({super.key});
  @override
  State<PhotoSearch> createState() => _PhotoSearchState();
}

class _PhotoSearchState extends State<PhotoSearch> {
  ThemeMode mode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _loadMode();
  }

  Future<void> _loadMode() async {
    try {
      final v = await bridge.invokeMethod<String>('pref', {'key': 'theme'});
      if (!mounted || v == null) return;
      setState(() => mode = ThemeMode.values.byName(v));
    } catch (_) {}
  }

  void setMode(ThemeMode m) {
    setState(() => mode = m);
    bridge
        .invokeMethod('pref', {'key': 'theme', 'value': m.name})
        .catchError((_) => null);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PhotoSearch',
    debugShowCheckedModeBanner: false,
    locale: const Locale('he'),
    supportedLocales: const [Locale('he')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: mode,
    home: Home(mode: mode, onMode: setMode),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, this.mode = ThemeMode.system, this.onMode});
  final ThemeMode mode;
  final ValueChanged<ThemeMode>? onMode;
  @override
  State<Home> createState() => _HomeState();
}

const _suggestions = [
  'פרלינים',
  'שוקולד',
  'מארז מתנה',
  'עוגה',
  'קבלות',
  'צילומי מסך',
  'ים',
  'פרחים',
];

class _HomeState extends State<Home> {
  final query = TextEditingController();
  final scroll = ScrollController();
  final focus = FocusNode();

  // Source and permissions.
  String? folder;
  bool gallery = false, partial = false;
  bool busy = false;

  // Scanning.
  Scan? scan;
  ScanProgress? progress;
  String status = '';
  bool pending = false;

  // Translation model.
  bool ready = false, downloading = false;

  // Home grid and search results.
  List<String> recent = [];
  SearchResult? result;
  String asked = '';
  bool searching = false;
  int shown = 0;
  String message = '';
  int revision = 0;

  // Choosing several photos to share at once.
  bool selecting = false;
  final selected = <String>{};

  bool get scanning => scan != null;

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    scroll.addListener(_more);
    init();
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  void source(List data) {
    folder = data[0];
    gallery = data[3];
    partial = data[4];
  }

  Future<void> init() async {
    var start = false;
    await guard(() async {
      final approved = await bridge.invokeMethod('gallery', true) == true;
      final info = await bridge.invokeListMethod('info');
      if (info != null) {
        source(info);
        status = info[1];
        pending = info[2];
        start = approved || partial;
      }
    });
    try {
      ready = await local<bool>('ready');
    } catch (_) {
      ready = false;
    }
    refresh();
    if (folder != null) {
      await loadRecent();
      if (start) unawaited(index());
    }
  }

  Future<void> loadRecent() async {
    try {
      recent = (await local<List>('recent')).cast<String>();
    } catch (_) {
      recent = [];
    }
    refresh();
  }

  void handle(Object e) {
    final code = e is PlatformException ? e.code : '';
    if (code == 'permission') {
      folder = null;
      recent = [];
      result = null;
      status = 'הגישה לתמונות נשללה. אשרו גישה או בחרו תיקייה.';
    } else if (code == 'local') {
      message = 'בחרו תיקייה באחסון המקומי של המכשיר.';
    } else if (code == 'model') {
      ready = false;
      message = 'כדי לחפש את המילים האלה צריך את מודל התרגום של Google. אפשר להוריד אותו כאן, או לחפש באנגלית.';
    } else {
      message = 'הפעולה נכשלה. בדקו את הגישה לתמונות ואת המקום הפנוי ונסו שוב.';
    }
  }

  Future<void> guard(Future<void> Function() task) async {
    if (busy) return;
    busy = true;
    message = '';
    refresh();
    try {
      await task();
    } catch (e) {
      handle(e);
    } finally {
      busy = false;
      refresh();
    }
  }

  /// Scans in the background. Searching keeps working meanwhile.
  Future<void> index() async {
    if (scanning) return;
    final current = scan = Scan();
    pending = true;
    progress = null;
    status = 'סופרים תמונות…';
    refresh();
    var lastRecent = 0;
    try {
      await current.run((text) => status = text, (p) {
        progress = p;
        // Let new photos appear on the home grid now and then.
        if (p.done - lastRecent >= 400 && result == null) {
          lastRecent = p.done;
          unawaited(loadRecent());
        }
        refresh();
      });
      pending = current.stopped;
    } catch (e) {
      status = 'הסריקה נקטעה';
      handle(e);
    } finally {
      if (identical(scan, current)) scan = null;
      refresh();
    }
    if (folder != null) await loadRecent();
  }

  void stopScan() {
    scan?.cancel();
    status = 'עוצרים…';
    refresh();
  }

  Future<void> openGallery() => guard(() async {
    if (await bridge.invokeMethod('gallery', false) != true) {
      message = 'לא ניתנה גישה. אפשר לאשר בהגדרות האפליקציה או לבחור תיקייה.';
      return;
    }
    await _switched();
  });

  Future<void> choose() => guard(() async {
    if (await bridge.invokeMethod('pick') != true) return;
    await _switched();
  });

  Future<void> _switched() async {
    scan?.cancel();
    scan = null;
    clearSearch();
    revision++;
    source(await local<List>('info'));
    recent = [];
    unawaited(index());
  }

  Future<void> download() async {
    downloading = true;
    message = '';
    refresh();
    try {
      ready = await local<bool>('download');
      if (ready && query.text.trim().isNotEmpty) unawaited(find());
    } catch (_) {
      message = 'ההורדה נכשלה. בדקו את החיבור ונסו שוב. אפשר לחפש באנגלית.';
    } finally {
      downloading = false;
      refresh();
    }
  }

  void clearSearch() {
    result = null;
    asked = '';
    shown = 0;
    message = '';
  }

  Future<void> find([String? text]) async {
    if (text != null) query.text = text;
    final q = query.text.trim();
    focus.unfocus();
    if (q.isEmpty) {
      clearSearch();
      refresh();
      return;
    }
    if (searching) return;
    searching = true;
    message = '';
    asked = q;
    refresh();
    try {
      final r = await searchLocal(q);
      if (asked != q) return;
      result = r;
      shown = r.uris.length.clamp(0, 60);
      revision++;
      if (r.uris.isEmpty) {
        message = scanning
            ? 'עוד אין תמונות סרוקות. החיפוש יעבוד ברגע שהסריקה תתקדם.'
            : 'אין עדיין תמונות סרוקות.';
      }
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      result = null;
      handle(e);
    } finally {
      searching = false;
      refresh();
    }
  }

  void _more() {
    final r = result;
    if (r == null || !scroll.hasClients || shown >= r.uris.length) return;
    if (scroll.position.extentAfter < 900) {
      setState(() => shown = (shown + 60).clamp(0, r.uris.length));
    }
  }

  /// Shows the photos that look like [uri].
  Future<void> similar(String uri) async {
    if (searching) return;
    final key = '\u0000similar:$uri';
    query.clear();
    focus.unfocus();
    endSelect();
    searching = true;
    message = '';
    asked = key;
    refresh();
    try {
      final r = await similarLocal(uri);
      if (asked != key) return;
      result = r;
      shown = r.uris.length.clamp(0, 60);
      revision++;
      if (r.uris.isEmpty) message = 'אין עדיין תמונות סרוקות להשוואה.';
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      result = null;
      handle(e);
    } finally {
      searching = false;
      refresh();
    }
  }

  void startSelect([String? uri]) {
    setState(() {
      selecting = true;
      if (uri != null) selected.add(uri);
    });
  }

  void endSelect() {
    if (!selecting && selected.isEmpty) return;
    selecting = false;
    selected.clear();
    refresh();
  }

  void toggle(String uri) {
    setState(() {
      if (!selected.remove(uri)) selected.add(uri);
    });
  }

  void actions(String uri) => showPhotoActions(
    context,
    uri,
    onSimilar: () => similar(uri),
    onSelect: () => startSelect(uri),
  );

  void openViewer(List<String> uris, int index) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => Viewer(
          uris: uris,
          index: index,
          revision: revision,
          onSimilar: similar,
        ),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  void about() => showAboutDialog(
    context: context,
    applicationName: 'PhotoSearch',
    applicationVersion: appVersion,
    applicationIcon: Icon(
      Icons.image_search_rounded,
      size: 40,
      color: Theme.of(context).colorScheme.primary,
    ),
    children: const [
      Text(
        'החיפוש והתרגום מתבצעים במכשיר. התמונות והחיפושים נשארים בטלפון. Google ML Kit עשוי לפנות לרשת לעדכונים ולשלוח מדדי שימוש וביצועים. מבוסס על PicQuery ועל OpenAI CLIP. תרגום באמצעות Google Translate.',
      ),
    ],
  );

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) endSelect();
      },
      child: Scaffold(
        bottomNavigationBar: selecting ? _selectionBar(scheme) : null,
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              _appBar(scheme),
              if (folder == null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _welcome(scheme),
                )
              else ...[
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _Pinned(
                    height: 72,
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: _searchBar(scheme),
                  ),
                ),
                SliverToBoxAdapter(child: _panels(scheme)),
                ..._content(scheme),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionBar(ColorScheme scheme) => BottomAppBar(
    height: 68,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        IconButton(
          tooltip: 'ביטול הבחירה',
          icon: const Icon(Icons.close_rounded),
          onPressed: endSelect,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            selected.isEmpty
                ? 'הקישו על תמונות כדי לבחור'
                : '${formatCount(selected.length)} נבחרו',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        FilledButton.icon(
          onPressed: selected.isEmpty
              ? null
              : () => sharePhotos(context, selected.toList()),
          icon: const Icon(Icons.share_outlined),
          label: const Text('שיתוף'),
        ),
      ],
    ),
  );

  Widget _appBar(ColorScheme scheme) => SliverAppBar(
    floating: true,
    snap: true,
    titleSpacing: 18,
    title: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.image_search_rounded,
            size: 20,
            color: scheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(width: 10),
        const Text(
          'PhotoSearch',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 21),
        ),
      ],
    ),
    actions: [
      if (folder != null &&
          !selecting &&
          (result?.uris.isNotEmpty ?? recent.isNotEmpty))
        IconButton(
          tooltip: 'בחירת תמונות',
          icon: const Icon(Icons.checklist_rounded),
          onPressed: () => startSelect(),
        ),
      PopupMenuButton<String>(
        tooltip: 'עוד',
        icon: const Icon(Icons.more_vert),
        onSelected: (v) {
          switch (v) {
            case 'scan':
              unawaited(index());
            case 'folder':
              choose();
            case 'gallery':
              openGallery();
            case 'settings':
              bridge.invokeMethod('settings');
            case 'system':
              widget.onMode?.call(ThemeMode.system);
            case 'light':
              widget.onMode?.call(ThemeMode.light);
            case 'dark':
              widget.onMode?.call(ThemeMode.dark);
            case 'about':
              about();
          }
        },
        itemBuilder: (_) => [
          if (folder != null && !scanning)
            const PopupMenuItem(
              value: 'scan',
              child: ListTile(
                leading: Icon(Icons.sync),
                title: Text('עדכון תמונות'),
              ),
            ),
          if (!gallery || partial)
            PopupMenuItem(
              value: 'gallery',
              child: ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(partial ? 'שינוי בחירת התמונות' : 'כל התמונות'),
              ),
            ),
          const PopupMenuItem(
            value: 'folder',
            child: ListTile(
              leading: Icon(Icons.folder_open_outlined),
              title: Text('בחירת תיקייה'),
            ),
          ),
          const PopupMenuItem(
            value: 'settings',
            child: ListTile(
              leading: Icon(Icons.admin_panel_settings_outlined),
              title: Text('הרשאות'),
            ),
          ),
          const PopupMenuDivider(),
          for (final (m, label) in [
            ('system', 'עיצוב לפי המערכת'),
            ('light', 'מצב בהיר'),
            ('dark', 'מצב כהה'),
          ])
            CheckedPopupMenuItem(
              value: m,
              checked: widget.mode.name == m,
              child: Text(label),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'about',
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('מידע ופרטיות'),
            ),
          ),
        ],
      ),
      const SizedBox(width: 4),
    ],
  );

  Widget _welcome(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(28, 24, 28, 40),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(32),
            ),
            child: Icon(
              Icons.image_search_rounded,
              size: 56,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          'חיפוש לפי מה שרואים',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          'כתבו "פרלינים" או "חוף ים" ותמצאו את התמונות, בלי תגיות ובלי אינטרנט. התמונות נשארות בטלפון ולא משתנות.',
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
        ),
        if (status.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            status,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.error),
          ),
        ],
        if (message.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(message, textAlign: TextAlign.center),
        ],
        const SizedBox(height: 28),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: busy ? null : openGallery,
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('גישה לתמונות'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
          onPressed: busy ? null : choose,
          icon: const Icon(Icons.folder_open_outlined),
          label: const Text('בחר תיקייה'),
        ),
        TextButton(
          onPressed: busy ? null : () => bridge.invokeMethod('settings'),
          child: const Text('הגדרות הרשאה'),
        ),
      ],
    ),
  );

  Widget _searchBar(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
    child: SearchBar(
      controller: query,
      focusNode: focus,
      hintText: 'חפשו בתמונות, למשל פרלינים',
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => find(),
      onChanged: (v) {
        if (v.isEmpty && result != null) clearSearch();
        refresh();
      },
      leading: searching
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          : const Icon(Icons.search),
      trailing: [
        if (query.text.isNotEmpty)
          IconButton(
            tooltip: 'ניקוי',
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              query.clear();
              clearSearch();
              refresh();
            },
          ),
      ],
    ),
  );

  Widget _panels(ColorScheme scheme) {
    final children = <Widget>[];
    if (scanning || pending || progress != null) {
      children.add(_scanCard(scheme));
    }
    if (!ready) children.add(_translateCard(scheme));
    if (message.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: Text(
            message,
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
          ),
        ),
      );
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: Column(children: children),
    );
  }

  Widget _scanCard(ColorScheme scheme) {
    final p = progress;
    final done = !scanning && !pending;
    return Card(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      elevation: 0,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  done
                      ? Icons.check_circle_outline
                      : scanning
                      ? Icons.auto_awesome
                      : Icons.pause_circle_outline,
                  size: 20,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        done
                            ? 'הסריקה הסתיימה'
                            : scanning
                            ? 'סורקים את התמונות'
                            : 'הסריקה בהפסקה',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        status,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (scanning)
                  TextButton(onPressed: stopScan, child: const Text('השהיה'))
                else if (pending)
                  TextButton(
                    onPressed: () => unawaited(index()),
                    child: const Text('המשך סריקה'),
                  )
                else
                  IconButton(
                    tooltip: 'סגירה',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() => progress = null),
                  ),
              ],
            ),
            if (scanning || pending) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: p?.fraction ?? 0),
                    duration: const Duration(milliseconds: 300),
                    builder: (_, v, _) => LinearProgressIndicator(
                      value: p == null && scanning ? null : v,
                      minHeight: 7,
                    ),
                  ),
                ),
              ),
              if (scanning) ...[
                const SizedBox(height: 8),
                Text(
                  'אפשר כבר לחפש בתמונות שנסרקו',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _translateCard(ColorScheme scheme) => Card(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
    elevation: 0,
    color: scheme.secondaryContainer.withValues(alpha: 0.55),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Icon(Icons.translate, size: 20, color: scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              downloading ? 'מורידים את מודל התרגום…' : 'מילים נפוצות עובדות כבר עכשיו. לשאר העברית צריך פעם אחת את מודל התרגום של Google.',
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (downloading)
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          else
            FilledButton.tonal(
              onPressed: download,
              child: const Text('הורדת מודל לעברית'),
            ),
        ],
      ),
    ),
  );

  List<Widget> _content(ColorScheme scheme) {
    final r = result;
    if (r == null) {
      return [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 50,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: _suggestions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ActionChip(
                label: Text(_suggestions[i]),
                onPressed: () => find(_suggestions[i]),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _sectionTitle(
            scheme,
            recent.isEmpty
                ? (scanning ? 'התמונות יופיעו כאן תוך כדי הסריקה' : '')
                : 'כל התמונות',
            recent.isEmpty ? null : formatCount(recent.length),
          ),
        ),
        _grid(recent, recent.length),
      ];
    }
    final good = r.good.clamp(0, shown);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (r.source != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: PhotoTile(r.source!, key: ValueKey(r.source)),
                  ),
                ),
              Text(
                r.uris.isEmpty
                    ? 'אין תוצאות'
                    : r.source != null
                    ? (r.good > 0
                          ? '${formatCount(r.good)} תמונות דומות'
                          : 'התמונות הכי דומות')
                    : r.good > 0
                    ? '${formatCount(r.good)} התאמות טובות'
                    : 'התמונות הכי קרובות',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (r.source == null)
                Tooltip(
                  message: 'הטקסט שהתמונות הושוו אליו',
                  child: Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.translate, size: 16),
                    label: Text(
                      r.english,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (scanning)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text(
              'החיפוש כולל ${formatCount(r.uris.length)} תמונות שנסרקו עד עכשיו',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      _grid(r.uris, good),
      if (shown > good) ...[
        SliverToBoxAdapter(
          child: _sectionTitle(scheme, 'עוד תמונות, פחות דומות', null),
        ),
        _grid(r.uris, shown, from: good),
      ],
    ];
  }

  Widget _sectionTitle(ColorScheme scheme, String text, String? trailing) =>
      text.isEmpty
      ? const SizedBox(height: 8)
      : Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: Row(
            children: [
              Text(
                text,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (trailing != null)
                Text(
                  trailing,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
            ],
          ),
        );

  Widget _grid(List<String> uris, int end, {int from = 0}) {
    final count = (end.clamp(0, uris.length) - from).clamp(0, uris.length);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 140,
          crossAxisSpacing: 3,
          mainAxisSpacing: 3,
        ),
        itemCount: count,
        itemBuilder: (_, i) {
          final index = from + i;
          final uri = uris[index];
          final chosen = selected.contains(uri);
          return GestureDetector(
            onTap: () => selecting ? toggle(uri) : openViewer(uris, index),
            onLongPress: () => selecting
                ? toggle(uri)
                : copyPhoto(context, uri, more: () => actions(uri)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedPadding(
                  duration: const Duration(milliseconds: 140),
                  padding: EdgeInsets.all(chosen ? 8 : 0),
                  child: Hero(
                    tag: 'photo:$revision:$uri',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: PhotoTile(uri, key: ValueKey('$revision:$uri')),
                    ),
                  ),
                ),
                if (selecting)
                  PositionedDirectional(
                    top: 4,
                    start: 4,
                    child: Icon(
                      chosen
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 24,
                      color: chosen
                          ? Theme.of(context).colorScheme.primary
                          : Colors.white,
                      shadows: const [
                        Shadow(color: Colors.black54, blurRadius: 4),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Pinned extends SliverPersistentHeaderDelegate {
  _Pinned({required this.height, required this.child, required this.color});
  final double height;
  final Widget child;
  final Color color;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrink, bool overlaps) =>
      ColoredBox(color: color, child: child);
  @override
  bool shouldRebuild(_Pinned old) => true;
}

// ------------------------------------------------------------- thumbnails

/// Small in-memory cache of thumbnail bytes, so scrolling back is instant.
class ThumbCache {
  static final _items = <String, Uint8List>{};
  static final _loading = <String, Future<Uint8List>>{};
  static const _limit = 600;

  static Uint8List? peek(String key) {
    final v = _items.remove(key);
    if (v != null) _items[key] = v;
    return v;
  }

  static Future<Uint8List> load(String uri, int size) {
    final key = '$size:$uri';
    final hit = peek(key);
    if (hit != null) return Future.value(hit);
    return _loading[key] ??=
        local<Uint8List>('preview', {'uri': uri, 'size': size})
            .then((v) {
              // Full-size images are large, so only thumbnails are kept.
              if (size > 512) return v;
              _items[key] = v;
              while (_items.length > _limit) {
                _items.remove(_items.keys.first);
              }
              return v;
            })
            .whenComplete(() => _loading.remove(key));
  }
}

class PhotoTile extends StatefulWidget {
  const PhotoTile(this.uri, {super.key, this.size = 256});
  final String uri;
  final int size;
  @override
  State<PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends State<PhotoTile> {
  Uint8List? data;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    data = ThumbCache.peek('${widget.size}:${widget.uri}');
    if (data == null) {
      ThumbCache.load(widget.uri, widget.size).then(
        (v) {
          if (mounted) setState(() => data = v);
        },
        onError: (_) {
          if (mounted) setState(() => failed = true);
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (failed) {
      return ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(Icons.broken_image_outlined, color: scheme.outline),
      );
    }
    final d = data;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: scheme.surfaceContainerHighest),
        if (d != null)
          Image.memory(
            d,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            cacheWidth: 320,
            frameBuilder: (_, child, frame, sync) => sync
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: child,
                  ),
          ),
      ],
    );
  }
}

// ----------------------------------------------------------------- viewer

class Viewer extends StatefulWidget {
  const Viewer({
    super.key,
    required this.uris,
    required this.index,
    required this.revision,
    this.onSimilar,
  });
  final List<String> uris;
  final int index;
  final int revision;
  final ValueChanged<String>? onSimilar;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late final pages = PageController(initialPage: widget.index);
  late int index = widget.index;
  bool chrome = true;
  bool zoomed = false;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  String get uri => widget.uris[index];

  void similar() {
    final u = uri;
    Navigator.of(context).pop();
    widget.onSimilar?.call(u);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            GestureDetector(
              onTap: () => setState(() => chrome = !chrome),
              onLongPress: () => copyPhoto(context, uri),
              child: PageView.builder(
                controller: pages,
                physics: zoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: widget.uris.length,
                onPageChanged: (i) => setState(() => index = i),
                itemBuilder: (_, i) => _Page(
                  uri: widget.uris[i],
                  tag: 'photo:${widget.revision}:${widget.uris[i]}',
                  onZoom: (z) {
                    if (z != zoomed) setState(() => zoomed = z);
                  },
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: chrome ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !chrome,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99000000), Color(0x00000000)],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        const BackButton(color: Colors.white),
                        Text(
                          '${index + 1} / ${widget.uris.length}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'העתקה',
                          color: Colors.white,
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () => copyPhoto(context, uri),
                        ),
                        IconButton(
                          tooltip: 'שיתוף',
                          color: Colors.white,
                          icon: const Icon(Icons.share_outlined),
                          onPressed: () => sharePhotos(context, [uri]),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'עוד',
                          iconColor: Colors.white,
                          icon: const Icon(Icons.more_vert),
                          onSelected: (v) {
                            switch (v) {
                              case 'open':
                                openPhoto(context, uri);
                              case 'similar':
                                similar();
                              case 'details':
                                showDetails(context, uri);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'open',
                              child: ListTile(
                                leading: Icon(Icons.open_in_new_rounded),
                                title: Text('פתיחה בגלריה'),
                              ),
                            ),
                            if (widget.onSimilar != null)
                              const PopupMenuItem(
                                value: 'similar',
                                child: ListTile(
                                  leading: Icon(
                                    Icons.auto_awesome_mosaic_outlined,
                                  ),
                                  title: Text('מצא תמונות דומות'),
                                ),
                              ),
                            const PopupMenuItem(
                              value: 'details',
                              child: ListTile(
                                leading: Icon(Icons.info_outline),
                                title: Text('פרטי התמונה'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Page extends StatefulWidget {
  const _Page({required this.uri, required this.tag, required this.onZoom});
  final String uri;
  final String tag;
  final ValueChanged<bool> onZoom;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final zoom = TransformationController();
  Uint8List? full;

  @override
  void initState() {
    super.initState();
    zoom.addListener(
      () => widget.onZoom(zoom.value.getMaxScaleOnAxis() > 1.01),
    );
    ThumbCache.load(widget.uri, 1600).then((v) {
      if (mounted) setState(() => full = v);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = full ?? ThumbCache.peek('256:${widget.uri}');
    return InteractiveViewer(
      transformationController: zoom,
      maxScale: 5,
      child: Center(
        child: Hero(
          tag: widget.tag,
          child: bytes == null
              ? const SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white54,
                  ),
                )
              : Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  width: double.infinity,
                  height: double.infinity,
                ),
        ),
      ),
    );
  }
}
