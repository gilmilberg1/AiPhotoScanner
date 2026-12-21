import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/senses.dart';

void main() {
  test('a word with several meanings offers them', () {
    final s = sensesOf('עכבר');
    expect(s.map((x) => x.$1), contains('עכבר מחשב'));
    expect(s.length, 2);
    expect(sensesOf('העכבר'), s);
  });
  test('a plain word or a full phrase offers none', () {
    expect(sensesOf('ים'), isEmpty);
    expect(sensesOf('עכבר מחשב'), isEmpty);
    expect(sensesOf('כלב בים'), isEmpty);
  });
}
