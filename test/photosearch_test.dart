import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/main.dart';
import 'package:photosearch/src/hebrew.dart';
import 'package:photosearch/src/search.dart';
import 'package:photosearch/src/story.dart';
import 'package:photosearch/src/when_where.dart';
import 'package:photosearch/src/tokenizer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tokenizer matches the MobileCLIP tokenizer', () {
    final tok = ClipTokenizer(
      File('assets/models/clip-merges.txt').readAsStringSync(),
      File('assets/models/clip-vocab.json').readAsStringSync(),
    );
    // Expected ids come from Xenova/mobileclip_s2 tokenizer.json (HF tokenizers).
    const cases = {
      'a photo of chocolate pralines': [49406, 320, 1125, 539, 3820, 766, 526, 2137, 49407],
      'chocolate pralines bonbons': [49406, 3820, 766, 526, 2137, 1871, 42883, 49407],
      'a cat': [49406, 320, 2368, 49407],
      'A Photo of TWO cats, on a couch!': [49406, 320, 1125, 539, 1237, 3989, 267, 525, 320, 12724, 256, 49407],
      'gift box': [49406, 2733, 2063, 49407],
      'red car 2024': [49406, 736, 1615, 273, 271, 273, 275, 49407],
      "ice-cream cone's": [49406, 733, 268, 3867, 10266, 568, 49407],
      'hello world': [49406, 3306, 1002, 49407],
      '##': [49406, 15483, 49407],
    };
    cases.forEach((text, ids) {
      test(text, () => expect(tok.encode(text), ids));
    });
    test('pads with 0 to 77', () {
      final t = tok.tokens('a cat');
      expect(t.length, 77);
      expect(t.sublist(0, 4), [49406, 320, 2368, 49407]);
      expect(t.sublist(4).every((x) => x == 0), isTrue);
    });
    test('long text is cut and still ends with the end token', () {
      final t = tok.encode(List.filled(100, 'cat').join(' '));
      expect(t.length, 77);
      expect(t.last, ClipTokenizer.end);
    });
  });

  group('Hebrew glossary', () {
    test('pralines', () {
      final g = glossary('פרלינים');
      expect(g.complete, isTrue);
      expect(g.english, contains('praline'));
    });
    test('prefixes and phrases', () {
      expect(glossary('מארז מתנה').english, 'gift box');
      expect(glossary('והפרלינים').english, contains('praline'));
      expect(glossary('טראפלים').english, 'chocolate truffles');
      expect(glossary('שוקולד מריר').english, 'dark chocolate');
    });
    test('unknown word is incomplete', () {
      expect(glossary('זרבובית ישנה').complete, isFalse);
    });
    test('dictionary: words with two meanings and word order', () {
      expect(glossary('קלפים').english, 'playing cards');
      expect(glossary('הקלפים').english, 'playing cards');
      expect(glossary('כרטיס אשראי').english, 'credit card');
      expect(glossary('תעודת זהות').english, contains('identity card'));
      expect(glossary('תינוק ישן').english, 'sleeping baby');
      expect(glossary('שולחן ישן').english, 'old table');
      expect(glossary('חתלתול ישן').english, 'kitten sleeping');
      expect(glossary('מפה של העיר').english, 'map city');
      expect(glossary('כלב שחור').english, 'black dog');
      expect(glossary('ילדים בים').english, 'children sea');
      expect(glossary('בננות').english, 'bananas');
      expect(glossary('והתפוזים').english, 'oranges');
      expect(glossary('קלפים על השולחן').complete, isTrue);
    });
  });

  group('query building', () {
    test('English passes through', () async {
      final q = await buildQuery('red car', (_) async => fail('no translation'));
      expect(q.phrases, ['red car']);
    });
    test('glossary words do not need the translator', () async {
      final q = await buildQuery('פרלינים', (_) async => throw Exception('offline'));
      expect(q.phrases.single, contains('praline'));
    });
    test('translator only for the words the dictionary lacks', () async {
      final q = await buildQuery(
        'קלפים ליד זרבובית',
        (t) async => t == 'זרבובית' ? 'nozzle' : 'Klafim next to a nozzle',
      );
      expect(q.phrases.first, 'playing cards next to nozzle');
      expect(q.phrases, contains('Klafim next to a nozzle'));
      expect(q.phrases.last, 'playing cards');
    });
    test('server asked once for the whole text; single words only from the phone', () async {
      final asked = <String>[];
      final q = await buildQuery(
        'קלפים ליד זרבובית',
        (t) async {
          asked.add(t);
          return 'playing cards next to a faucet';
        },
        word: (t) async => throw Exception('not kept'),
      );
      expect(asked, ['קלפים ליד זרבובית']);
      expect(q.phrases, contains('playing cards next to a faucet'));
      expect(needsTranslation('קלפים ליד זרבובית'), isTrue);
      expect(needsTranslation('קלפים'), isFalse);
    });
    test('nothing to search with', () async {
      expect(() => buildQuery('זרבובית', (_) async => throw Exception('offline')), throwsA(isA<TranslatorNotReady>()));
    });
    test('prompts include a photo-of caption', () {
      expect(promptsFor(const Query(['dog'])), ['dog', 'a photo of dog']);
    });
  });

  test('strong matches', () {
    expect(strongCount([0.31, 0.30, 0.28, 0.25, 0.12]), 4);
    expect(strongCount([0.29, 0.26, 0.23, 0.2]), 3);
    expect(strongCount([0.17, 0.16]), 0);
    expect(strongCount([0.15, 0.14]), 0);
    expect(strongCount([]), 0);
    expect(strongCount([0.95, 0.85, 0.7], similar: true), 2);
  });

  testWidgets('home screen shows photos and the scan progress', (tester) async {
    const ch = MethodChannel('photosearch');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      switch (call.method) {
        case 'access':
          return 'full';
        case 'photos':
          return Int64List.fromList([1, 2, 3]);
        case 'scanState':
          return {'running': true, 'total': 4305, 'done': 1200, 'indexed': 1200};
        case 'thumb':
          return null;
        default:
          return null;
      }
    });
    const ev = MethodChannel('photosearch/scan');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ev, (call) async {
      if (call.method == 'listen') {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'photosearch/scan',
          const StandardMethodCodec().encodeSuccessEnvelope({
            'running': true,
            'total': 4305,
            'done': 1200,
            'indexed': 1200,
          }),
          (_) {},
        );
      }
      return null;
    });
    await tester.pumpWidget(const PhotoSearchApp());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('1,200 מתוך 4,305'), findsOneWidget);
    expect(find.byType(GestureDetector), findsWidgets);
  });

  test('place names from where a photo was taken', () {
    expect(placeName(32.08, 34.78), 'תל אביב');
    expect(placeName(31.77, 35.21), 'ירושלים');
    expect(placeName(30.9, 34.9), 'בארץ');
    expect(placeName(48.85, 2.35), 'בחו"ל');
    expect(placeName(double.nan, 34.7), isNull);
  });

  test('a story picks photos spread over the whole set', () {
    final ids = List<int>.generate(100, (i) => i);
    final s = spread(ids, 5);
    expect(s, [0, 25, 50, 74, 99]);
    expect(spread([1, 2, 3], 5), [1, 2, 3]);
  });
}
