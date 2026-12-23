import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/family.dart';
import 'package:photosearch/src/nasi.dart';
import 'package:photosearch/src/family_map.dart';
import 'package:photosearch/src/family_view.dart';
import 'package:photosearch/src/people.dart';

void main() {
  testWidgets('designation survives remount, follows zoom, links new people and leaves family intact', (tester) async {
    const channel = MethodChannel('photosearch');
    // p3 is p1's sibling: only family shows in the family tab.
    final raw = const Family(me: 'p1').edit('p1', 'p3', Kin.sibling).encode();
    final prefs = {Family.key: raw};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'getPref') return prefs[c.arguments['key']];
      if (c.method == 'setPref') prefs[c.arguments['key']] = c.arguments['value'];
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    String? opened;
    Future<void> show(int n) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FamilyView(
              people: [
                for (int i = 1; i <= n; i++)
                  PersonInfo(id: 'p$i', name: 'Name$i', count: 1, cover: FaceRef(i, []), photos: [i]),
              ],
              open: (a) => opened = a.id,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> finish() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await show(2);
    // Name2 has no family tie, so it is made head of the generation from the
    // people tab, which saves the same setting.
    expect(find.text('Name2'), findsNothing);
    prefs[nasiKey] = 'p2';
    await tester.pumpWidget(const SizedBox());
    await show(2);
    expect(find.text('נשיא הדור'), findsOneWidget);
    await tester.tap(find.text('נשיא הדור'));
    expect(opened, 'p2');
    await show(3);
    NasiLight rays() =>
        tester.widget<CustomPaint>(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is NasiLight)).painter
            as NasiLight;
    expect(rays().map.points.keys, unorderedEquals(['p1', 'p3']));
    final portrait = find.byKey(const ValueKey('nasi-wave'));
    final start = tester.getCenter(portrait);
    expect(rays().wave.value, 0);
    await tester.tap(find.text('Name3'));
    await finish();
    expect(rays().map.root, 'p3');
    expect(rays().wave.value, 0);
    await tester.tap(portrait);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(rays().wave.value, closeTo(.2, .001));
    await tester.pump(const Duration(milliseconds: 3999));
    expect(rays().wave.isAnimating, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(rays().wave.value, 1.0); // The painter is idle at exactly five seconds.
    // Flutter marks its simulation complete on the first tick past the end.
    await tester.pump(const Duration(milliseconds: 16));
    expect(rays().wave.isCompleted, isTrue);
    await tester.tap(find.text('Name1'));
    await finish();
    expect(rays().map.root, 'p1');
    expect(rays().wave.isAnimating, isFalse);
    final before = rays().endpoint('p3');
    rays().camera.value = Matrix4.identity()
      ..translateByDouble(3, 4, 0, 1)
      ..scaleByDouble(1.2, 1.2, 1, 1);
    await tester.pump();
    expect(rays().endpoint('p3').dx, closeTo(before.dx * 1.2 + 3, .001));
    expect(tester.getCenter(portrait), start);
    await tester.longPress(portrait);
    await finish();
    await tester.tap(find.text('הסרת הסימון ״נשיא הדור״'));
    await finish();
    expect(prefs[Family.key], raw);
    expect(prefs[nasiKey], '');
    // No longer the head of the generation and with no family tie, Name2
    // stays in the people tab only.
    expect(find.text('Name2'), findsNothing);
  });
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
    expect(m.points.keys, unorderedEquals(['a', 'b', 'c']));
    expect(m.branches, contains('a'));
    expect(scene({'a'}).points.containsKey('d'), isTrue);
    expect(scene({'a'}).points.containsKey('e'), isFalse);
    expect(scene({'a', 'd'}).points.containsKey('e'), isTrue);
    final middle = (m.points['a']! + m.points['b']!) / 2;
    expect(m.hearts[middle], rose);
    expect(m.hit(middle), [('a', 'b')]);
    final fork = m.hearts.keys.singleWhere((p) => m.hearts[p] == violet);
    expect(fork.dx, middle.dx);
    expect(m.hit(fork), unorderedEquals([('a', 'c'), ('b', 'c')]));
    expect(m.sizes['c']!, greaterThan(scene({'a'}).sizes['d']!));
    // No partner or children: folded shows parents and siblings.
    final single = FamilyMap(f, ['a', 'b', 'c', 'd', 'e'], 'c', {}, false, const Size(360, 500));
    expect(single.points.keys, unorderedEquals(['c', 'a', 'b']));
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
    // Nobody in the family yet: only people with a tie show here.
    expect(find.text('Name1'), findsNothing);
    await tester.tap(find.text('זה אני'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('assign-p1')));
    await tester.pumpAndSettle();
    expect(Family.decode(raw).me, 'p1');
    expect(find.text('Name2'), findsNothing);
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

    // Someone not yet in the family is linked from the person's menu.
    await tester.longPress(find.text('Name1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('הגדרת קשר משפחתי'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name2').last);
    await tester.pumpAndSettle();
    expect(Family.decode(raw).ties, isEmpty);
    await tester.ensureVisible(find.text('Name1 — הורה של Name2'));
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
  test('children sit under their own parents, dragged order breaks ties', () {
    var f = const Family().identify('me');
    for (final s in ['z', 'bonz']) {
      f = f.edit('mom', s, Kin.parent);
    }
    f = f.edit('mom', 'me', Kin.parent).edit('me', 'w', Kin.partner);
    for (final k in ['k1', 'k2', 'k3']) {
      f = f.edit('me', k, Kin.parent).edit('w', k, Kin.parent);
    }
    f = f.edit('bonz', 'b1', Kin.parent).edit('z', 'maor', Kin.parent);
    final ids = ['me', 'w', 'mom', 'bonz', 'z', 'k1', 'k2', 'k3', 'b1', 'maor'];
    FamilyMap scene([List<String> order = const []]) =>
        FamilyMap(f, ids, 'me', {}, true, const Size(390, 700), order: order);
    final m = scene();
    double x(FamilyMap m, String id) => m.points[id]!.dx;
    for (final kid in ['maor', 'b1']) {
      final parent = kid == 'maor' ? 'z' : 'bonz';
      final row = ['k1', 'k2', 'k3', 'b1', 'maor'];
      final nearest = row.reduce((a, b) => (x(m, a) - x(m, parent)).abs() < (x(m, b) - x(m, parent)).abs() ? a : b);
      expect(nearest, kid, reason: '$kid should be the child closest to $parent');
    }
    expect((x(m, 'me') - x(m, 'w')).abs(), lessThan(130));
    final dragged = scene(['k3', 'k2', 'k1']);
    expect(x(dragged, 'k3'), lessThan(x(dragged, 'k2')));
    expect(x(dragged, 'k2'), lessThan(x(dragged, 'k1')));
    expect(dragged.relatives, m.relatives);
    // Moving a parent takes the family along: the children follow.
    final left = x(m, 'z') < x(m, 'bonz') ? 'z' : 'bonz';
    final right = left == 'z' ? 'bonz' : 'z';
    final swapped = scene([right, 'mom', 'me', 'w', left]);
    expect(x(swapped, right), lessThan(x(swapped, left)));
    final kidOf = {'z': 'maor', 'bonz': 'b1'};
    expect(x(swapped, kidOf[right]!), lessThan(x(swapped, kidOf[left]!)));
    expect((x(swapped, 'me') - x(swapped, 'w')).abs(), lessThan(130));
  });
  test('a person can leave the tree, other relations stay', () {
    final f = const Family()
        .edit('me', 'friend', Kin.other)
        .edit('mom', 'me', Kin.parent)
        .edit('friend', 'x', Kin.sibling);
    var next = f;
    for (final b in next.neighbors('friend').keys.toList()) {
      next = next.edit('friend', b, null);
    }
    expect(next.neighbors('friend'), isEmpty);
    expect(next.relation('mom', 'me'), Kin.parent);
    expect(Family.decode(next.encode()).ties.length, 1);
  });
}
