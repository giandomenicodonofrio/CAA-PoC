import 'package:aac_adaptive_poc/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('manual compact and help retain access to all choices', (tester) async {
    await tester.pumpWidget(const AdaptiveApp());
    await tester.pump();
    expect(find.text('Acqua'), findsOneWidget);
    await tester.tap(find.text('Poche parole'));
    await tester.pump();
    expect(find.text('Troppo rumore'), findsOneWidget);
    await tester.tap(find.text('Tutte le parole'));
    await tester.pump();
    expect(find.text('Acqua'), findsOneWidget);
    await tester.tap(find.text('Parla per me'));
    await tester.pump();
    expect(find.text('Riproduci messaggio'), findsOneWidget);
    await tester.tap(find.text('Tutte le parole'));
    await tester.pump();
    expect(find.text('Acqua'), findsOneWidget);
  });
}
