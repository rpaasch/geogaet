@Tags(['screens'])
library;

import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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

  for (final (label, size, right) in const [
    ('duo_inder', Size(918, 646), 275.0),
    ('telefon', Size(390, 844), 0.0),
  ]) {
    Future<void> setup(WidgetTester tester) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({
        'name': 'Rasmus',
        'asked_name': true,
        'user_id': 'u1',
        'user_secret': 's',
      });
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      final pad = FakeViewPadding(top: 60, right: right, bottom: 60);
      tester.view.padding = pad;
      tester.view.viewPadding = pad;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.llfbandit.app_links/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const PlonkadonkApp());
      await tester.pump(const Duration(milliseconds: 1500));
      tester.takeException();
    }

    Future<void> go(WidgetTester tester, String text) async {
      await tester.tap(find.text(text), warnIfMissed: true);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      tester.takeException();
    }

    Future<void> shot(WidgetTester tester, String name) async {
      await expectLater(
        find.byType(PlonkadonkApp),
        matchesGoldenFile('out/ny_${name}_$label.png'),
      );
    }

    testWidgets('ny forside $label', (tester) async {
      await setup(tester);
      await shot(tester, 'forside');
      debugDefaultTargetPlatformOverride = null;
    });
    testWidgets('nyt spil $label', (tester) async {
      await setup(tester);
      await go(tester, 'Nyt spil');
      await shot(tester, 'nytspil');
      await go(tester, 'Med venner');
      await shot(tester, 'nytspil_venner');
      debugDefaultTargetPlatformOverride = null;
    });
    testWidgets('profil $label', (tester) async {
      await setup(tester);
      await go(tester, 'Hej, Rasmus');
      await shot(tester, 'profil');
      debugDefaultTargetPlatformOverride = null;
    });
    testWidgets('venner $label', (tester) async {
      final fake = MockClient(
        (req) async => http.Response(
          jsonEncode({
            'id': 'u1',
            'name': 'Rasmus',
            'friends': [
              {'id': 'a', 'name': 'Line'},
              {'id': 'b', 'name': 'Maja'},
              {'id': 'c', 'name': 'Anni'},
            ],
            'games': [],
          }),
          200,
        ),
      );
      await http.runWithClient(() async {
        await setup(tester);
        await go(tester, 'Venner');
        await shot(tester, 'venner');
        await go(tester, 'Line');
        await shot(tester, 'venner_line');
      }, () => fake);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
