import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/chat_live.dart';
import 'package:geogaet/friends.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/screens/game_screen.dart';
import 'package:geogaet/turn_live.dart';
import 'package:geogaet/turns.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Channel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  final incoming = StreamController<dynamic>();
  @override
  Stream<dynamic> get stream => incoming.stream;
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

Map<String, dynamic> view(
  List<Map<String, dynamic>> chat, {
  bool finished = false,
}) => {
  'code': 'ABC123',
  'region': 'dk',
  'regionName': 'Danmark',
  'rounds': 5,
  'seconds': 0,
  'current': finished ? 5 : 1,
  'finished': finished,
  'me': '1',
  'myTurn': false,
  'here': ['1'],
  'players': [
    {
      'id': '1',
      'name': 'Rasmus',
      'uid': 'RASMUS1',
      'total': 4000,
      'done': true,
    },
    {'id': '2', 'name': 'Maja', 'uid': 'MAJA123', 'total': 3000, 'done': false},
  ],
  'history': [],
  'reactions': [],
  'chat': chat,
  'chatWith': ['MAJA123'],
};

void main() {
  testWidgets('chat: læs, skriv, bloker', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
    });
    TurnLive.connect = (_) => _Channel();
    ChatLive.connect = (_) => _Channel();
    var chat = <Map<String, dynamic>>[
      {
        'id': 1,
        'from': 'MAJA123',
        'name': 'Maja',
        'text': 'Hej skat!',
        'at': 0,
      },
    ];
    final sent = <String>[];
    final blocked = <String>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/chat')) {
        final t = jsonDecode(req.body)['text'] as String;
        sent.add(t);
        chat = [
          ...chat,
          {
            'id': chat.length + 1,
            'from': 'RASMUS1',
            'name': 'Rasmus',
            'text': t,
            'at': 0,
          },
        ];
      }
      if (req.url.path == '/api/chats') {
        return http.Response(jsonEncode({'messages': chat}), 200);
      }
      if (req.url.path.endsWith('/block')) {
        blocked.add(jsonDecode(req.body)['uid'] as String);
        return http.Response('{"ok":true}', 200);
      }
      return http.Response(jsonEncode(view(chat)), 200);
    });
    Future<void> wait() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: TurnScreen(ref: TurnRef('ABC123', '1', 'tok'))),
      );
      await wait();
      // Chatten er et ikon øverst med et rødt tal – ikke et kort på siden.
      expect(find.text('Åbn chatten'), findsNothing);
      expect(find.byTooltip('Chat – 1 ny besked'), findsOneWidget);
      await tester.tap(find.byTooltip('Chat – 1 ny besked'));
      await wait();
      expect(find.text('Hej skat!'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hej med dig');
      await wait();
      await tester.tap(find.byTooltip('Send'));
      await wait();
      expect(sent, ['Hej med dig']);
      expect(find.text('Hej med dig'), findsOneWidget);

      await tester.longPress(find.text('Hej skat!'));
      await wait();
      await tester.tap(find.text('Bloker Maja'));
      await wait();
      // Der spørges først – og "Annullér" blokerer ikke.
      expect(find.text('Bloker Maja?'), findsOneWidget);
      await tester.tap(find.text('Annullér'));
      await wait();
      expect(blocked, isEmpty);
      expect(find.text('Hej skat!'), findsOneWidget);

      await tester.longPress(find.text('Hej skat!'));
      await wait();
      await tester.tap(find.text('Bloker Maja'));
      await wait();
      await tester.tap(find.widgetWithText(FilledButton, 'Bloker'));
      await wait();
      expect(blocked, ['MAJA123']);
      expect(find.text('Hej skat!'), findsNothing);
      // Navnet huskes til listen under "Din profil".
      final list = await FriendsApi.blockedWithNames();
      expect(list, [('MAJA123', 'Maja')]);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  });

  testWidgets('slutsiden: kort, udfordr igen tilfældigt', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
      'name': 'Rasmus',
    });
    TurnLive.connect = (_) => _Channel();
    ChatLive.connect = (_) => _Channel();
    final rematch = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/rematch')) {
        rematch.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({'code': 'NEW123', 'playerId': '1', 'token': 'tok2'}),
          200,
        );
      }
      if (req.url.path == '/api/chats') {
        return http.Response(jsonEncode({'messages': []}), 200);
      }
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
                'h2h': {'w': 3, 'l': 1, 'd': 0},
              },
            ],
            'games': [],
          }),
          200,
        );
      }
      return http.Response(jsonEncode(view(const [], finished: true)), 200);
    });
    Future<void> wait() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: TurnScreen(ref: TurnRef('ABC123', '1', 'tok'))),
      );
      await wait();
      expect(find.text('Du vandt!'), findsOneWidget);
      expect(find.text('4000 point'), findsOneWidget);
      expect(find.text('Dig mod Maja: 3\u2060–\u20601'), findsOneWidget);
      // Runderne og "Stilling" fylder ikke på slutsiden.
      expect(find.text('Stilling'), findsNothing);
      expect(find.text('Udfordr Maja igen'), findsOneWidget);
      await tester.tap(find.text('Udfordr Maja igen'));
      await wait();
      expect(rematch.single['random'], true);
      expect(rematch.single['token'], 'tok');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  });
}
