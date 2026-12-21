import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('photosearch');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final prefs = <String, String>{};
  setUp(() {
    prefs.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments;
      if (call.method == 'setPref') {
        prefs[args['key']] = args['value'];
        return true;
      }
      if (call.method == 'delete') {
        return {
          'deleted': [2],
          'bytes': 500,
        };
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('whole day selection preserves other days and exits when empty', () {
    final m = AppModel()
      ..toggleGroup([1, 2])
      ..toggleGroup([3])
      ..toggleGroup([1, 2]);
    expect(m.selected, {3});
    expect(m.selecting, isTrue);
    m.toggleGroup([3]);
    expect(m.selecting, isFalse);
  });
  test('only confirmed deletions leave albums, favorites and parallel gallery dates', () async {
    final m = AppModel()
      ..gallery = [1, 2, 3]
      ..galleryDates = [100, 200, 300];
    m.albums['trip'] = {1, 2, 3};
    m.toggleFavorites([1, 2]);
    await m.deletePhotos([1, 2]);
    expect(m.gallery, [1, 3]);
    expect(m.galleryDates, [100, 300]);
    expect(m.favorites, {1});
    expect(m.albums['trip'], {1, 3});
    await Future<void>.delayed(Duration.zero);
    expect(jsonDecode(prefs['collections.v1']!)['albums']['trip'], [1, 3]);
  });
  test('pins survive recent history rotation until removed', () async {
    final m = AppModel()..pin('ים');
    for (int i = 0; i < 12; i++) {
      m.remember('ים $i');
    }
    expect(m.pins, contains('ים'));
    expect(m.recent.length, 8);
    m.forgetSearch('ים');
    expect(m.pins, isEmpty);
  });

  test('full selection and cancelled deletion keep unconfirmed photos selected', () async {
    final calls = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'delete') return null;
      final ids = List<int>.from(call.arguments['ids']);
      calls.add(ids.length);
      return {'deleted': calls.length == 1 ? ids : <int>[], 'bytes': 0};
    });
    final all = List.generate(4501, (i) => i);
    final m = AppModel()
      ..gallery = all
      ..toggleGroup(all);
    expect(m.selected.length, 4501);
    final result = await m.deletePhotos(m.selected.toList());
    expect(calls, [2000, 2000]);
    expect(result.ids.length, 2000);
    expect(m.selected, all.skip(2000).toSet());
    expect(m.gallery, all.skip(2000).toList());
    m.toggleGroup(m.gallery);
    expect(m.selecting, isFalse);
  });
}
