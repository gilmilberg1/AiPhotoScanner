import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/family.dart';
import 'package:photosearch/src/family_view.dart';
import 'package:photosearch/src/people.dart';

void main() {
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
}
