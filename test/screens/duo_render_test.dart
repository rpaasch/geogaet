@Tags(['screens'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Ingen julesne i tests (uendelig animation).
  Mascot.clock = () => DateTime(2026, 6, 1);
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

  for (final (label, size, scale) in const [
    ('duo_inder', Size(918, 646), 1.0),
    ('pixel_fold', Size(841, 701), 1.0),
    ('duo_ydre', Size(461, 678), 1.0),
  ]) {
    testWidgets('forside $label', (tester) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({
        'name': 'Test',
        'asked_name': true,
      });
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      // Duo'en: kant i højre side på grund af ur-pillen.
      tester.view.padding = const FakeViewPadding(
        top: 60,
        right: 275,
        bottom: 60,
      );
      tester.view.viewPadding = const FakeViewPadding(
        top: 60,
        right: 275,
        bottom: 60,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const PlonkadonkApp());
      await tester.pump(const Duration(milliseconds: 1500));
      await expectLater(
        find.byType(PlonkadonkApp),
        matchesGoldenFile('out/$label.png'),
      );
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
