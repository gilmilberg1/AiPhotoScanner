import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picquery_app/main.dart';
import 'package:picquery_app/src/engine/api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'ready') return false;
      if (call.method == 'scan') return [0, [], 0];
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));
  testWidgets('first launch does not scan or download', (tester) async {
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(find.text('בחר תיקייה'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(TextField))),
      TextDirection.rtl,
    );
    expect(calls, ['gallery', 'info', 'ready']);
    expect(find.text('גישה לתמונות'), findsOneWidget);
  });
  for (final partial in [false, true]) {
    testWidgets('grant triggers image scan, partial=$partial', (tester) async {
      messenger.setMockMethodCallHandler(bridge, (call) async {
        calls.add(call.method);
        if (call.method == 'gallery') {
          expect(call.arguments, true);
          return true;
        }
        if (call.method == 'info')
          return [
            partial ? 'תמונות שנבחרו' : 'כל התמונות',
            '',
            true,
            true,
            partial,
          ];
        if (call.method == 'scan') return [0, [], 0];
        return false;
      });
      await tester.pumpWidget(const PhotoSearch());
      await tester.pumpAndSettle();
      expect(calls, ['gallery', 'info', 'scan', 'status', 'ready']);
      expect(
        find.text('שינוי בחירת התמונות'),
        partial ? findsOneWidget : findsNothing,
      );
    });
  }
  testWidgets('existing index opens without rescan', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      calls.add(call.method);
      if (call.method == 'info')
        return ['כל התמונות', 'נסרקו 5 מתוך 5', false, true, false];
      return false;
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(calls, ['gallery', 'info', 'ready']);
    expect(find.text('נסרקו 5 מתוך 5'), findsOneWidget);
  });
  test('Hebrew and mixed input cannot bypass missing translator', () async {
    for (final q in ['חתול על ספה', 'מכונית לבנה בחניה', 'חתול on sofa']) {
      await expectLater(searchLocal(q), throwsA(isA<PlatformException>()));
    }
    expect(calls, ['ready', 'ready', 'ready']);
  });
  test('empty folder finishes without loading the models', () async {
    final events = <String>[];
    await Scan().run(events.add);
    expect(events.last, contains('ריקה'));
    expect(calls, ['scan', 'status']);
  });
  testWidgets('permission loss clears the folder on startup', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      throw PlatformException(code: 'permission');
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    expect(find.textContaining('נשללה'), findsOneWidget);
    expect(find.text('בחר תיקייה'), findsOneWidget);
  });
  testWidgets('failed opt-in download offers retry', (tester) async {
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'download') throw PlatformException(code: 'model');
      return null;
    });
    await tester.pumpWidget(const PhotoSearch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('הורדת מודל לעברית'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ההורדה נכשלה'), findsOneWidget);
    expect(find.text('הורדת מודל לעברית'), findsOneWidget);
  });
  test('cancel while enumerating stops before inference', () async {
    final scan = Scan();
    final events = <String>[];
    final running = scan.run(events.add);
    scan.cancel();
    await running;
    expect(calls, ['scan', 'cancel']);
    expect(events.single, contains('הופסקה'));
  });
}
