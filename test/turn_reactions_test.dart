import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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

Map<String, dynamic> view(List<Map<String, dynamic>> reactions) => {
  'code': 'ABC123',
  'region': 'dk',
  'regionName': 'Danmark',
  'rounds': 5,
  'seconds': 0,
  'current': 1,
  'finished': false,
  'me': '1',
  'myTurn': false,
  'here': ['1', '2'],
  'players': [
    {'id': '1', 'name': 'Rasmus', 'total': 4000, 'done': true},
    {'id': '2', 'name': 'Maja', 'total': 3000, 'done': false},
  ],
  'history': [],
  'reactions': reactions,
};

void main() {
  testWidgets('reaktioner vises og kan sendes', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({});
    final channel = _Channel();
    TurnLive.connect = (_) => channel;
    var reactions = <Map<String, dynamic>>[
      {'id': 1, 'from': '2', 'name': 'Maja', 'round': 0, 'r': 'haha'},
    ];
    final posted = <String>[];
    final client = MockClient((req) async {
      if (req.method == 'POST' && req.url.path.endsWith('/react')) {
        final r = jsonDecode(req.body)['r'] as String;
        posted.add(r);
        reactions = [
          ...reactions,
          {
            'id': reactions.length + 1,
            'from': '1',
            'name': 'Rasmus',
            'round': 1,
            'r': r,
          },
        ];
      }
      return http.Response(jsonEncode(view(reactions)), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: TurnScreen(ref: TurnRef('ABC123', '1', 'tok'))),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.scrollUntilVisible(
        find.text('Maja: 😂 Haha!'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Maja: 😂 Haha!'), findsOneWidget);
      // Ingen besked for gamle reaktioner ved første visning.
      expect(find.byType(SnackBar), findsNothing);

      await tester.ensureVisible(find.text('Heldig!'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Heldig!'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(posted, ['lucky']);
      expect(find.text('Dig: 🍀 Heldig!'), findsOneWidget);

      // En ny reaktion fra Maja kommer live og vises kort nederst.
      reactions = [
        ...reactions,
        {'id': 3, 'from': '2', 'name': 'Maja', 'round': 1, 'r': 'wow'},
      ];
      channel.incoming.add('{"type":"update","here":["1","2"]}');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SnackBar), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  });
}
