@Tags(['screens'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/gift.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/theme.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Bricolage');
    for (final w in [
      '400Regular',
      '500Medium',
      '600SemiBold',
      '700Bold',
      '800ExtraBold',
    ]) {
      loader.addFont(rootBundle.load('assets/fonts/BricolageGrotesque_$w.ttf'));
    }
    await loader.load();
  });

  for (final xmas in [true, false]) {
    testWidgets('gave ${xmas ? 'jul' : 'normal'}', (tester) async {
      forceLanguage(danish: true);
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold();
            },
          ),
        ),
      );
      showGiftSurprise(
        ctx,
        name: 'Christoffer',
        now: DateTime(2026, xmas ? 12 : 6, 1),
      );
      var t = 0;
      for (final ms in [450, 1200, 1700, 2100, 2600, 3500, 4200, 6000]) {
        await tester.pump(Duration(milliseconds: ms - t));
        t = ms;
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('out/gift_${xmas ? 'jul' : 'normal'}_$ms.png'),
        );
      }
    });
  }
}
