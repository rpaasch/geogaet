import 'l10n.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'turns.dart';

class Friend {
  Friend(this.id, this.name);
  final String id;
  final String name;
}

class Profile {
  Profile(this.id, this.name, this.friends, this.games);
  final String id;
  final String name;
  final List<Friend> friends;

  /// Spil på skift, som venner har startet med en.
  final List<TurnRef> games;
}

/// Ens egen spiller på serveren: en fast vennekode (id) og en hemmelighed.
/// Oprettes første gang, man har brug for den, og gemmes på telefonen.
class FriendsApi {
  static Uri _u(String p) => Uri.parse('${Config.serverUrl}$p');

  static Future<(String, String)> _me(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id != null && secret != null) return (id, secret);
    final r = await http
        .post(_u('/api/users'), body: jsonEncode({'name': name}))
        .timeout(const Duration(seconds: 20));
    final j = _decode(r);
    await prefs.setString('user_id', j['id'] as String);
    await prefs.setString('user_secret', j['secret'] as String);
    return (j['id'] as String, j['secret'] as String);
  }

  static Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw TurnException(tr('Serveren svarede ikke ordentligt. Prøv igen.'));
    }
    if (j['error'] != null) throw TurnException(j['error'] as String);
    return j;
  }

  static Profile _profile(Map<String, dynamic> j) => Profile(
    j['id'] as String,
    j['name'] as String,
    (j['friends'] as List)
        .cast<Map<String, dynamic>>()
        .map((f) => Friend(f['id'] as String, f['name'] as String))
        .toList(),
    (j['games'] as List)
        .cast<Map<String, dynamic>>()
        .map(TurnRef.fromJson)
        .toList(),
  );

  /// Henter profilen. Er [name] sat, opdateres navnet hos vennerne.
  static Future<Profile> profile(String name, {bool updateName = false}) async {
    final (id, secret) = await _me(name);
    final r = await http
        .post(
          _u('/api/users/$id/me'),
          body: jsonEncode({'secret': secret, if (updateName) 'name': name}),
        )
        .timeout(const Duration(seconds: 20));
    return _profile(_decode(r));
  }

  static Future<Profile> addFriend(String name, String code) async {
    final (id, secret) = await _me(name);
    final r = await http
        .post(
          _u('/api/users/$id/friends'),
          body: jsonEncode({'secret': secret, 'code': code}),
        )
        .timeout(const Duration(seconds: 20));
    return _profile(_decode(r));
  }

  static Future<Profile> removeFriend(String name, String friendId) async {
    final (id, secret) = await _me(name);
    final r = await http
        .post(
          _u('/api/users/$id/unfriend'),
          body: jsonEncode({'secret': secret, 'friendId': friendId}),
        )
        .timeout(const Duration(seconds: 20));
    return _profile(_decode(r));
  }

  /// Til at oprette et spil med venner.
  static Future<Map<String, String>> credentials(String name) async {
    final (id, secret) = await _me(name);
    return {'id': id, 'secret': secret};
  }

  /// Tager spil, som venner har startet, med i listen på telefonen.
  static Future<void> syncGames(Profile p) async {
    final mine = await TurnStore.all();
    final hidden = await TurnStore.hidden();
    for (final g in p.games.reversed) {
      if (mine.any((m) => m.code == g.code) || hidden.contains(g.code)) {
        continue;
      }
      await TurnStore.add(g);
    }
  }
}
