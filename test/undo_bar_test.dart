import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/undo_bar.dart';

void main() {
  testWidgets('an undo message counts down five seconds and then goes', (tester) async {
    var undone = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => ScaffoldMessenger.of(c).showSnackBar(undoBar('האנשים הוסתרו', () => undone++)),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('האנשים הוסתרו'), findsOneWidget);
    expect(find.byType(CountdownRing), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2200));
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.text('ביטול'));
    expect(undone, 1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('האנשים הוסתרו'), findsNothing, reason: 'it must leave by itself');
  });
}
