@Tags(['screens'])
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:geogaet/mascot.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Forsiden med spil i gang og venner. Kør:
/// flutter test test/screens/home_games_render_test.dart --update-goldens --run-skipped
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

  final games = {
    'AAA111': ('Danmark', 'Maja', true, false),
    'BBB222': ('Lejre Kommune', 'Line', false, false),
    'CCC333': ('Hele verden', 'Mormor Grethe', false, false),
    'DDD444': ('Europa', 'Maja', false, true),
  };
  Map<String, dynamic> view(String code) {
    final (region, other, myTurn, finished) = games[code]!;
    return {
      'code': code,
      'region': 'dk',
      'regionName': region,
      'rounds': 5,
      'seconds': 0,
      'current': finished ? 5 : 2,
      'finished': finished,
      'me': '1',
      'myTurn': myTurn,
      'updated': DateTime(2026, 12, 26, 9).millisecondsSinceEpoch,
      'here': [],
      'players': [
        {
          'id': '1',
          'name': 'Rasmus',
          'uid': 'u1',
          'total': 8200,
          'done': !myTurn,
        },
        {
          'id': '2',
          'name': other,
          'uid': 'a',
          'total': 7400,
          'done': myTurn || finished,
        },
      ],
      'history': [],
      'reactions': [],
      'chat': code == 'BBB222'
          ? [
              {
                'id': 3,
                'from': 'a',
                'name': 'Line',
                'text': 'Din tur!',
                'at': 0,
              },
              {
                'id': 4,
                'from': 'a',
                'name': 'Line',
                'text': 'Kom nu 😄',
                'at': 0,
              },
            ]
          : [],
      'chatWith': ['a'],
    };
  }

  final server = MockClient((req) async {
    final path = req.url.path;
    Object body = {};
    final m = RegExp(r'^/api/turns/([A-Z0-9]{6})$').firstMatch(path);
    if (m != null) {
      body = view(m[1]!);
    } else if (path.endsWith('/chats')) {
      body = {
        'chats': [
          {
            'key': 'b-u1',
            'with': [
              {'id': 'b', 'name': 'Maja'},
            ],
            'last': {
              'id': 5,
              'from': 'b',
              'name': 'Maja',
              'text': 'Revanche i aften?',
              'image': false,
              'at': DateTime(2026, 12, 26, 18).millisecondsSinceEpoch,
            },
          },
          {
            'key': 'a-c-u1',
            'with': [
              {'id': 'a', 'name': 'Line'},
              {'id': 'c', 'name': 'Mormor Grethe'},
            ],
            'last': {
              'id': 9,
              'from': 'c',
              'name': 'Mormor Grethe',
              'text': '',
              'image': true,
              'at': DateTime(2026, 12, 25, 11).millisecondsSinceEpoch,
            },
          },
          {
            'key': 'a-u1',
            'with': [
              {'id': 'a', 'name': 'Line'},
            ],
            'last': {
              'id': 2,
              'from': 'u1',
              'name': 'Rasmus',
              'text': 'Godt spillet!',
              'image': false,
              'at': DateTime(2026, 12, 20, 9).millisecondsSinceEpoch,
            },
          },
        ],
      };
    } else if (path.endsWith('/me')) {
      body = {
        'id': 'u1',
        'name': 'Rasmus',
        'friends': [
          {
            'id': 'a',
            'name': 'Line',
            'stats': {'games': 9, 'wins': 5, 'points': 128400, 'rounds': 45},
            'h2h': {'w': 3, 'l': 5, 'd': 0},
          },
          {
            'id': 'b',
            'name': 'Maja',
            'stats': {'games': 6, 'wins': 2, 'points': 70250, 'rounds': 30},
            'h2h': {'w': 2, 'l': 1, 'd': 1},
            'chat': {'id': 5, 'from': 'b', 'at': 0},
          },
          {
            'id': 'c',
            'name': 'Mormor Grethe',
            'stats': {'games': 4, 'wins': 0, 'points': 31900, 'rounds': 20},
            'h2h': {'w': 4, 'l': 0, 'd': 0},
          },
        ],
        'games': [],
        'stats': {'games': 12, 'wins': 6, 'points': 151230, 'rounds': 60},
      };
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });

  for (final (label, size, right) in const [
    ('duo_inder', Size(918, 646), 110.0),
    ('telefon', Size(390, 844), 0.0),
  ]) {
    testWidgets('forside med spil $label', (tester) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({
        'name': 'Rasmus',
        'asked_name': true,
        'user_id': 'u1',
        'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
        'turn_games': [
          for (final c in games.keys)
            jsonEncode({'code': c, 'playerId': '1', 'token': 't$c'}),
        ],
      });
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      tester.view.padding = FakeViewPadding(
        top: 60,
        right: right * 2.5,
        bottom: 60,
      );
      tester.view.viewPadding = FakeViewPadding(
        top: 60,
        right: right * 2.5,
        bottom: 60,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('com.llfbandit.app_links/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      await http.runWithClient(() async {
        await tester.pumpWidget(const PlonkadonkApp());
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await expectLater(
          find.byType(PlonkadonkApp),
          matchesGoldenFile('out/home_games_$label.png'),
        );
        if (label == 'telefon') {
          await tester.tap(
            find.byWidgetPredicate(
              (w) => w is Tooltip && (w.message ?? '').startsWith('Samtaler'),
            ),
          );
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await expectLater(
            find.byType(PlonkadonkApp),
            matchesGoldenFile('out/samtaler_$label.png'),
          );
        }
      }, () => server);
      debugDefaultTargetPlatformOverride = null;
    }, skip: true);
  }
}
