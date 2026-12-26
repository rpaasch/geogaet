import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/screens/chat_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}
