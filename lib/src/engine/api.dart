import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'ort_engine.dart';

const bridge = MethodChannel('local');
Future<T> local<T>(String method, [dynamic data]) async =>
    (await bridge.invokeMethod<T>(method, data)) as T;

Future<void> prepare() async {
  final engine = OrtEngine.instance;
  if (!engine.clipLoaded) {
    final files = await local<List>('models');
    await engine.loadClipModels(
      force: false,
      textModelPath: files[0],
      visualModelPath: files[1],
    );
  }
}

class Scan {
  bool stopped = false;
  void cancel() {
    stopped = true;
    bridge.invokeMethod('cancel');
  }

  Future<void> run(void Function(String) update) async {
    final list = await local<List>('scan');
    if (list.isEmpty || stopped) {
      update('הסריקה הופסקה');
      return;
    }
    final total = list[0] as int;
    final todo = list[1] as List;
    int done = total - todo.length;
    int skipped = list[2];
    String status() => 'נסרקו $done מתוך $total  ·  דולגו $skipped';
    update(status());
    if (todo.isNotEmpty) await prepare();
    for (final uri in todo) {
      if (stopped) break;
      Uint8List data;
      try {
        data = await local<Uint8List>('tensor', uri);
      } on PlatformException catch (e) {
        if (e.code == 'permission') await local<List>('info');
        skipped++;
        done++;
        update(status());
        continue;
      }
      final vec = await OrtEngine.instance.encodeImage(
        Float32List.view(Uint8List.fromList(data).buffer),
      );
      await bridge.invokeMethod('save', {
        'uri': uri,
        'data': vec.buffer.asUint8List(),
      });
      done++;
      update(status());
    }
    final text = total == 0
        ? 'התיקייה ריקה מתמונות · דולגו $skipped'
        : '${status()}${stopped ? ' · נעצרה' : ''}';
    await bridge.invokeMethod('status', {'text': text, 'pending': stopped});
    update(text);
  }
}

Future<List> searchLocal(String query) async {
  if (RegExp(r'[\u0590-\u05ff\ufb1d-\ufb4f]').hasMatch(query)) {
    if (!await local<bool>('ready')) throw PlatformException(code: 'model');
    query = await local<String>('translate', query);
    if (query.trim().isEmpty) throw PlatformException(code: 'model');
  }
  await prepare();
  final vector = await OrtEngine.instance.encodeText(query);
  return local<List>('rank', vector.buffer.asUint8List());
}
