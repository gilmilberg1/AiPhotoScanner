import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cleanup_logic.dart';
import 'cloud_translate.dart';
import 'family.dart';
import 'native.dart';
import 'people.dart';
import 'search.dart';
import 'senses.dart';
import 'tokenizer.dart';
import 'when_where.dart';

enum Mode { gallery, search, similar }

/// Everything the screens show, in one place.
class AppModel extends ChangeNotifier {
  String access = 'unknown';
  ScanState scan = const ScanState();

  /// The scan's counts, which change several times a second while it runs.
  /// Only the few widgets that show them listen here; the app as a whole is
  /// told only when the scan's stage changes, so it is not rebuilt each time.
  final scanProgress = ValueNotifier<ScanState>(const ScanState());
  List<int> gallery = const [];

  /// When each gallery photo was taken (ms), parallel to [gallery].
  List<int> galleryDates = const [];

  /// People found in the photos.
  PeopleSummary people = PeopleSummary.empty;
  bool peopleLoading = false;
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

  /// Time and place the current search is narrowed to, e.g. "קיץ 2026 · ליד הבית".
  String filterLabel = '';

  /// The last search asked for a place, but Android hides photo locations.
  bool needLocation = false;

  /// Cleanup facts and suggestions; rebuilt when the gallery changes.
  Analysis? analysis;
  Suggestions? suggestions;
  bool analyzing = false;
  String? analyzeError;
  bool _analysisStale = true;

  /// Recent searches, newest first.
  List<String> recent = [];
  final pins = <String>{};
  final favorites = <int>{};
  final albums = <String, Set<int>>{};
  final foldedDays = <DateTime>{};
  final reviewProgress = <int, int>{};
  void toggleGroup(Iterable<int> ids) {
    final next = {...selected};
    if (next.containsAll(ids)) {
      next.removeAll(ids);
    } else {
      next.addAll(ids);
    }
    if (next.isEmpty) {
      endSelecting();
    } else {
      setSelected(next);
    }
  }

  void foldDay(DateTime day) {
    if (!foldedDays.add(day)) foldedDays.remove(day);
    notifyListeners();
  }

  void saveCollections() {
    notifyListeners();
    unawaited(
      Native.setPref(
        'collections.v1',
        jsonEncode({
          'pins': pins.toList(),
          'favorites': favorites.toList(),
          'albums': albums.map((name, ids) => MapEntry(name, ids.toList())),
          'progress': reviewProgress.map((k, v) => MapEntry('$k', v)),
        }),
      ),
    );
  }

  void toggleFavorites(List<int> ids) {
    if (favorites.containsAll(ids)) {
      favorites.removeAll(ids);
    } else {
      favorites.addAll(ids);
    }
    _analysisStale = true;
    saveCollections();
  }

  void pin(String q) {
    if (!pins.add(q)) pins.remove(q);
    saveCollections();
  }

  void forgetSearch(String q) {
    recent.remove(q);
    pins.remove(q);
    unawaited(Native.setPref('recent', recent.join('\n')));
    saveCollections();
  }

  /// Photos per row in the gallery, set by pinching; null = fit the screen.
  int? columns;

  /// Photos of similar groups the user chose to keep whole.
  Set<int> keptIds = {};

  /// Bytes freed by cleanups so far, kept on the phone.
  int freedBytes = 0;

  /// "On this day": photos from today's date in earlier years.
  List<int> memories = const [];
  bool memoriesReminder = true;

