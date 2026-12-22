@Tags(['screens'])
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/screens/home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show TextField, ListView;
import 'package:shared_preferences/shared_preferences.dart';

/// Skærmbilleder til gennemgang af det nye design (kortet er en pladsholder).
/// Kør: flutter test test/screens/redesign_render_test.dart --update-goldens --run-skipped
void main() {
  Mascot.clock = () => DateTime(2026, 6, 1);
  PlacePickerScreen.showMap = false;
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

  // Mindste radius med vejbilleder nok i testdataene.
  var coverage = 30;
  // Version, serveren melder som nyeste (null: ingen ny).
  String? newVersion;
  final server = MockClient((req) async {
    final path = req.url.path;
    Object body = {};
    if (path.endsWith('/me')) {
      body = {
        'id': 'u1',
        'name': 'Rasmus',
        'friends': [
          {
            'id': 'a',
            'name': 'Line',
            'stats': {'games': 9, 'wins': 5, 'points': 128400},
            'h2h': {'w': 3, 'l': 5, 'd': 0},
          },
          {
            'id': 'b',
            'name': 'Maja',
            'stats': {'games': 6, 'wins': 2, 'points': 70250},
            'h2h': {'w': 2, 'l': 1, 'd': 1},
          },
          {
            'id': 'c',
            'name': 'Mormor Grethe',
            'stats': {'games': 4, 'wins': 0, 'points': 31900},
            'h2h': {'w': 4, 'l': 0, 'd': 0},
          },
        ],
        'games': [],
        'stats': {'games': 12, 'wins': 6, 'points': 151230},
      };
    } else if (path == '/api/version') {
      body = newVersion == null
          ? {}
          : {
              'ios': {
                'version': newVersion,
                'url': 'https://plonkadonk.netdot.dk/iphone',
              },
            };
    } else if (path == '/api/auth/start') {
      body = {'ok': true};
    } else if (path == '/api/places/check') {
      final km = int.tryParse(req.url.queryParameters['km'] ?? '') ?? 0;
      body = {'found': km >= coverage ? 3 : 1};
    } else if (path == '/api/places') {
      body = [
        {
          'name': 'Waterloo',
          'detail': 'Brabant Wallon, Vallonien, Belgien',
          'lat': 50.7148,
          'lng': 4.3992,
          'km': 10,
        },
        {
          'name': 'Waterloo',
          'detail': 'Ontario, Canada',
          'lat': 43.46,
          'lng': -80.52,
          'km': 10,
        },
        {
          'name': 'Waterloo Station',
          'detail': 'London, England, Storbritannien',
          'lat': 51.50,
          'lng': -0.11,
          'km': 1,
        },
      ];
    }
    return http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });

  for (final (label, size, right) in const [
    ('duo_inder', Size(918, 646), 275.0),
    ('telefon', Size(390, 844), 0.0),
    ('liggende', Size(844, 390), 0.0),
  ]) {
    Future<void> setup(
      WidgetTester tester, {
      Map<String, Object>? extra,
    }) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({
        'name': 'Rasmus',
        'asked_name': true,
        'user_id': '2MQ4HFV',
        'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
        ...?extra,
      });
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      final pad = label == 'liggende'
          ? const FakeViewPadding(left: 120, right: 120, bottom: 50)
          : FakeViewPadding(top: 60, right: right, bottom: 60);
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

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      tester.takeException();
    }

    Future<void> go(WidgetTester tester, String text) async {
      final f = find.text(text).last;
      await tester.ensureVisible(f);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(f, warnIfMissed: true);
      await settle(tester);
    }

    Future<void> shot(WidgetTester tester, String name) async {
      await expectLater(
        find.byType(PlonkadonkApp),
        matchesGoldenFile('out/r_${name}_$label.png'),
      );
    }

    Future<void> scrollTop(WidgetTester tester) async {
      final l = find.byType(ListView);
      if (l.evaluate().isNotEmpty) {
        await tester.drag(l.last, const Offset(0, 3000));
        await settle(tester);
      }
    }

    void run(String name, Future<void> Function(WidgetTester) body) {
      testWidgets('$name $label', (tester) async {
        await http.runWithClient(() => body(tester), () => server);
        debugDefaultTargetPlatformOverride = null;
      });
    }

    run('forside', (tester) async {
      await setup(tester);
      await shot(tester, '01_forside');
    });

    for (final scale in const [1.35, 1.8]) {
      run('stor tekst $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await setup(tester);
        await shot(tester, '19_stor_tekst_${scale}_forside');
        await go(tester, 'Venner');
        await shot(tester, '19_stor_tekst_${scale}_venner');
        await tester.pageBack();
        await settle(tester);
        await go(tester, 'Nyt spil');
        await shot(tester, '19_stor_tekst_${scale}_nytspil');
        await tester.drag(find.byType(ListView).last, const Offset(0, -500));
        await settle(tester);
        await shot(tester, '19_stor_tekst_${scale}_hvor');
      });
    }

    run('ny version', (tester) async {
      newVersion = '9.0.0';
      addTearDown(() => newVersion = null);
      await setup(tester);
      await settle(tester);
      expect(find.text('Version 9.0.0 er klar.'), findsOneWidget);
      await shot(tester, '18_ny_version');
      await tester.tap(find.byTooltip('Skjul'));
      await settle(tester);
      expect(find.text('Version 9.0.0 er klar.'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_dismissed'), '9.0.0');
    });

    run('nyt spil', (tester) async {
      await setup(tester);
      await go(tester, 'Nyt spil');
      await shot(tester, '02_nytspil_alene');
      await go(tester, 'Med venner');
      await go(tester, 'Line');
      await scrollTop(tester);
      await shot(tester, '03_venner_paaskift');
      await go(tester, 'Samtidig');
      await scrollTop(tester);
      await shot(tester, '04_venner_samtidig');
    });

    run('tilfaeldige', (tester) async {
      await setup(
        tester,
        extra: {
          'region': 'point',
          'place': jsonEncode({
            'name': 'Waterloo',
            'detail': 'Brabant Wallon, Vallonien, Belgien',
            'lat': 50.7,
            'lng': 4.4,
            'km': 3,
          }),
        },
      );
      await go(tester, 'Nyt spil');
      await go(tester, 'Andre spillere');
      await shot(tester, '05_tilfaeldige');
    });

    run('venneliste', (tester) async {
      await setup(tester);
      await go(tester, 'Venner');
      await shot(tester, '06_venneliste');
      await go(tester, 'Redigér');
      await shot(tester, '07_venneliste_rediger');
      await go(tester, 'Færdig');
      await go(tester, 'Maja');
      await scrollTop(tester);
      await shot(tester, '08_fra_ven');
    });

    run('sted', (tester) async {
      await setup(tester);
      await go(tester, 'Nyt spil');
      await go(tester, 'Vælg et sted');
      await shot(tester, '09_sted_tom');
      await tester.enterText(find.byType(TextField), 'Waterloo');
      await settle(tester);
      await shot(tester, '10_sted_soeg');
      await go(tester, 'Brabant Wallon, Vallonien, Belgien');
      await settle(tester);
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await settle(tester);
      await shot(tester, '11_sted_valgt');
      await go(tester, '10 km');
      await settle(tester);
      await shot(tester, '12_sted_faa_billeder');
      await go(tester, 'Vælg stedet');
      await shot(tester, '12b_sted_dialog');
      await go(tester, 'Prøv 30 km');
      await settle(tester);
      await shot(tester, '13_sted_nytspil');
    });

    run('profil', (tester) async {
      await setup(tester);
      await go(tester, 'Hej, Rasmus');
      await shot(tester, '14_profil');
      await go(tester, 'Vis kode til ny telefon');
      await shot(tester, '15_flyt_qr');
      await go(tester, 'Færdig');
      await go(tester, 'Gem med e-mail');
      await tester.enterText(find.byType(TextField), 'mormor@example.dk');
      await settle(tester);
      await shot(tester, '16_email');
      await go(tester, 'Send mail');
      await shot(tester, '17_email_kode');
    });
  }
}
