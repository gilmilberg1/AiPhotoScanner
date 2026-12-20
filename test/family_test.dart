import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/family.dart';
import 'package:photosearch/src/family_map.dart';
import 'package:photosearch/src/family_view.dart';
import 'package:photosearch/src/people.dart';

void main() {
  test('explicit facts, optional parentage and stable refusals', () {
    final f = Family.decode('{"me":"me","ties":[]}')
        .edit('me', 'bro', Kin.sibling)
        .edit('me', 'mum', Kin.child)
        .edit('mum', 'gran', Kin.child)
        .edit('me', 'wife', Kin.partner)
        .edit('kid', 'wife', Kin.child);
    expect(f.suggestions(), unorderedEquals([('mum', 'bro'), ('me', 'kid')]));
    expect(f.relatives('me')['gran'], Kin.grandparent);
    expect(f.relatives('me')['kid'], isNull);
    expect(Family.decode(f.decline('mum', 'bro').encode()).suggestions(), [('me', 'kid')]);
    final family = f.edit('me', 'kid', Kin.parent).edit('mum', 'bro', Kin.parent);
    expect(family.relatives('bro')['kid'], Kin.niece);
    expect(family.relatives('kid')['bro'], Kin.aunt);
    expect(family.relatives('mum')['kid'], Kin.grandchild);
    expect(family.relatives('wife')['mum'], isNull);
    expect(family.edit('me', 'kid', null).suggestions(), isEmpty);
  });
  test('heart junctions, shared stem and collapsed grandparents', () {
    final f = const Family()
        .edit('a', 'b', Kin.partner)
        .edit('a', 'c', Kin.parent)
        .edit('b', 'c', Kin.parent)
        .edit('d', 'a', Kin.parent)
        .edit('e', 'd', Kin.parent);
    FamilyMap scene(Set<String> open) =>
        FamilyMap(f, ['a', 'b', 'c', 'd', 'e'], 'a', open, false, const Size(360, 500));
    final m = scene({});
    expect(m.points.containsKey('e'), isFalse);
    expect(scene({'d'}).points.containsKey('e'), isTrue);
    final middle = (m.points['a']! + m.points['b']!) / 2;
    expect(m.hearts[middle], rose);
    expect(m.hit(middle), [('a', 'b')]);
    final fork = m.hearts.keys.singleWhere((p) => m.hearts[p] == violet);
    expect(fork.dx, middle.dx);
    expect(m.hit(fork), unorderedEquals([('a', 'c'), ('b', 'c')]));
    expect(m.sizes['c']!, greaterThan(m.sizes['d']!));
  });
  test('reciprocal relations, generation constraints and persistence', () {
    for (final k in Kin.values) {
      final family = Family.decode(const Family().identify('b').edit('a', 'b', k).encode());
      expect(family.me, 'b');
      expect(family.relation('b', 'a'), k.reverse);
      expect(family.edit('b', 'a', Kin.other).ties.length, 1);
      expect(family.edit('b', 'a', null).ties, isEmpty);
    }
    final f = const Family().edit('b', 'c', Kin.parent).edit('a', 'b', Kin.parent).edit('a', 'x', Kin.partner);
    expect(f.levels(), {'a': 0, 'x': 0, 'b': 1, 'c': 2});
    expect(() => f.edit('a', 'a', Kin.partner), throwsArgumentError);
    expect(() => f.edit('c', 'a', Kin.parent), throwsFormatException);
    expect(() => f.edit('c', 'a', Kin.sibling), throwsFormatException);
    expect(f.relation('a', 'c'), isNull);
  });

  testWidgets('hold for self, drag to choose, persist on remount and remove', (tester) async {
    const channel = MethodChannel('photosearch');
    String? raw;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'getPref') return raw;
      if (c.method == 'setPref') raw = c.arguments['value'];
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final people = [
      for (final id in [1, 2]) PersonInfo(id: 'p$id', name: 'Name$id', count: 2, cover: FaceRef(id, []), photos: [id]),
    ];
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FamilyView(people: people, open: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show();
    await tester.longPress(find.text('Name1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('זה אני'));
    await tester.pumpAndSettle();
    expect(Family.decode(raw).me, 'p1');
    Future<void> drag() async {
      final a = tester.getCenter(find.text('Name1'));
      final b = tester.getCenter(find.text('Name2'));
      final g = await tester.startGesture(a);
      await tester.pump(const Duration(milliseconds: 650));
      await g.moveTo(b);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    await drag();
    expect(Family.decode(raw).ties, isEmpty);
    await tester.tap(find.text('Name1 — הורה של Name2'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await show();
    expect(tester.getCenter(find.text('Name1')).dy, lessThan(tester.getCenter(find.text('Name2')).dy));
    await tester.tap(find.text('Name1'));
    await tester.pumpAndSettle();
    expect(find.text('בן או בת'), findsOneWidget);
    await drag();
    await tester.ensureVisible(find.text('הסרת הקשר'));
    await tester.tap(find.text('הסרת הקשר'));
    await tester.pumpAndSettle();
    expect(Family.decode(raw).ties, isEmpty);
  });

  test('reads a tree saved by 1.6.34 and keeps it', () {
    // Exactly what 1.6.34 wrote: no "declined" list yet.
    const saved = '{"me":"p1","ties":[["p2","p1","parent"],["p1","p3","partner"],["p4","p1","sibling"]]}';
    final f = Family.decode(saved);
    expect(f.me, 'p1');
    expect(f.ties.length, 3);
    expect(f.relation('p1', 'p2'), Kin.child);
    expect(f.relation('p3', 'p1'), Kin.partner);
    expect(f.declined, isEmpty);
    final again = Family.decode(f.encode());
    expect(again.me, 'p1');
    expect(again.ties, f.ties);
  });
}
