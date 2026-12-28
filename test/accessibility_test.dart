import 'package:aac_adaptive_poc/main.dart';
import 'package:aac_adaptive_poc/composer_screen.dart';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// A lazily built sliver child can exist outside the visible viewport.
// First materialize it, then center it in its own vertical viewport and
// require a real hit test before sending a pointer event.
Future<void> tapVisibleCard(WidgetTester tester, Finder card) async {
  final scroll = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byWidgetPredicate((w) =>
          w is Scrollable &&
          (w.axisDirection == AxisDirection.down ||
              w.axisDirection == AxisDirection.up))).first;
  await tester.scrollUntilVisible(card, 160, scrollable: scroll);
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(card),
      alignment: 0.5, duration: Duration.zero);
  await tester.pumpAndSettle();
  expect(card.hitTestable(), findsOneWidget,
      reason: 'The card must be reachable by a real pointer tap.');
  await tester.tap(card.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('small screen and large text retain access to base words', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const AdaptiveApp());
    await tester.pumpAndSettle();
    await tapVisibleCard(tester, find.byKey(const ValueKey('board-0')));
    expect(find.text('Acqua'), findsOneWidget);
    expect(find.text('Voglio bere acqua'), findsOneWidget);
    expect(find.byTooltip('Ripeti messaggio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('composer explicit speech, undo and clear', (tester) async {
    final spoken = <String>[];
    await tester.pumpWidget(MaterialApp(home: ComposerScreen(
      profile: const Profile(), store: null,
      onSpeak: (text) async { spoken.add(text); },
    )));
    await tester.pumpAndSettle();
    for (final id in ['core-io', 'core-voglio', 'water']) {
      final word = find.byKey(ValueKey('composer-$id'));
      await tapVisibleCard(tester, word);
    }
    expect(spoken, isEmpty);
    await tester.tap(find.text('Parla'));
    await tester.pumpAndSettle();
    expect(spoken, ['Io voglio acqua']);
    await tester.tap(find.byTooltip('Togli ultima parola'));
    await tester.pumpAndSettle();
    expect(find.text('Io voglio'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancella frase'));
    await tester.pumpAndSettle();
    expect(find.text('Seleziona le parole'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
