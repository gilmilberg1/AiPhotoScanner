import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/when_where.dart';

void main() {
  final now = DateTime(2026, 12, 19, 18, 0);
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  test('sea last summer', () {
    final w = parseWhenWhere('ים בקיץ שעבר', now: now);
    expect(w.rest, 'ים');
    expect(at(w.ranges[0]), DateTime(2026, 6, 1));
    expect(at(w.ranges[1]), DateTime(2026, 9, 1));
    expect(w.label, 'קיץ 2026');
  });

  test('last winter spans the new year', () {
    final w = parseWhenWhere('גשם בחורף שעבר', now: now);
    expect(w.rest, 'גשם');
    expect(at(w.ranges[0]), DateTime(2025, 12, 1));
    expect(at(w.ranges[1]), DateTime(2026, 3, 1));
  });

  test('cake near home', () {
    final w = parseWhenWhere('עוגה ליד הבית', now: now);
    expect(w.rest, 'עוגה');
    expect(w.ranges, isEmpty);
    expect(w.place!.kind, 'home');
    expect(w.toFilter()!['place'], 'home');
  });

  test('a season with no year means every year', () {
    final w = parseWhenWhere('בקיץ', now: now);
    expect(w.rest, '');
    expect(w.ranges.length, greaterThan(20));
    expect(w.label, contains('כל השנים'));
  });

  test('month and year', () {
    final w = parseWhenWhere('יום הולדת באוגוסט 2024', now: now);
    expect(w.rest, 'יום הולדת');
    expect(at(w.ranges[0]), DateTime(2024, 8, 1));
    expect(at(w.ranges[1]), DateTime(2024, 9, 1));
  });

  test('bare year and yesterday', () {
    expect(at(parseWhenWhere('חתונה ב-2023', now: now).ranges[0]), DateTime(2023, 1, 1));
    final y = parseWhenWhere('תמונות מאתמול', now: now);
    expect(y.rest, '');
    expect(at(y.ranges[0]), DateTime(2026, 12, 18));
    expect(at(y.ranges[1]), DateTime(2026, 12, 19));
  });

  test('last week starts on Sunday', () {
    final w = parseWhenWhere('בשבוע שעבר', now: now); // Saturday the 19th
    expect(at(w.ranges[0]), DateTime(2026, 12, 6));
    expect(at(w.ranges[1]), DateTime(2026, 12, 13));
  });

  test('towns, abroad and the Dead Sea', () {
    final t = parseWhenWhere('חוף בתל אביב', now: now);
    expect(t.rest, 'חוף');
    expect(t.place!.label, 'תל אביב');
    final b = parseWhenWhere('ים בבת ים', now: now);
    expect(b.rest, 'ים');
    expect(b.place!.label, 'בת ים');
    final a = parseWhenWhere('טיול בחו״ל בשנה שעברה', now: now);
    expect(a.place!.kind, 'abroad');
    expect(a.rest, 'טיול');
    expect(at(a.ranges[0]), DateTime(2025, 1, 1));
  });

  test('plain searches are left alone', () {
    for (final q in ['פרלינים', 'ים', 'כלב על הספה', 'מארז מתנה', 'שקיעה']) {
      final w = parseWhenWhere(q, now: now);
      expect(w.filters, isFalse, reason: q);
      expect(w.rest, q);
    }
  });

  test('a year ago is a window around that date', () {
    final w = parseWhenWhere('לפני שנה', now: now);
    expect(at(w.ranges[0]).isBefore(DateTime(2025, 12, 19)), isTrue);
    expect(at(w.ranges[1]).isAfter(DateTime(2025, 12, 19)), isTrue);
  });
}
