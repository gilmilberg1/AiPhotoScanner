// The Android side: photo library, the on-device models, the index and the
// share/copy/open actions. Everything here stays on the phone.

import 'dart:typed_data';

import 'package:flutter/services.dart';

const _ch = MethodChannel('photosearch');
const _scan = EventChannel('photosearch/scan');

class Ranked {
  const Ranked(this.ids, this.scores, {this.noPlace = 0, this.homeKnown = true, this.videoMs = const {}});
  final List<int> ids;
  final List<double> scores;

  /// Videos among [ids], with the moment (ms) that matched best.
  final Map<int, int> videoMs;

  /// With a place filter: photos of that time that have no place, so were left out.
  final int noPlace;

  /// With "near home": whether the phone could tell where home is.
  final bool homeKnown;
  static const empty = Ranked([], []);
}

class Deleted {
  const Deleted(this.ids, this.bytes);
  final List<int> ids;
  final int bytes;
}

class ScanState {
  const ScanState({
    this.running = false,
    this.total = 0,
    this.done = 0,
    this.skipped = 0,
    this.indexed = 0,
    this.error,
    this.location = false,
    this.facesTotal = 0,
    this.facesDone = 0,
    this.refreshing = 0,
    this.videosTotal = 0,
    this.videosDone = 0,
    this.videoAccess = true,
    this.datesVersion = 0,
  });

  factory ScanState.from(Map m) => ScanState(
    running: m['running'] == true,
    total: (m['total'] as num?)?.toInt() ?? 0,
    done: (m['done'] as num?)?.toInt() ?? 0,
    skipped: (m['skipped'] as num?)?.toInt() ?? 0,
    indexed: (m['indexed'] as num?)?.toInt() ?? 0,
    error: m['error'] as String?,
    location: m['location'] == true,
    facesTotal: (m['facesTotal'] as num?)?.toInt() ?? 0,
    facesDone: (m['facesDone'] as num?)?.toInt() ?? 0,
    refreshing: (m['refreshing'] as num?)?.toInt() ?? 0,
    videosTotal: (m['videosTotal'] as num?)?.toInt() ?? 0,
    videosDone: (m['videosDone'] as num?)?.toInt() ?? 0,
    videoAccess: m['videoAccess'] != false,
    datesVersion: (m['datesVersion'] as num?)?.toInt() ?? 0,
  );

  /// Grows when photo dates were corrected from inside the files.
  final int datesVersion;

  final bool running;
  final int total, done, skipped, indexed;
  final String? error;

  /// Whether Android lets the app read where photos were taken.
  final bool location;

  /// Second pass: looking for faces.
  final int facesTotal, facesDone;

  /// Photos still waiting for a vector from a new, smaller image model. Their
  /// old vectors are still searched meanwhile.
  final int refreshing;
  bool get findingFaces => running && facesTotal > 0 && facesDone < facesTotal;

  /// Pictures from videos being read, after the photos.
  final int videosTotal, videosDone;
  final bool videoAccess;
  bool get readingVideos => running && videosTotal > 0 && videosDone < videosTotal;
  double? get fraction => total == 0 ? null : done / total;
}

Ranked _ranked(Object? r) {
  final m = r as Map;
  return Ranked(
    List<int>.from(m['ids'] as List),
    List<double>.from(m['scores'] as List),
    noPlace: (m['noPlace'] as num?)?.toInt() ?? 0,
    homeKnown: m['homeKnown'] != false,
    videoMs: {
      if (m['videos'] is List && m['videoMs'] is List)
        for (var i = 0; i < (m['videos'] as List).length && i < (m['videoMs'] as List).length; i++)
          ((m['videos'] as List)[i] as num).toInt(): ((m['videoMs'] as List)[i] as num).toInt(),
    },
  );
}

class Native {
  static Future<String> access() async => await _ch.invokeMethod<String>('access') ?? 'none';
  static Future<String> requestAccess() async => await _ch.invokeMethod<String>('requestAccess') ?? 'none';
  static Future<void> openSettings() => _ch.invokeMethod('openSettings');

  /// Every photo newest first, with when it was taken (ms).
  static Future<(List<int>, List<int>)> photos() async {
    final m = await _ch.invokeMethod<Object>('photos');
    if (m is List) return (List<int>.from(m), const <int>[]);
    final map = (m as Map?) ?? const {};
    return (List<int>.from(map['ids'] as List? ?? const []), List<int>.from(map['dates'] as List? ?? const []));
  }

