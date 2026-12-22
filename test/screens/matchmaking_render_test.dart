@Tags(['screens'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/game_client.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/screens/game_screen.dart';
import 'package:geogaet/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Mascot.clock = () => DateTime(2026, 6, 1);
  setUpAll(() async {
    final loader = FontLoader('Bricolage');
    for (final w in ['400Regular', '600SemiBold', '700Bold', '800ExtraBold']) {
      loader.addFont(rootBundle.load('assets/fonts/BricolageGrotesque_$w.ttf'));
    }
    await loader.load();
  });

  testWidgets('ingen modspillere efter 45 s', (tester) async {
    forceLanguage(danish: true);
    tester.view.physicalSize = const Size(390, 844) * 2.5;
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final client = GameClient(name: 'Rasmus', regionId: 'dk')
      ..phase = Phase.matchmaking
      ..waiting = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: GameScreen(client: client),
      ),
    );
    await tester.pump(const Duration(seconds: 46));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Der er ingen andre lige nu'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/r_15_ingen_modspillere_telefon.png'),
    );
  });
}
