import 'l10n.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'push.dart';
import 'turns.dart';

/// Tal fra spil med venner (spil på skift og private samtidige spil).
class Stats {
  const Stats({
    this.games = 0,
    this.wins = 0,
    this.points = 0,
    this.storedRounds,
  });
  final int games;
  final int wins;
  final int points;

  /// Runder i alt, som serveren har dem (ældre tal har dem ikke).
  final int? storedRounds;

  /// Runder i alt. Mangler de, regnes hvert spil som 5 runder.
  int get rounds => storedRounds ?? games * 5;

  /// Så mange spil skal man have spillet for at komme rigtigt på tavlen.
  static const minGames = 3;

  /// Er man med i placeringen (ellers står man nederst og venter)?
  bool get ranked => games >= minGames;

  /// Gennemsnit pr. runde (0–5.000) – så spil med 3, 5 og 10 runder kan
  /// sammenlignes, og den, der har spillet mest, ikke vinder af sig selv.
  double get average => rounds == 0 ? 0 : points / rounds;

  factory Stats.fromJson(Object? j) {
    final m = j is Map ? j : const {};
    int n(Object? v) => v is num ? v.toInt() : 0;
    return Stats(
      games: n(m['games']),
      wins: n(m['wins']),
      points: n(m['points']),
      storedRounds: m['rounds'] is num ? (m['rounds'] as num).toInt() : null,
    );
  }
}

/// Indbyrdes: mine sejre, nederlag og uafgjorte mod en ven.
class HeadToHead {
  const HeadToHead({this.wins = 0, this.losses = 0, this.draws = 0});
  final int wins;
  final int losses;
  final int draws;
  int get games => wins + losses + draws;

  factory HeadToHead.fromJson(Object? j) {
    final m = j is Map ? j : const {};
    int n(Object? v) => v is num ? v.toInt() : 0;
    return HeadToHead(wins: n(m['w']), losses: n(m['l']), draws: n(m['d']));
  }
}

class Friend {
  Friend(
    this.id,
    this.name, {
    this.stats = const Stats(),
    this.h2h = const HeadToHead(),
    this.lastPlayed,
    this.lastChatId,
    this.lastChatFrom,
  });
  final String id;
  final String name;
  final Stats stats;

  /// Mig mod denne ven.
  final HeadToHead h2h;

  /// Hvornår vennen sidst gættede i et spil (null: ved vi ikke endnu).
  final DateTime? lastPlayed;

  /// Den seneste besked i chatten med vennen (til "ulæste"), og hvem den er fra.
  final int? lastChatId;
  final String? lastChatFrom;
}

/// "Spillede for 5 min. siden", "… i går", "… for 3 dage siden" osv.
String lastPlayedText(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final n = now ?? DateTime.now();
  final d = n.difference(t);
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = today.difference(day).inDays;
  if (d.inMinutes < 5) return tr('Spiller lige nu');
  if (d.inMinutes < 60) {
    return tr('Spillede for {n} min. siden', {'n': d.inMinutes});
  }
  if (days == 0) {
    return d.inHours == 1
        ? tr('Spillede for 1 time siden')
        : tr('Spillede for {n} timer siden', {'n': d.inHours});
  }
  if (days == 1) return tr('Spillede i går');
  if (days < 7) return tr('Spillede for {n} dage siden', {'n': days});
  if (days < 14) return tr('Spillede for en uge siden');
  if (days < 60) {
    return tr('Spillede for {n} uger siden', {'n': days ~/ 7});
  }
  return tr('Har ikke spillet i lang tid');
}

class Profile {
  Profile(
    this.id,
    this.name,
    this.friends,
    this.games, {
    this.stats = const Stats(),
    this.email,
    this.blocked = const [],
  });
  final String id;

  /// Spillere, man har blokeret i chatten (vennekode, navn).
  final List<(String, String)> blocked;
  final String name;
  final List<Friend> friends;

  /// Mine egne tal fra spil med venner.
  final Stats stats;

  /// E-mailen, profilen er gemt med (null = ikke gemt).
  final String? email;

  /// Spil på skift, som venner har startet med en.
  final List<TurnRef> games;
}

