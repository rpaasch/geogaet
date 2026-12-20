@Tags(['screens'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  for (final (label, size) in const [
    ('duo_inder', Size(1148, 807)),
    ('duo_ydre', Size(461, 678)),
  ]) {
    testWidgets('forside $label', (tester) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({'name': 'Test'});
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      // Duo'en: kant i højre side på grund af ur-pillen.
      tester.view.padding = const FakeViewPadding(
        top: 60,
        right: 330,
        bottom: 60,
      );
      tester.view.viewPadding = const FakeViewPadding(
        top: 60,
        right: 330,
        bottom: 60,
      );
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const PlonkadonkApp());
      await tester.pump(const Duration(milliseconds: 1500));
      await expectLater(
        find.byType(PlonkadonkApp),
        matchesGoldenFile('out/$label.png'),
      );
    });
  }
}
