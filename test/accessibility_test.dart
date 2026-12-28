import 'package:aac_adaptive_poc/main.dart';
import 'package:aac_adaptive_poc/composer_screen.dart';
import 'package:aac_adaptive_poc/profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('board-0')), 180, scrollable: scroll);
    expect(find.text('Acqua'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('board-0')));
    await tester.pumpAndSettle();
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
    final scroll = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    for (final id in ['core-io', 'core-voglio', 'water']) {
      final word = find.byKey(ValueKey('composer-$id'));
      await tester.scrollUntilVisible(word, 160, scrollable: scroll);
      await tester.tap(word);
      await tester.pumpAndSettle();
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
