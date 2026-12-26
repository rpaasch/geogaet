import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'l10n.dart';

/// En besked i chatten mellem venner. [from] er afsenderens vennekode.
class ChatMessage {
  const ChatMessage(
    this.id,
    this.from,
    this.name,
    this.text,
    this.at, {
    this.image,
  });
  final int id;
  final String from;
  final String name;
  final String text;
  final DateTime at;

  /// Et billede i beskeden (ellers null).
  final ChatImage? image;

  static ChatMessage? fromJson(Map<String, dynamic> j) {
    final id = j['id'], from = j['from'], text = j['text'];
    if (id is! num || from is! String || text is! String) return null;
    return ChatMessage(
      id.toInt(),
      from,
      (j['name'] as String?) ?? '',
      text,
      DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      image: ChatImage.fromJson(j['image']),
    );
  }

  static List<ChatMessage> listFrom(Object? raw) => ((raw as List?) ?? const [])
      .whereType<Map<String, dynamic>>()
      .map(ChatMessage.fromJson)
      .whereType<ChatMessage>()
      .toList();
}

/// Et billede i chatten: id'et på serveren og målene (0, hvis ukendt).
class ChatImage {
  const ChatImage(this.id, this.width, this.height);
  final String id;
  final int width;
  final int height;

  /// Bredde/højde, så pladsen kan holdes, mens billedet hentes.
  double get aspect =>
      width > 0 && height > 0 ? (width / height).clamp(0.4, 2.5) : 4 / 3;

  static ChatImage? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return ChatImage(
      j['id'] as String,
      (j['w'] as num?)?.toInt() ?? 0,
      (j['h'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Nøglen til en chat: gruppens vennekoder, sorteret. Samme venner = samme
/// chat, uanset hvilket spil de er i.
String chatKey(Iterable<String> uids) {
  final s = uids.toSet().toList()..sort();
  return s.join('-');
}

class ChatException implements Exception {
  ChatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Chatten med en eller flere venner. Den lever videre fra spil til spil.
class ChatApi {
  static Uri _u(String p) => Uri.parse('${Config.serverUrl}$p');

  /// Ens egen vennekode (null: ingen profil endnu).
  static Future<String?> myId() async =>
      (await SharedPreferences.getInstance()).getString('user_id');

  static Future<Map<String, dynamic>> _post(
    String path,
    List<String> withUids, [
    Map<String, dynamic> extra = const {},
  ]) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id == null || secret == null) {
      throw ChatException(tr('Chatten kræver en profil.'));
    }
    final r = await http
        .post(
          _u(path),
          body: jsonEncode({
            'user': {'id': id, 'secret': secret},
            'with': withUids,
            ...extra,
          }),
        )
        .timeout(const Duration(seconds: 15));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ChatException(tr('Serveren svarede ikke ordentligt. Prøv igen.'));
    }
    if (j['error'] != null) throw ChatException(tr(j['error'] as String));
    return j;
  }

  static Future<List<ChatMessage>> read(List<String> withUids) async =>
      ChatMessage.listFrom((await _post('/api/chats', withUids))['messages']);

  static Future<void> send(List<String> withUids, String text) =>
      _post('/api/chats/send', withUids, {'text': text});

  /// Login til billederne: står i headers, ikke i adressen.
  static Future<Map<String, String>> imageHeaders(List<String> withUids) async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'x-user-id': prefs.getString('user_id') ?? '',
      'x-user-secret': prefs.getString('user_secret') ?? '',
      'x-with': withUids.join(','),
    };
  }

  static String imageUrl(String id) =>
      '${Config.serverUrl}/api/chats/image/$id';

  /// Send et billede (JPEG/PNG/HEIC) med målene [width]×[height].
  static Future<void> sendImage(
    List<String> withUids,
    List<int> bytes, {
    required int width,
    required int height,
    String? game,
  }) async {
    final headers = await imageHeaders(withUids);
    if (headers['x-user-id']!.isEmpty) {
      throw ChatException(tr('Chatten kræver en profil.'));
    }
    final r = await http
        .post(
          _u('/api/chats/image'),
          headers: {
            ...headers,
            'content-type': 'image/jpeg',
            'x-w': '$width',
            'x-h': '$height',
            'x-game': ?game,
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 60));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ChatException(tr('Serveren svarede ikke ordentligt. Prøv igen.'));
    }
    if (j['error'] != null) throw ChatException(tr(j['error'] as String));
  }

  static Future<void> report(List<String> withUids, int id) =>
      _post('/api/chats/report', withUids, {'id': id});
}

/// Hvor langt man har læst en chat (til "ulæste").
class ChatRead {
  static String _key(String chat) => 'chatread_$chat';

  static Future<int> lastRead(String chat) async =>
      (await SharedPreferences.getInstance()).getInt(_key(chat)) ?? 0;

  static Future<void> markRead(String chat, int id) async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt(_key(chat)) ?? 0) < id) {
      await prefs.setInt(_key(chat), id);
    }
  }

  /// Ulæste beskeder fra de andre.
  static int unread(
    List<ChatMessage> messages,
    int lastRead,
    String? me,
    Set<String> blocked,
  ) => messages
      .where((m) => m.id > lastRead && m.from != me)
      .where((m) => !blocked.contains(m.from))
      .length;
}
