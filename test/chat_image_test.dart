import 'dart:convert';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/chat_live.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/screens/chat_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Channel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  final incoming = StreamController<dynamic>();
  final sent = <dynamic>[];
  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  WebSocketSink get sink => _Sink(sent);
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
  _Sink(this.sent);
  final List<dynamic> sent;
  @override
  void add(dynamic data) => sent.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) async {}
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done => Future.value();
}

void main() {
  test('store emoji kun for rene emoji', () {
    expect(emojiOnly('😂👍'), isTrue);
    expect(emojiOnly('❤️'), isTrue);
    expect(emojiOnly('Hej 😂'), isFalse);
    expect(emojiOnly('😂😂😂😂'), isFalse);
    expect(emojiOnly('123'), isFalse);
    expect(emojiOnly(''), isFalse);
  });

  testWidgets('billede sendes med login i headers', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': 'hemmelig',
      'name': 'Rasmus',
    });
    // Et lille PNG (1×1).
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    pickChatImage = (_) async => XFile.fromData(png, mimeType: 'image/png');
    ChatLive.connect = (_) => _Channel();
    final uploads = <http.Request>[];
    final client = MockClient((req) async {
      if (req.url.path == '/api/chats/image') {
        uploads.add(req);
        return http.Response('{"ok":true}', 200);
      }
      return http.Response(jsonEncode({'messages': []}), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ChatScreen(withUids: ['MAJA123'], title: 'Maja'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sig hej til Maja'), findsOneWidget);
      await tester.tap(find.byTooltip('Vælg et billede'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fotos'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(uploads, hasLength(1));
      final r = uploads.single;
      expect(r.headers['x-user-id'], 'RASMUS1');
      expect(r.headers['x-user-secret'], 'hemmelig');
      expect(r.headers['x-with'], 'MAJA123');
      expect(r.url.query, isEmpty);
      expect(r.bodyBytes, png);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  });

  testWidgets('skriver …: live, uden adgangskode i adressen', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': 'hemmelig',
      'name': 'Rasmus',
    });
    final live = _Channel();
    Uri? uri;
    ChatLive.connect = (u) {
      uri = u;
      return live;
    };
    var reads = 0;
    final client = MockClient((req) async {
      reads++;
      return http.Response(jsonEncode({'messages': []}), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ChatScreen(withUids: ['MAJA123'], title: 'Maja'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(uri!.path, '/ws/chat');
      expect(uri!.queryParameters, {'u': 'RASMUS1', 'with': 'MAJA123'});
      expect(
        live.sent.first,
        jsonEncode({'type': 'hello', 'secret': 'hemmelig'}),
      );
      live.incoming.add('{"type":"ready"}');
      await tester.pump(const Duration(milliseconds: 100));

      live.incoming.add('{"type":"typing","from":"MAJA123","name":"Maja"}');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel('Maja skriver …'), findsNWidgets(2));
      // Uden mere fra Maja forsvinder prikkerne.
      await tester.pump(const Duration(seconds: 7));
      expect(find.bySemanticsLabel('Maja skriver …'), findsNothing);

      // En ny besked: chatten hentes med det samme.
      final before = reads;
      live.incoming.add('{"type":"message","from":"MAJA123"}');
      await tester.pump(const Duration(milliseconds: 100));
      expect(reads, before + 1);

      // Man fortæller selv, at man skriver.
      await tester.enterText(find.byType(TextField), 'Hej');
      await tester.pump(const Duration(milliseconds: 100));
      expect(live.sent.last, jsonEncode({'type': 'typing'}));
      await tester.enterText(find.byType(TextField), '');
      await tester.pump(const Duration(milliseconds: 100));
      expect(live.sent.last, jsonEncode({'type': 'stopped'}));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      unawaited(live.incoming.close());
    }, () => client);
  });

  testWidgets('stryg til højre for at svare', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({
      'user_id': 'RASMUS1',
      'user_secret': 'hemmelig',
      'name': 'Rasmus',
    });
    ChatLive.connect = (_) => _Channel();
    final sent = <Map<String, dynamic>>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    final client = MockClient((req) async {
      if (req.url.path == '/api/chats/send') {
        sent.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response('{"ok":true}', 200);
      }
      return http.Response(
        jsonEncode({
          'messages': [
            {
              'id': 7,
              'from': 'MAJA123',
              'name': 'Maja',
              'text': 'Revanche?',
              'at': now,
            },
          ],
        }),
        200,
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ChatScreen(withUids: ['MAJA123'], title: 'Maja'),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.drag(find.text('Revanche?'), const Offset(120, 0));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Svar til Maja'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ja tak!');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip('Send'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(sent.single['text'], 'Ja tak!');
      expect(sent.single['replyTo'], 7);
      expect(find.text('Svar til Maja'), findsNothing);

      // Tryk længe: menuen har "Svar".
      await tester.longPress(find.text('Revanche?').first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Svar'), findsOneWidget);
      await tester.tap(find.text('Svar'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Svar til Maja'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, () => client);
  });
}
