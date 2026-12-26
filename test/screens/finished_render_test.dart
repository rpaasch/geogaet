@Tags(['screens'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/screens/game_screen.dart';
import 'package:geogaet/theme.dart';
import 'package:geogaet/turn_live.dart';
import 'package:geogaet/turns.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Channel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  @override
  Stream<dynamic> get stream => const Stream.empty();
  @override
  WebSocketSink get sink => _Sink();
  @override
  Future<void> get ready => Future.value();
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

class _Sink implements WebSocketSink {
  @override
  void add(dynamic data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) async {}
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done => Future.value();
}

/// Slutsiden efter et spil med en ven. Kør:
/// flutter test test/screens/finished_render_test.dart --update-goldens --run-skipped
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

  testWidgets('slutside', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
      'name': 'Rasmus',
    });
    TurnLive.connect = (_) => _Channel();
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = DateTime(2026, 12, 25, 10).millisecondsSinceEpoch;
    Map<String, dynamic> g(int i, int me, int maja) => {
      'index': i,
      'truth': {'lat': 55.6, 'lng': 12.0},
      'complete': true,
      'guesses': [
        {
          'playerId': '1',
          'name': 'Rasmus',
          'lat': 55,
          'lng': 12,
          'km': 3.2,
          'points': me,
        },
        {
          'playerId': '2',
          'name': 'Maja',
          'lat': 55,
          'lng': 12,
          'km': 9.1,
          'points': maja,
        },
      ],
    };
    final view = {
      'code': 'ABC123',
      'region': 'custom',
      'regionName': 'Lejre Kommune',
      'rounds': 5,
      'seconds': 0,
      'current': 5,
      'finished': true,
      'me': '1',
      'myTurn': false,
      'here': ['1'],
      'players': [
        {
          'id': '1',
          'name': 'Rasmus',
          'uid': 'RASMUS1',
          'total': 18240,
          'done': true,
        },
        {
          'id': '2',
          'name': 'Maja',
          'uid': 'MAJA123',
          'total': 15110,
          'done': true,
        },
      ],
      'history': [
        for (var i = 0; i < 5; i++) g(i, 3600 + i * 100, 3000 + i * 50),
      ],
      'reactions': [],
      'chat': [
        {
          'id': 7,
          'from': 'MAJA123',
          'name': 'Maja',
          'text': 'Revanche i aften? 😄',
          'at': now,
        },
      ],
      'chatWith': ['MAJA123'],
    };
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/me')) {
        return http.Response(
          jsonEncode({
            'id': 'RASMUS1',
            'name': 'Rasmus',
            'friends': [
              {
                'id': 'MAJA123',
                'name': 'Maja',
                'stats': {},
                'h2h': {'w': 4, 'l': 2, 'd': 0},
              },
            ],
            'games': [],
          }),
          200,
        );
      }
      return http.Response.bytes(utf8.encode(jsonEncode(view)), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          debugShowCheckedModeBanner: false,
          home: TurnScreen(ref: TurnRef('ABC123', '1', 'tok')),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/finished.png'),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  }, skip: true);
}
