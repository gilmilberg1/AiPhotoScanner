// The Android side: photo library, the on-device models, the index and the
// share/copy/open actions. Everything here stays on the phone.

import 'dart:typed_data';

import 'package:flutter/services.dart';

const _ch = MethodChannel('photosearch');
const _scan = EventChannel('photosearch/scan');

class Ranked {
  const Ranked(this.ids, this.scores);
  final List<int> ids;
  final List<double> scores;
  static const empty = Ranked([], []);
}

class ScanState {
  const ScanState({
    this.running = false,
    this.total = 0,
    this.done = 0,
    this.skipped = 0,
    this.indexed = 0,
    this.error,
  });

  factory ScanState.from(Map m) => ScanState(
    running: m['running'] == true,
    total: (m['total'] as num?)?.toInt() ?? 0,
    done: (m['done'] as num?)?.toInt() ?? 0,
    skipped: (m['skipped'] as num?)?.toInt() ?? 0,
    indexed: (m['indexed'] as num?)?.toInt() ?? 0,
    error: m['error'] as String?,
  );

  final bool running;
  final int total, done, skipped, indexed;
  final String? error;
  double? get fraction => total == 0 ? null : done / total;
}

Ranked _ranked(Object? r) {
  final m = r as Map;
  return Ranked(
    List<int>.from(m['ids'] as List),
    List<double>.from(m['scores'] as List),
  );
}

class Native {
  static Future<String> access() async =>
      await _ch.invokeMethod<String>('access') ?? 'none';
  static Future<String> requestAccess() async =>
      await _ch.invokeMethod<String>('requestAccess') ?? 'none';
  static Future<void> openSettings() => _ch.invokeMethod('openSettings');

  static Future<List<int>> photos() async =>
      List<int>.from(await _ch.invokeMethod('photos') as List);
  static Future<Uint8List?> thumb(int id, int size) =>
      _ch.invokeMethod<Uint8List>('thumb', {'id': id, 'size': size});
  static Future<Uint8List?> image(int id, int max) =>
      _ch.invokeMethod<Uint8List>('image', {'id': id, 'max': max});
  static Future<Map> info(int id) async =>
      await _ch.invokeMethod<Map>('info', {'id': id}) ?? const {};

  static Future<void> startScan() => _ch.invokeMethod('startScan');
  static Future<void> stopScan() => _ch.invokeMethod('stopScan');
  static Future<ScanState> scanState() async =>
      ScanState.from(await _ch.invokeMethod<Map>('scanState') ?? const {});
  static Stream<ScanState> scanUpdates() =>
      _scan.receiveBroadcastStream().map((e) => ScanState.from(e as Map));

  static Future<bool> translatorReady() async =>
      await _ch.invokeMethod<bool>('translatorReady') ?? false;
  static Future<String> translate(String text) async =>
      await _ch.invokeMethod<String>('translate', {'text': text}) ?? '';

  static Future<Ranked> searchText(List<Int32List> tokens) async =>
      _ranked(await _ch.invokeMethod('searchText', {'tokens': tokens}));
  static Future<Ranked> similar(int id) async =>
      _ranked(await _ch.invokeMethod('similar', {'id': id}));

  static Future<void> copy(int id) => _ch.invokeMethod('copy', {'id': id});
  static Future<void> share(List<int> ids) =>
      _ch.invokeMethod('share', {'ids': Int64List.fromList(ids)});
  static Future<bool> open(int id) async =>
      await _ch.invokeMethod<bool>('open', {'id': id}) ?? false;

  static Future<String?> getPref(String key) =>
      _ch.invokeMethod<String>('getPref', {'key': key});
  static Future<void> setPref(String key, String value) =>
      _ch.invokeMethod('setPref', {'key': key, 'value': value});
  static Future<String> version() async =>
      await _ch.invokeMethod<String>('version') ?? '';
}
