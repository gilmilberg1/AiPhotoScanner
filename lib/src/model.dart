import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native.dart';
import 'search.dart';
import 'tokenizer.dart';

enum Mode { gallery, search, similar }

/// Everything the screens show, in one place.
class AppModel extends ChangeNotifier {
  String access = 'unknown';
  ScanState scan = const ScanState();
  List<int> gallery = const [];
  bool galleryLoaded = false;

  Mode mode = Mode.gallery;
  List<int> results = const [];
  List<double> scores = const [];
  int strong = 0;
  String query = '';
  String searchedFor = '';
  int? similarTo;
  bool searching = false;
  String? message;

  bool selecting = false;
  final Set<int> selected = {};

  ThemeMode themeMode = ThemeMode.dark;

  ClipTokenizer? _tokenizer;
  StreamSubscription<ScanState>? _scanSub;
  int _seq = 0;
  int _indexedAtSearch = 0;

  List<int> get visible => mode == Mode.gallery ? gallery : results;

  Future<void> init() async {
    final theme = await Native.getPref('theme');
    themeMode = switch (theme) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    notifyListeners();
    unawaited(_loadTokenizer());
    _scanSub = Native.scanUpdates().listen(_onScan, onError: (_) {});
    await refreshAccess(startScan: true);
  }

  Future<ClipTokenizer> _loadTokenizer() async {
    final t = _tokenizer;
    if (t != null) return t;
    final merges = await rootBundle.loadString('assets/models/clip-merges.txt');
    final vocab = await rootBundle.loadString('assets/models/clip-vocab.json');
    return _tokenizer = ClipTokenizer(merges, vocab);
  }

  void _onScan(ScanState s) {
    final wasRunning = scan.running;
    scan = s;
    // Refresh the gallery when a scan finishes (photos may have been added).
    if (wasRunning && !s.running) {
      unawaited(loadGallery());
      // Re-run the search so it covers the photos scanned since.
      if (mode == Mode.search && query.isNotEmpty && s.indexed > _indexedAtSearch) {
        unawaited(search(query, quiet: true));
      }
    }
    notifyListeners();
  }

  Future<void> refreshAccess({bool startScan = false}) async {
    access = await Native.access();
    notifyListeners();
    if (access != 'none') {
      await loadGallery();
      if (startScan) await Native.startScan();
    }
  }

  Future<void> requestAccess() async {
    access = await Native.requestAccess();
    notifyListeners();
    if (access != 'none') {
      await loadGallery();
      await Native.startScan();
    }
  }

  Future<void> loadGallery() async {
    try {
      gallery = await Native.photos();
    } catch (_) {
      gallery = const [];
    }
    galleryLoaded = true;
    notifyListeners();
  }

  Future<void> rescan() => Native.startScan();
  Future<void> stopScan() => Native.stopScan();

  Future<void> search(String text, {bool quiet = false}) async {
    final q = text.trim();
    if (q.isEmpty) {
      clear();
      return;
    }
    final seq = ++_seq;
    query = q;
    if (!quiet) {
      searching = true;
      message = null;
      notifyListeners();
    }
    try {
      final built = await buildQuery(q, Native.translate);
      final tok = await _loadTokenizer();
      final tokens = [for (final p in promptsFor(built)) tok.tokens(p)];
      _indexedAtSearch = scan.indexed;
      final r = await Native.searchText(tokens);
      if (seq != _seq) return;
      mode = Mode.search;
      similarTo = null;
      results = r.ids;
      scores = r.scores;
      strong = strongCount(r.scores);
      searchedFor = built.shown;
      message = r.ids.isEmpty ? 'עדיין אין תמונות סרוקות. הסריקה תמשיך ברקע.' : null;
    } on TranslatorNotReady {
      if (seq != _seq) return;
      message =
          'חבילת התרגום לעברית עדיין יורדת (פעם אחת, צריך אינטרנט). '
          'בינתיים אפשר לחפש באנגלית או במילים מהמילון, כמו "פרלינים" או "ים".';
    } catch (e) {
      if (seq != _seq) return;
      message = 'החיפוש נכשל: $e';
    } finally {
      if (seq == _seq) {
        searching = false;
        notifyListeners();
      }
    }
  }

  Future<void> findSimilar(int id) async {
    final seq = ++_seq;
    searching = true;
    message = null;
    notifyListeners();
    try {
      final r = await Native.similar(id);
      if (seq != _seq) return;
      mode = Mode.similar;
      similarTo = id;
      query = '';
      results = r.ids;
      scores = r.scores;
      strong = strongCount(r.scores, similar: true);
      searchedFor = '';
    } catch (e) {
      if (seq != _seq) return;
      message = 'לא הצלחתי לקרוא את התמונה: $e';
    } finally {
      if (seq == _seq) {
        searching = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _seq++;
    mode = Mode.gallery;
    query = '';
    searchedFor = '';
    results = const [];
    scores = const [];
    similarTo = null;
    searching = false;
    message = null;
    notifyListeners();
  }

  void startSelecting([int? first]) {
    selecting = true;
    if (first != null) selected.add(first);
    notifyListeners();
  }

  void toggle(int id) {
    if (!selected.remove(id)) selected.add(id);
    if (selected.isEmpty) selecting = false;
    notifyListeners();
  }

  void endSelecting() {
    selecting = false;
    selected.clear();
    notifyListeners();
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    notifyListeners();
    await Native.setPref('theme', switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    });
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }
}

final model = AppModel();