  static Future<Uint8List?> thumb(int id, int size) => _ch.invokeMethod<Uint8List>('thumb', {'id': id, 'size': size});
  static Future<Uint8List?> image(int id, int max) => _ch.invokeMethod<Uint8List>('image', {'id': id, 'max': max});
  static Future<Map> info(int id) async => await _ch.invokeMethod<Map>('info', {'id': id}) ?? const {};

  static int _lastTouch = 0;

  /// Tells the phone the person is touching or scrolling, so background work
  /// (the scan, the cleanup check) waits a moment. At most every 300 ms.
  static void touched() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTouch < 300) return;
    _lastTouch = now;
    _ch.invokeMethod('touched').catchError((_) => null);
  }

  static Future<void> startScan() => _ch.invokeMethod('startScan');
  static Future<void> stopScan() => _ch.invokeMethod('stopScan');
  static Future<ScanState> scanState() async => ScanState.from(await _ch.invokeMethod<Map>('scanState') ?? const {});
  static Stream<ScanState> scanUpdates() => _scan.receiveBroadcastStream().map((e) => ScanState.from(e as Map));

  static Future<Ranked> searchText(List<Int32List> tokens, {Map<String, Object>? filter, String text = ''}) async =>
      _ranked(
        await _ch.invokeMethod('searchText', {
          'tokens': tokens,
          'text': text,
          if (filter != null)
            'filter': {
              ...filter,
              if (filter['ranges'] is List<int>) 'ranges': Int64List.fromList(filter['ranges'] as List<int>),
            },
        }),
      );

  /// Facts for the cleanup screens; see Analysis.from.
  static Future<Map> analyze(List<Map<String, Object>> kinds) async =>
      await _ch.invokeMethod<Map>('analyze', {'kinds': kinds}) ?? const {};

  /// Asks Android to delete the photos. Android shows its own confirmation;
  /// the answer lists what is really gone and how many bytes that freed.
  static Future<Deleted> delete(List<int> ids) async {
    final m = await _ch.invokeMethod<Map>('delete', {'ids': Int64List.fromList(ids)}) ?? const {};
    return Deleted(List<int>.from((m['deleted'] as List?) ?? const []), (m['bytes'] as num?)?.toInt() ?? 0);
  }

  static Future<List<int>> memories({int window = 0, int limit = 60}) async =>
      List<int>.from(await _ch.invokeMethod('memories', {'window': window, 'limit': limit}) as List? ?? const []);

  /// One face per photo of a person or a group of faces.
  static Future<List<Map>> personFaces(String id) async =>
      List<Map>.from(await _ch.invokeMethod('personFaces', {'id': id}) as List? ?? const []);

  /// The faces in one photo and who each one is ("id"/"name" empty when unknown).
  static Future<List<Map>> photoFaces(int id) async =>
      List<Map>.from(await _ch.invokeMethod('photoFaces', {'id': id}) as List? ?? const []);

  /// Where each photo was taken: [lat, lon] pairs, NaN when unknown.
  static Future<List<double>> places(List<int> ids) async {
    final r = await _ch.invokeMethod('places', {'ids': Int64List.fromList(ids)});
    return r == null ? const [] : List<double>.from((r as List).map((v) => (v as num).toDouble()));
  }

  /// Per photo: 1 = screenshot, 2 = WhatsApp (bits).
  static Future<List<int>> kinds(List<int> ids) async {
    final r = await _ch.invokeMethod('kinds', {'ids': Int64List.fromList(ids)});
    return r == null ? const [] : List<int>.from(r as List);
  }

  /// Every video: ids, dates and lengths (ms), and whether the app may read videos.
  static Future<({List<int> ids, List<int> dates, List<int> durations, bool access})> videos() async {
    final m = await _ch.invokeMethod<Map>('videos') ?? const {};
    return (
      ids: List<int>.from(m['ids'] as List? ?? const []),
      dates: List<int>.from(m['dates'] as List? ?? const []),
      durations: List<int>.from(m['durations'] as List? ?? const []),
      access: m['access'] == true,
    );
  }

  static Future<Uint8List?> videoFrame(int id, int ms, int max) =>
      _ch.invokeMethod<Uint8List>('videoFrame', {'id': id, 'ms': ms, 'max': max});

  static Future<void> playVideo(int id, int ms) => _ch.invokeMethod('playVideo', {'id': id, 'ms': ms});

  static Future<bool> requestVideoAccess() async => await _ch.invokeMethod<bool>('requestVideoAccess') ?? false;

  /// "Not this; it is [label]" for a photo found by [query].
  static Future<void> correct(
    int id,
    String query,
    List<Int32List> queryTokens,
    String label,
    List<Int32List> labelTokens,
  ) => _ch.invokeMethod('correct', {
    'id': id,
    'query': query,
    'queryTokens': queryTokens,
    'label': label,
    'labelTokens': labelTokens,
  });

  static Future<Map> learning() async => await _ch.invokeMethod<Map>('learning') ?? const {};
  static Future<void> removeCorrection(int id, String query) =>
      _ch.invokeMethod('removeCorrection', {'id': id, 'query': query});
  static Future<void> setLayer(bool on) => _ch.invokeMethod('setLayer', {'on': on});
  static Future<void> trainNow() => _ch.invokeMethod('trainNow');

  static Future<void> music(bool on, {String asset = 'assets/audio/story.ogg'}) =>
      _ch.invokeMethod('music', {'on': on, 'asset': asset}).catchError((_) => null);
  static Future<void> setMemories(bool on) => _ch.invokeMethod('setMemories', {'on': on});
  static Future<String?> pendingAction() => _ch.invokeMethod<String>('pendingAction');

  /// Called when a notification is tapped while the app is open.
  static void onAction(void Function(String action) f) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) f(call.arguments as String);
      return null;
    });
  }

  /// Hebrew speech to text through Android's own recogniser. Returns null
  /// when the phone has none, '' when nothing was heard.
  static Future<String?> listen() => _ch.invokeMethod<String>('listen');

  /// People found in the photos: see PeopleSummary.from.
  static Future<Map> people() async => await _ch.invokeMethod<Map>('people') ?? const {};
  static Future<void> nameGroup(String id, String name) => _ch.invokeMethod('nameGroup', {'id': id, 'name': name});
  static Future<void> answerSame(String group, String person, bool same) =>
      _ch.invokeMethod('answerSame', {'group': group, 'person': person, 'same': same});
  static Future<void> notHim(String person, int photo) => _ch.invokeMethod('notHim', {'person': person, 'id': photo});
  static Future<void> notInGroup(String group, List<int> ids) =>
      _ch.invokeMethod('notInGroup', {'group': group, 'ids': Int64List.fromList(ids)});
  static Future<void> notHimAll(String person, List<int> ids) =>
      _ch.invokeMethod('notHimAll', {'person': person, 'ids': Int64List.fromList(ids)});
  static Future<void> forgetPerson(String person) => _ch.invokeMethod('forgetPerson', {'person': person});

  /// "This is [person]": gives the face in each photo to them by hand (the
  /// face at [box] when given). Returns how many photos had a face.
  static Future<int> assignPerson(String person, List<int> ids, {List<double>? box}) async =>
      await _ch.invokeMethod<int>('assignPerson', {'person': person, 'ids': Int64List.fromList(ids), 'box': ?box}) ?? 0;
  static Future<Uint8List?> faceCrop(int photo, List<double> box, int size) =>
      _ch.invokeMethod<Uint8List>('faceCrop', {'id': photo, 'box': Float32List.fromList(box), 'size': size});

  static Future<bool> requestLocation() async => await _ch.invokeMethod<bool>('requestLocation') ?? false;
  static Future<Ranked> similar(int id) async => _ranked(await _ch.invokeMethod('similar', {'id': id}));

  static Future<void> copy(int id) => _ch.invokeMethod('copy', {'id': id});

  /// Saves [png] to the gallery (Pictures/Kinsight) and opens the share sheet.
  static Future<bool> saveAndShareImage(List<int> png, String name) async =>
      await _ch.invokeMethod<bool>('saveAndShareImage', {'png': Uint8List.fromList(png), 'name': name}) ?? false;

  /// Saves a backup file where the user chooses; the answer says what is in it, or why not.
  static Future<Map> backupSave() async => await _ch.invokeMethod<Map>('backupSave') ?? const {'cancelled': true};

  /// Restores a backup file the user picks; the answer says what came back, or why not.
  static Future<Map> backupRestore() async => await _ch.invokeMethod<Map>('backupRestore') ?? const {'cancelled': true};

  static Future<void> share(List<int> ids) => _ch.invokeMethod('share', {'ids': Int64List.fromList(ids)});
  static Future<bool> open(int id) async => await _ch.invokeMethod<bool>('open', {'id': id}) ?? false;

  static Future<String?> getPref(String key) => _ch.invokeMethod<String>('getPref', {'key': key});
  static Future<void> setPref(String key, String value) => _ch.invokeMethod('setPref', {'key': key, 'value': value});
  static Future<String> version() async => await _ch.invokeMethod<String>('version') ?? '';
}
