@Tags(['screens'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/chat_live.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/screens/chat_screen.dart';
import 'package:geogaet/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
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

/// Chatten i telefon- og Duo-størrelse. Kør:
/// flutter test test/screens/chat_render_test.dart --update-goldens --run-skipped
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

  final now = DateTime.now();
  int at(int daysAgo, int h, int m) => DateTime(
    now.year,
    now.month,
    now.day - daysAgo,
    h,
    m,
  ).millisecondsSinceEpoch;
  final messages = [
    {
      'id': 1,
      'from': 'MAJA123',
      'name': 'Maja',
      'text': 'Godt spil i går! Hvordan vidste du, at det var Bornholm?',
      'at': at(1, 20, 14),
    },
    {
      'id': 2,
      'from': 'RASMUS1',
      'name': 'Rasmus',
      'text': 'Klipperne! Og så de runde kirker',
      'at': at(1, 20, 16),
    },
    {
      'id': 3,
      'from': 'RASMUS1',
      'name': 'Rasmus',
      'text': 'Revanche?',
      'at': at(1, 20, 16),
    },
    {
      'id': 4,
      'from': 'MAJA123',
      'name': 'Maja',
      'text': '****',
      'at': at(0, 9, 1),
    },
    {
      'id': 41,
      'from': 'PLONK',
      'name': 'Plonk',
      'text': 'L***? Det skal du ikke putte i munden, Maja.',
      'at': at(0, 9, 1),
      'bot': true,
    },
    {
      'id': 42,
      'from': 'MAJA123',
      'name': 'Maja',
      'text': '😂👍',
      'at': at(0, 9, 2),
    },
    {
      'id': 43,
      'from': 'MAJA123',
      'name': 'Maja',
      'text': 'Ja! Revanche i aften',
      'at': at(0, 9, 2),
      'reply': {
        'id': 3,
        'from': 'RASMUS1',
        'name': 'Rasmus',
        'text': 'Revanche?',
      },
    },
    {
      'id': 5,
      'from': 'MAJA123',
      'name': 'Maja',
      'text': 'Jeg er klar i aften. Se hvor jeg er nu:',
      'at': at(0, 9, 3),
    },
  ];

  for (final (label, size, right) in const [
    ('telefon', Size(390, 844), 0.0),
    ('duo_inder', Size(918, 646), 110.0),
  ]) {
    testWidgets('chat $label', (tester) async {
      forceLanguage(danish: true);
      SharedPreferences.setMockInitialValues({
        'user_id': 'RASMUS1',
        'user_secret': '0f1e2d3c4b5a69788796a5b4c3d2e1f0',
        'name': 'Rasmus',
      });
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = FakeViewPadding(
        top: 150,
        right: right * 3,
        bottom: 90,
      );
      tester.view.viewPadding = FakeViewPadding(
        top: 150,
        right: right * 3,
        bottom: 90,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(tester.view.reset);
      final photo = File('test/screens/fixtures_chat.jpg').readAsBytesSync();
      final live = _Channel();
      ChatLive.connect = (_) => live;
      pickChatImage = (_) async =>
          XFile.fromData(photo, mimeType: 'image/jpeg');
      final hang = Completer<http.Response>();
      final client = MockClient((req) async {
        if (req.url.path == '/api/chats/image') return hang.future;
        return http.Response.bytes(
          utf8.encode(jsonEncode({'messages': messages})),
          200,
        );
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            debugShowCheckedModeBanner: false,
            home: const ChatScreen(withUids: ['MAJA123'], title: 'Maja'),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        live.incoming.add('{"type":"ready"}');
        live.incoming.add('{"type":"typing","from":"MAJA123","name":"Maja"}');
        await tester.tap(find.byTooltip('Vælg et billede'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fotos'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.enterText(find.byType(TextField), 'Er det Møns Klint?');
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('out/chat_$label.png'),
        );
        hang.complete(http.Response('{"ok":true}', 200));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 61));
        unawaited(live.incoming.close());
      }, () => client);
      debugDefaultTargetPlatformOverride = null;
    }, skip: true);
  }
}
