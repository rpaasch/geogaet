@Tags(['screens'])
library;

import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/screens/home_screen.dart';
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

    testWidgets('hvor som helst $label', (tester) async {
      PlacePickerScreen.showMap = false;
      final fake = MockClient((req) async {
        if (req.url.path == '/api/places') {
          return http.Response(
            jsonEncode([
              {
                'name': 'Waterloo',
                'detail': 'Brabant Wallon, Vallonien, Belgien',
                'lat': 50.7148,
                'lng': 4.3992,
                'km': 3,
              },
              {
                'name': 'Waterloo',
                'detail': 'Ontario, Canada',
                'lat': 43.4643,
                'lng': -80.5204,
                'km': 10,
              },
              {
                'name': 'Waterloo Station',
                'detail': 'London, England, Storbritannien',
                'lat': 51.5031,
                'lng': -0.1132,
                'km': 1,
              },
              {
                'name': 'Waterloo',
                'detail': 'Iowa, USA',
                'lat': 42.4928,
                'lng': -92.3426,
                'km': 10,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      });
      await http.runWithClient(() async {
        await setup(tester);
        await go(tester, 'Nyt spil');
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 300));
        await go(tester, 'Hvor som helst');
        await shot(tester, 'sted_tom');
        await tester.enterText(find.byType(TextField), 'Waterloo');
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await shot(tester, 'sted_soeg');
        await go(tester, 'Brabant Wallon, Vallonien, Belgien');
        await shot(tester, 'sted_valgt');
        await go(tester, 'Spil her');
        await shot(tester, 'sted_nytspil');
      }, () => fake);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