/// Navne er frit valgt, så to venner kan hedde det samme – eller det samme
/// som en selv. Så får de de første tegn af deres vennekode bag navnet
/// ("Maja · K7Q"), så man kan se forskel. Koden er det, der skiller dem ad.
List<Friend> distinctNames(String myName, List<Friend> friends) {
  String key(String n) => n.trim().toLowerCase();
  final count = <String, int>{key(myName): 1};
  for (final f in friends) {
    count[key(f.name)] = (count[key(f.name)] ?? 0) + 1;
  }
  return [
    for (final f in friends)
      (count[key(f.name)] ?? 0) > 1
          ? Friend(
              f.id,
              '${f.name} · ${f.id.substring(0, 3)}',
              stats: f.stats,
              h2h: f.h2h,
              lastPlayed: f.lastPlayed,
              lastChatId: f.lastChatId,
              lastChatFrom: f.lastChatFrom,
            )
          : f,
  ];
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
    // Automatiske tests markerer deres bruger, så serveren sletter den igen.
    final test = prefs.getBool('ci_test') ?? false;
    final r = await http
        .post(
          _u('/api/users'),
          body: jsonEncode({'name': name, if (test) 'test': true}),
        )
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
    distinctNames(
      j['name'] as String,
      (j['friends'] as List)
          .cast<Map<String, dynamic>>()
          .map(
            (f) => Friend(
              f['id'] as String,
              f['name'] as String,
              stats: Stats.fromJson(f['stats']),
              h2h: HeadToHead.fromJson(f['h2h']),
              lastPlayed: f['lastPlayed'] is num
                  ? DateTime.fromMillisecondsSinceEpoch(
                      (f['lastPlayed'] as num).toInt(),
                    )
                  : null,
              lastChatId: (f['chat'] is Map && f['chat']['id'] is num)
                  ? (f['chat']['id'] as num).toInt()
                  : null,
              lastChatFrom: f['chat'] is Map
                  ? f['chat']['from'] as String?
                  : null,
            ),
          )
          .toList(),
    ),
    (j['games'] as List)
        .cast<Map<String, dynamic>>()
        .map(TurnRef.fromJson)
        .toList(),
    stats: Stats.fromJson(j['stats']),
    email: j['email'] as String?,
    blocked: [
      for (final b in (j['blocked'] as List?) ?? const [])
        if (b is Map && b['id'] is String)
          (b['id'] as String, (b['name'] as String?) ?? '?'),
    ],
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

  /// Bloker (eller fjern blokering af) en spiller i chatten. Gemmes også på
  /// telefonen, så det virker med det samme. Svarer med de blokerede.
  static Future<Set<String>> block(
    String uid, {
    bool block = true,
    String? name,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final local = (prefs.getStringList('blocked') ?? const []).toSet();
    block ? local.add(uid) : local.remove(uid);
    await prefs.setStringList('blocked', local.toList());
    // Navnene til listen under "Din profil".
    final names = blockedNamesFrom(prefs.getString('blocked_names'));
    if (block && name != null) names[uid] = name;
    if (!block) names.remove(uid);
    await prefs.setString('blocked_names', jsonEncode(names));
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id != null && secret != null) {
      try {
        await http
            .post(
              _u('/api/users/$id/block'),
              body: jsonEncode({'secret': secret, 'uid': uid, 'block': block}),
            )
            .timeout(const Duration(seconds: 15));
      } catch (_) {}
    }
    return local;
  }

  /// Blokerede med navn: serverens liste (hvis den er hentet) lagt sammen med
  /// telefonens, sorteret efter navn.
  static Future<List<(String, String)>> blockedWithNames({
    Profile? profile,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final names = blockedNamesFrom(prefs.getString('blocked_names'));
    final ids = (prefs.getStringList('blocked') ?? const []).toSet();
    if (profile != null) {
      for (final (id, name) in profile.blocked) {
        ids.add(id);
        names[id] = name;
      }
      await prefs.setStringList('blocked', ids.toList());
      await prefs.setString('blocked_names', jsonEncode(names));
    }
    final list = [for (final id in ids) (id, names[id] ?? id)];
    list.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return list;
  }

  static Map<String, String> blockedNamesFrom(String? raw) {
    try {
      final j = jsonDecode(raw ?? '{}');
      if (j is Map) return j.map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {}
    return {};
  }

  /// Spillere, man har blokeret i chatten (gemt på telefonen).
  static Future<Set<String>> blocked() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList('blocked') ?? const []).toSet();
  }

  /// Til at oprette et spil med venner.
  static Future<Map<String, String>> credentials(String name) async {
    final (id, secret) = await _me(name);
    return {'id': id, 'secret': secret};
  }

  /// Holder spil på skift ens mellem telefonen og serveren: spil, som venner
  /// har startet, kommer med i listen, og telefonens egne spil gemmes på
  /// serveren, så de kan gendannes på en ny telefon.
  static Future<void> syncGames(Profile p) async {
    final mine = await TurnStore.all();
    final hidden = await TurnStore.hidden();
    for (final g in p.games.reversed) {
      if (mine.any((m) => m.code == g.code) || hidden.contains(g.code)) {
        continue;
      }
      await TurnStore.add(g);
    }
    final missing = mine.where((m) => !p.games.any((g) => g.code == m.code));
    if (missing.isEmpty) return;
    final (id, secret) = await _me(p.name);
    for (final g in missing) {
      try {
        await http
            .post(
              _u('/api/users/$id/games'),
              body: jsonEncode({'secret': secret, ...g.toJson()}),
            )
            .timeout(const Duration(seconds: 20));
      } catch (_) {}
    }
  }

  // ---------- Gendannelseskode ----------
  // Vennekoden plus hemmeligheden i base32 (uden I, L, O og U), så den kan
  // skrives af uden forvekslinger: fx K7Q2M9X-ABCD-EFGH-…

  static const _b32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static String _encode(String hex) {
    var bits = '';
    for (var i = 0; i < hex.length; i += 2) {
      bits += int.parse(
        hex.substring(i, i + 2),
        radix: 16,
      ).toRadixString(2).padLeft(8, '0');
    }
    while (bits.length % 5 != 0) {
      bits += '0';
    }
    final out = StringBuffer();
    for (var i = 0; i < bits.length; i += 5) {
      out.write(_b32[int.parse(bits.substring(i, i + 5), radix: 2)]);
    }
    return out.toString();
  }

  static String? _decodeSecret(String code) {
    var bits = '';
    for (final ch in code.split('')) {
      final v = _b32.indexOf(ch);
      if (v < 0) return null;
      bits += v.toRadixString(2).padLeft(5, '0');
    }
    if (bits.length < 128) return null;
    final out = StringBuffer();
    for (var i = 0; i < 128; i += 8) {
      out.write(
        int.parse(
          bits.substring(i, i + 8),
          radix: 2,
        ).toRadixString(16).padLeft(2, '0'),
      );
    }
    return out.toString();
  }

  /// Gør en indtastet kode ren: store bogstaver, kun tegn fra alfabetet.
  static String cleanCode(String code) => code
      .toUpperCase()
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1')
      .replaceAll(RegExp('[^0-9A-Z]'), '');

  /// Laver koden ud fra vennekode og hemmelighed (til test og visning).
  static String formatCode(String id, String secret) {
    final body = _encode(secret);
    final groups = [
      for (var i = 0; i < body.length; i += 4)
        body.substring(i, (i + 4).clamp(0, body.length)),
    ];
    return [id, ...groups].join('-');
  }

  /// Læser vennekode og hemmelighed ud af en kode, eller null.
  static (String, String)? parseCode(String code) {
    final clean = cleanCode(code);
    if (clean.length != 7 + 26) return null;
    final secret = _decodeSecret(clean.substring(7));
    if (secret == null) return null;
    return (clean.substring(0, 7), secret);
  }

  /// Koden, man skal gemme for at kunne gendanne sin profil.
  static Future<String> recoveryCode(String name) async {
    final (id, secret) = await _me(name);
    return formatCode(id, secret);
  }

  /// Gendanner en profil fra en kode og gemmer den på telefonen.
  static Future<Profile> restore(String code) async {
    final parsed = parseCode(code);
    if (parsed == null) {
      throw TurnException(
        tr('Koden ser ikke rigtig ud. Tjek den og prøv igen.'),
      );
    }
    final (id, secret) = parsed;
    final r = await http
        .post(_u('/api/users/$id/me'), body: jsonEncode({'secret': secret}))
        .timeout(const Duration(seconds: 20));
    Map<String, dynamic> j;
    try {
      j = _decode(r);
    } on TurnException {
      throw TurnException(tr('Koden passer ikke til nogen profil.'));
    }
    final prefs = await SharedPreferences.getInstance();
    final oldId = prefs.getString('user_id');
    final oldSecret = prefs.getString('user_secret');
    if (oldId != null && oldSecret != null && oldId != id) {
      await Push.forget(oldId, oldSecret);
    }
    await prefs.setString('user_id', id);
    await prefs.setString('user_secret', secret);
    await prefs.remove('email');
    await Push.register();
    final p = _profile(j);
    await prefs.setString('name', p.name);
    await syncGames(p);
    return p;
  }
}
