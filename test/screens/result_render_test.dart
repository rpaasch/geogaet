@Tags(['screens'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/game_client.dart';
import 'package:geogaet/screens/game_screen.dart';
import 'package:geogaet/theme.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(
      Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
    );
  }
  await loader.load();
}

GameClient _client({
  required bool multi,
  required int myPoints,
  required double km,
}) {
  final c = GameClient(name: 'Rasmus', regionId: 'dk')
    ..phase = Phase.result
    ..playerId = '1'
    ..roundIndex = 1
    ..roundTotal = 3
    ..truthLat = 55.7
    ..truthLng = 12.5
    ..nextAt = DateTime.now().add(const Duration(seconds: 8))
    ..results = [
      GuessResult('1', 'Rasmus', 55.69, 12.49, km, myPoints, 9336),
      if (multi) GuessResult('2', 'Maja', 55.6, 12.3, 18.4, 2140, 6120),
      if (multi) GuessResult('3', 'Villa', null, null, null, 0, 3010),
    ];
  return c;
}

void main() {
  setUpAll(() async {
    await _font('Bricolage', [
      for (final w in [
        '400Regular',
        '500Medium',
        '600SemiBold',
        '700Bold',
        '800ExtraBold',
      ])
        'assets/fonts/BricolageGrotesque_$w.ttf',
    ]);
    final root = Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter';
    await _font('MaterialIcons', [
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  for (final (name, multi, pts, km) in [
    ('alene', false, 4582, 0.1),
    ('flere', true, 4582, 0.1),
    ('daarligt', false, 340, 62.0),
  ]) {
    testWidgets('resultat $name', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          debugShowCheckedModeBanner: false,
          home: GameScreen(
            client: _client(multi: multi, myPoints: pts, km: km),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/resultat_$name.png'),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