  /// Set by a tapped notification; the home screen opens it and clears it.
  String? pendingAction;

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
    freedBytes = int.tryParse(await Native.getPref('freed') ?? '') ?? 0;
    recent = [
      for (final r in (await Native.getPref('recent') ?? '').split('\n'))
        if (r.trim().isNotEmpty) r,
    ];
    await _loadCollections();
    columns = int.tryParse(await Native.getPref('columns') ?? '');
    memoriesReminder = await Native.getPref('memories') != 'off';
    covers = _readCovers(await Native.getPref(_coversPref));
    notifyListeners();
    unawaited(_loadTokenizer());
    await _afterInit();
  }

  /// Favorites, albums and the photos kept in the cleanup, as saved.
  Future<void> _loadCollections() async {
    try {
      final data = jsonDecode(await Native.getPref('collections.v1') ?? '{}') as Map;
      pins.addAll(List<String>.from(data['pins'] ?? []));
      favorites.addAll(List<int>.from(data['favorites'] ?? []));
      for (final e in (data['albums'] as Map? ?? {}).entries) {
        albums[e.key] = Set<int>.from(e.value);
      }
      for (final e in (data['progress'] as Map? ?? {}).entries) {
        reviewProgress[int.parse(e.key)] = e.value;
      }
    } catch (_) {
      // A malformed local preference must never stop the app from opening.
    }
    keptIds = {
      for (final p in (await Native.getPref('kept') ?? '').split(','))
        if (int.tryParse(p) != null) int.parse(p),
    };
  }

  /// After a restore from a backup: read again what it brought.
  Future<void> reloadRestored() async {
    pins.clear();
    favorites.clear();
    albums.clear();
    reviewProgress.clear();
    await _loadCollections();
    familyRevision.value++;
    await loadPeople();
    notifyListeners();
  }

  Future<void> _afterInit() async {
    _scanSub = Native.scanUpdates().listen(_onScan, onError: (_) {});
    Native.onAction(_action);
    final pending = await Native.pendingAction();
    await refreshAccess(startScan: true);
    unawaited(loadMemories());
    unawaited(loadPeople());
    if (pending != null) _action(pending);
  }

  void _action(String a) {
    pendingAction = a;
    if (a == 'memories') unawaited(loadMemories());
    notifyListeners();
  }

  /// Profile photos the user chose, by person id. Named people keep their id
  /// through rescans and updates, so the choice stays.
  Map<String, FaceRef> covers = {};
  PeopleSummary _autoPeople = PeopleSummary.empty;
  static const _coversPref = 'people.covers.v1';

  static Map<String, FaceRef> _readCovers(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map;
      return {
        for (final e in m.entries)
          if (e.value is Map) e.key as String: FaceRef.from(e.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  bool hasOwnCover(String id) => covers.containsKey(id);

  /// The automatic profile photo of [id], even when the user chose another.
  FaceRef? autoCover(String id) => _autoPeople.byId(id)?.cover;

  /// Sets the profile photo of [id], or goes back to the automatic one with null.
  Future<void> setCover(String id, FaceRef? face) async {
    covers = {...covers}..remove(id);
    if (face != null) covers[id] = face;
    people = _autoPeople.withCovers(covers);
    notifyListeners();
    await Native.setPref(
      _coversPref,
      jsonEncode({
        for (final e in covers.entries) e.key: {'photo': e.value.photo, 'box': e.value.box},
      }),
    );
  }

  DateTime _peopleAt = DateTime(2000);
  String? _peopleRaw;

  /// Reads the people again. With [fresh] false (opening a screen) it skips a
  /// read made in the last half minute, and nothing is rebuilt when the
  /// answer is the same as before.
  Future<void> loadPeople({bool fresh = true}) async {
    if (access == 'none' || peopleLoading) return;
    if (!fresh && DateTime.now().difference(_peopleAt) < const Duration(seconds: 30)) return;
    peopleLoading = true;
    var changed = true;
    try {
      final raw = await Native.people();
      _peopleAt = DateTime.now();
      final key = '$raw';
      changed = key != _peopleRaw;
      _peopleRaw = key;
      if (changed) {
        _autoPeople = PeopleSummary.from(raw);
        people = _autoPeople.withCovers(covers);
      }
    } catch (_) {
      // Keep what we had.
    } finally {
      peopleLoading = false;
      if (changed) notifyListeners();
    }
  }

  Future<void> refreshEdits() async {
    _analysisStale = true;
    while (peopleLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    await loadPeople();
  }

  /// Names a group of faces (or renames a person); the same name joins them.
  Future<void> namePerson(String id, String name) async {
    await Native.nameGroup(id, name);
    _analysisStale = true;
    await loadPeople();
  }

  /// "Is this the same person?"
  Future<void> answerSame(SameQuestion q, bool same) async {
    _autoPeople = PeopleSummary(_autoPeople.people, _autoPeople.groups, [
      for (final x in _autoPeople.questions)
        if (x.group != q.group || x.person != q.person) x,
    ]);
    people = _autoPeople.withCovers(covers);
    notifyListeners();
    await Native.answerSame(q.group, q.person, same);
    _analysisStale = true;
    await loadPeople();
  }

  Future<void> notHim(String person, int photo) async {
    await Native.notHim(person, photo);
    _analysisStale = true;
    await loadPeople();
  }

  /// Takes photos out of a person (named) or a group of faces (unnamed).
  Future<void> notThisPerson(String id, List<int> photos) async {
    if (photos.isEmpty) return;
    if (people.people.any((p) => p.id == id)) {
      await Native.notHimAll(id, photos);
    } else {
      await Native.notInGroup(id, photos);
    }
    await loadPeople();
  }

  /// "This is [person]" for these photos. Returns how many had a face to give.
  Future<int> assignToPerson(String person, List<int> photos, {List<double>? box}) async {
    if (photos.isEmpty) return 0;
    final n = await Native.assignPerson(person, photos, box: box);
    _analysisStale = true;
    await loadPeople();
    return n;
  }

  void setSelected(Set<int> ids) {
    selected
      ..clear()
      ..addAll(ids);
    selecting = selected.isNotEmpty;
    notifyListeners();
  }

  Future<void> forgetPerson(String person) async {
    await Native.forgetPerson(person);
    _analysisStale = true;
    await loadPeople();
  }

  Future<void> loadMemories() async {
    if (access == 'none') return;
    try {
      memories = await Native.memories(window: 3, limit: 400);
    } catch (_) {
      memories = const [];
    }
    notifyListeners();
  }

  Future<void> setMemoriesReminder(bool on) async {
    memoriesReminder = on;
    notifyListeners();
    await Native.setMemories(on);
  }

  /// Gathers the cleanup facts (a few seconds; longer the first time).
  Future<void> analyze({bool force = false}) async {
    if (analyzing) return;
    if (!force && !_analysisStale && analysis != null) return;
    analyzing = true;
    analyzeError = null;
    notifyListeners();
    try {
      final tok = await _loadTokenizer();
      final kinds = [
        for (final e in kindPrompts.entries)
          {
            'name': e.key,
            'tokens': [for (final p in e.value) tok.tokens(p)],
          },
      ];
      final kept = {...keptIds, ...favorites};
      final token = RootIsolateToken.instance;
      // Reading and sorting every photo's findings takes a while on a simple
      // phone, so it runs on its own thread and the screens keep moving.
      (Analysis, Suggestions)? done;
      if (token != null) {
        try {
          done = await Isolate.run(() async {
            BackgroundIsolateBinaryMessenger.ensureInitialized(token);
            return _analyzeHere(await Native.analyze(kinds), kept);
          }).timeout(const Duration(minutes: 2));
        } catch (_) {
          // Some phones may not let a side thread ask Android; do it here.
        }
      }
      final (a, sug) = done ?? _analyzeHere(await Native.analyze(kinds), kept);
      analysis = a;
      suggestions = sug;
      _analysisStale = false;
    } catch (e) {
      analyzeError = '$e';
    } finally {
      analyzing = false;
      notifyListeners();
    }
  }

  static (Analysis, Suggestions) _analyzeHere(Map raw, Set<int> kept) {
    final a = Analysis.from(raw);
    return (a, a.suggest(kept: kept));
  }

  final removedIds = <int>{};
  bool _deleting = false;
  static const deleteBatch = 2000;

  /// Asks Android to delete [ids] (it shows its own confirmation). Returns
  /// what was really deleted and adds the space to the counter.
  Future<Deleted> deletePhotos(List<int> ids) async {
    if (_deleting || ids.isEmpty) return const Deleted([], 0);
    _deleting = true;
    final unique = ids.toSet().toList();
    final removed = <int>[];
    var bytes = 0;
    try {
      for (int i = 0; i < unique.length; i += deleteBatch) {
        final batch = unique.skip(i).take(deleteBatch).toList();
        final result = await Native.delete(batch);
        removed.addAll(result.ids);
        bytes += result.bytes;
        // A cancellation or incomplete request must stop the following prompts.
        if (result.ids.length != batch.length) break;
      }
    } catch (_) {
      if (removed.isEmpty) rethrow;
    } finally {
      _deleting = false;
    }
    final d = Deleted(removed, bytes);
    if (d.ids.isEmpty) return d;
    freedBytes += d.bytes;
    await Native.setPref('freed', '$freedBytes');
    final gone = d.ids.toSet();
    removedIds.addAll(gone);
    selected.removeAll(gone);
    if (selected.isEmpty) selecting = false;
    if (people.people.isNotEmpty || people.groups.isNotEmpty) unawaited(loadPeople());
    final a = analysis;
    if (a != null) {
      analysis = a.without(gone);
      suggestions = analysis!.suggest(kept: {...keptIds, ...favorites});
    }
    favorites.removeAll(gone);
    for (final ids in albums.values) {
      ids.removeAll(gone);
    }
    galleryDates = [
      for (final (i, id) in gallery.indexed)
        if (!gone.contains(id)) galleryDates.elementAtOrNull(i) ?? 0,
    ];
    gallery = [
      for (final id in gallery)
        if (!gone.contains(id)) id,
    ];
    results = [
      for (var i = 0; i < results.length; i++)
        if (!gone.contains(results[i])) results[i],
    ];
    memories = [
      for (final id in memories)
        if (!gone.contains(id)) id,
    ];
    saveCollections();
    return d;
  }

  /// Adds a search to the recent ones (at most 8).
  void remember(String text) {
    final q = text.trim();
    if (q.isEmpty) return;
    recent = [q, ...recent.where((r) => r != q)].take(8).toList();
    notifyListeners();
    unawaited(Native.setPref('recent', recent.join('\n')));
  }

  void setColumns(int n) {
    columns = n.clamp(2, 8);
    notifyListeners();
    unawaited(Native.setPref('columns', '$columns'));
  }

  /// Keeps a whole group of similar photos: it leaves the suggestions and is
  /// not suggested again.
  Future<void> keepGroup(Iterable<int> ids) => _setKept(ids, true);

  /// Undoes [keepGroup].
  Future<void> unkeepGroup(Iterable<int> ids) => _setKept(ids, false);

  Future<void> _setKept(Iterable<int> ids, bool keep) async {
    if (keep) {
      keptIds.addAll(ids);
    } else {
      keptIds.removeAll(ids);
    }
    final a = analysis;
    if (a != null) suggestions = a.suggest(kept: {...keptIds, ...favorites});
    notifyListeners();
    await Native.setPref('kept', keptIds.join(','));
  }

  Future<void> requestLocation() async {
    final ok = await Native.requestLocation();
    if (ok) {
      needLocation = false;
      notifyListeners();
      await Native.startScan();
    }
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
    final old = scan;
    scan = s;
    scanProgress.value = s;
    // Refresh the gallery when a scan finishes (photos may have been added).
    if (wasRunning && !s.running) {
      _analysisStale = true;
      unawaited(loadGallery());
      unawaited(loadMemories());
      unawaited(loadPeople());
      // Re-run the search so it covers the photos scanned since.
      if (mode == Mode.search && query.isNotEmpty && s.indexed > _indexedAtSearch) {
        unawaited(search(query, quiet: true));
      }
    }
    // Dates corrected from inside the files (photos copied from another phone).
    if (s.datesVersion != old.datesVersion && s.running) {
      unawaited(loadGallery());
      unawaited(loadMemories());
    }
    if (_stage(old) != _stage(s)) notifyListeners();
  }

  /// What the screens show about the scan, apart from its counts.
  static String _stage(ScanState s) => [
    s.running,
    s.refreshing > 0,
    s.readingVideos,
    s.findingFaces,
    s.error,
    s.location,
    s.videoAccess,
    s.total > 0 && s.done < s.total,
  ].join('|');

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

  /// Videos: their length (ms) by id, and when each was taken.
  Map<int, int> videoDurations = const {};
  List<int> videos = const [];
  bool videoAccess = true;

  /// For the results on screen: the moment in each video that matched.
  Map<int, int> videoMs = const {};

  bool isVideo(int id) => videoDurations.containsKey(id);

  Future<void> loadVideos() async {
    try {
      final v = await Native.videos();
      videos = v.ids;
      videoAccess = v.access;
      videoDurations = {for (var i = 0; i < v.ids.length && i < v.durations.length; i++) v.ids[i]: v.durations[i]};
      _videoDates = {for (var i = 0; i < v.ids.length && i < v.dates.length; i++) v.ids[i]: v.dates[i]};
    } catch (_) {}
    notifyListeners();
  }

  Future<void> requestVideoAccess() async {
    final ok = await Native.requestVideoAccess();
    videoAccess = ok;
    notifyListeners();
    if (ok) {
      await loadVideos();
      await rescan();
    }
  }

  Map<int, int> _videoDates = const {};

  Future<void> loadGallery() async {
    unawaited(loadVideos());
    try {
      final (ids, dates) = await Native.photos();
      gallery = ids;
      galleryDates = dates;
      _dates = {for (var i = 0; i < ids.length && i < dates.length; i++) ids[i]: dates[i]};
    } catch (_) {
      gallery = const [];
      galleryDates = const [];
    }
    galleryLoaded = true;
    notifyListeners();
  }

  Map<int, int> _dates = const {};

  /// When a photo was taken, if known.
  DateTime? dateOf(int id) {
    final d = _dates[id] ?? _videoDates[id];
    return d == null || d <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(d);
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
      // A named person ("נועה בים") narrows the search to their photos.
      final who = people.nameIn(q);
      final ww = parseWhenWhere(who?.$2 ?? q);
      final filter = <String, Object>{...?ww.toFilter(), if (who != null) 'ids': Int64List.fromList(who.$1.photos)};
      var tokens = <Int32List>[];
      var shown = '';
      if (ww.rest.isNotEmpty) {
        final built = await _queryFor(ww.rest, q, seq);
        final tok = await _loadTokenizer();
        tokens = [for (final p in promptsFor(built)) tok.tokens(p)];
        shown = built.shown;
      }
      _indexedAtSearch = scan.indexed;
      final r = await Native.searchText(tokens, filter: filter.isEmpty ? null : filter, text: ww.rest.trim());
      if (seq != _seq) return;
      mode = Mode.search;
      similarTo = null;
      results = r.ids;
      scores = r.scores;
      videoMs = r.videoMs;
      strong = tokens.isEmpty ? r.ids.length : strongCount(r.scores);
      searchedFor = shown;
      filterLabel = [if (who != null) who.$1.name, if (ww.label.isNotEmpty) ww.label].join(' · ');
      needLocation = ww.place != null && !scan.location;
      message = null;
      if (needLocation) {
        message =
            'כדי לחפש לפי מקום, צריך לאפשר לאפליקציה לקרוא איפה צולמה כל תמונה. '
            'המיקום נקרא מהתמונה עצמה ולא יוצא מהטלפון.';
      } else if (ww.place?.kind == 'home' && !r.homeKnown) {
        message =
            'עדיין לא ברור לי איפה הבית: צריך לפחות 15 תמונות עם מיקום מאותו מקום. '
            'אם הסריקה עוד רצה, נסה שוב כשתסתיים.';
      } else if (r.ids.isEmpty && filter.isNotEmpty) {
        message = 'לא מצאתי תמונות מתאימות.';
      } else if (r.ids.isEmpty) {
        message = 'עדיין אין תמונות סרוקות. הסריקה תמשיך ברקע.';
      } else if (ww.place != null && r.noPlace > 0) {
        message = '${r.noPlace} תמונות מהזמן הזה בלי מיקום שמור, אז הן לא נכללו.';
      }
    } on TranslatorNotReady {
      if (seq != _seq) return;
      message =
          'לא הכרתי את המילים האלה, ובלי אינטרנט אפשר לחפש רק במילים מהמילון שבטלפון, '
          'כמו "ים", "עוגה" או "קלפים". אפשר גם לחפש באנגלית.';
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

  /// The English for [words]. Known on the phone (dictionary or kept
  /// translations): at once. Otherwise, when the dictionary knows some of the
  /// words, searches with those now and asks the server in the background,
  /// searching again when its better translation comes; when it knows none,
  /// waits for the server.
  Future<Query> _queryFor(String words, String q, int seq) async {
    final chosen = _meanings[words.trim()];
    if (chosen != null) return Query([chosen]);
    if (!needsTranslation(words)) return buildQuery(words, CloudTranslate.onPhone);
    try {
      await CloudTranslate.onPhone(words);
      return await buildQuery(words, CloudTranslate.onPhone);
    } on NotOnPhone {
      // not kept yet
    }
    Query? now;
    try {
      now = await buildQuery(words, CloudTranslate.onPhone);
    } on TranslatorNotReady {
      now = null;
    }
    if (now == null || now.phrases.isEmpty) {
      return buildQuery(words, CloudTranslate.translate, word: CloudTranslate.onPhone);
    }
    if (CloudTranslate.endpoint.isNotEmpty) {
      unawaited(() async {
        try {
          await CloudTranslate.translate(words);
        } catch (_) {
          return;
        }
        if (seq == _seq && query == q) await search(q, quiet: true);
      }());
    }
    return now;
  }

  /// The meaning the user chose for a word with several (see senses.dart),
  /// by the words searched.
  final _meanings = <String, String>{};

  /// The meanings offered for what was searched now, and which is chosen.
  List<Sense> get senses => mode == Mode.search ? sensesOf(searchWords) : const [];
  String? get meaning => _meanings[searchWords.trim()];

  /// Searches again with [english] as the meaning of the words, or with the
  /// dictionary's meaning when [english] is null.
  Future<void> chooseMeaning(String? english) async {
    final w = searchWords.trim();
    if (w.isEmpty) return;
    if (english == null || _meanings[w] == english) {
      _meanings.remove(w);
    } else {
      _meanings[w] = english;
    }
    await search(query);
  }

  /// The words searched by picture now (without time, place or a name).
  String get searchWords {
    final who = people.nameIn(query);
    return parseWhenWhere(who?.$2 ?? query).rest.trim();
  }

  /// "Not this": [id] does not belong to this search; it is [label] if given.
  /// Leaves it out at once and searches again with the correction.
  Future<void> correct(int id, String label) => correctAll([id], label);

  /// "Not this" for several photos at once.
  Future<void> correctAll(List<int> ids, String label) async {
    final words = searchWords;
    if (words.isEmpty) return;
    final tok = await _loadTokenizer();
    Future<List<Int32List>> tokensFor(String text) async => [
      for (final p in promptsFor(await buildQuery(text, CloudTranslate.translate, word: CloudTranslate.onPhone)))
        tok.tokens(p),
    ];
    final qt = await tokensFor(words);
    final clean = label.trim();
    final lt = clean.isEmpty ? <Int32List>[] : await tokensFor(clean);
    for (final id in ids) {
      await Native.correct(id, words, qt, clean, lt);
      final at = results.indexOf(id);
      if (at >= 0) {
        results = [...results]..removeAt(at);
        if (at < scores.length) scores = [...scores]..removeAt(at);
        if (at < strong) strong--;
      }
    }
    notifyListeners();
    await search(query, quiet: true);
  }

  final similarReady = ValueNotifier<int>(0);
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
      filterLabel = '';
      needLocation = false;
      results = r.ids;
      scores = r.scores;
      videoMs = r.videoMs;
      strong = strongCount(r.scores, similar: true);
      similarReady.value++;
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
    filterLabel = '';
    needLocation = false;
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
