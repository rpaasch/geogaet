import 'dart:math' as math;

import 'l10n.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'chat.dart';
import 'config.dart';

/// Et spil på skift, som man selv er med i. Gemmes på telefonen.
class TurnRef {
  TurnRef(this.code, this.playerId, this.token);
  final String code;
  final String playerId;
  final String token;

  Map<String, String> toJson() => {
    'code': code,
    'playerId': playerId,
    'token': token,
  };

  static TurnRef fromJson(Map<String, dynamic> j) => TurnRef(
    j['code'] as String,
    j['playerId'] as String,
    j['token'] as String,
  );
}

class TurnPlayer {
  TurnPlayer(
    this.id,
    this.name,
    this.total,
    this.done, {
    this.left = false,
    this.here = false,
    this.uid,
  });
  final String id;
  final String name;
  final int total;

  /// Spillerens vennekode (til at blokere i chatten), hvis den har en profil.
  final String? uid;

  /// Har spillet åbent lige nu.
  final bool here;

  /// Har givet op.
  final bool left;

  /// Har gættet i den runde, der er i gang.
  final bool done;
}

class TurnGuess {
  TurnGuess(this.playerId, this.name, this.lat, this.lng, this.km, this.points);
  final String playerId;
  final String name;
  final double lat;
  final double lng;
  final double km;
  final int points;
}

class TurnRound {
  TurnRound(
    this.index,
    this.truthLat,
    this.truthLng,
    this.complete,
    this.guesses,
  );
  final int index;
  final double truthLat;
  final double truthLng;

  /// Alle har gættet.
  final bool complete;
  final List<TurnGuess> guesses;
}

/// En hurtig reaktion i et spil (fast emoji, ingen fri tekst).
class TurnReaction {
  const TurnReaction(this.id, this.from, this.name, this.round, this.kind);
  final int id;
  final String from;
  final String name;
  final int round;
  final String kind;

  static TurnReaction? fromJson(Map<String, dynamic> j) {
    final id = j['id'], from = j['from'], r = j['r'];
    if (id is! num || from is! String || r is! String) return null;
    return TurnReaction(
      id.toInt(),
      from,
      (j['name'] as String?) ?? '',
      (j['round'] as num?)?.toInt() ?? 0,
      r,
    );
  }
}

class TurnState {
  TurnState({
    required this.code,
    required this.regionId,
    required this.regionName,
    required this.bbox,
    required this.rounds,
    required this.current,
    required this.finished,
    required this.me,
    required this.myTurn,
    required this.panoId,
    required this.players,
    required this.history,
    this.updated,
    this.reactions = const [],
    this.chat = const [],
    this.chatWith,
  });

  /// Chatten med vennerne i spillet (nyeste sidst). Den samme som på vennelisten.
  final List<ChatMessage> chat;

  /// Vennekoderne på de andre i chatten (null: ikke alle har en profil).
  final List<String>? chatWith;

  /// De seneste hurtige reaktioner (nyeste sidst).
  final List<TurnReaction> reactions;

  /// Sidste aktivitet. Spillet slettes 7 dage efter.
  final DateTime? updated;
  static const lifetime = Duration(days: 7);

  /// Hele dage, til spillet slettes (null, hvis det ikke er tæt på).
  int? get daysLeft {
    final u = updated;
    if (u == null || finished) return null;
    final left = u.add(lifetime).difference(DateTime.now());
    final days = (left.inHours / 24).ceil();
    return days <= 3 ? math.max(days, 0) : null;
  }

  final String code;
  final String regionId;
  final String regionName;
  final List<double>? bbox;
  final int rounds;
  final int current;
  final bool finished;
  final String me;
  final bool myTurn;
  final String? panoId;
  final List<TurnPlayer> players;
  final List<TurnRound> history;

  bool get waitingForPlayers => players.length < 2;

  /// Dem, vi venter på i den runde, der er i gang.
  List<TurnPlayer> get waitingFor =>
      players.where((p) => !p.done && p.id != me).toList();

  /// De andre, der har spillet åbent lige nu.
  List<TurnPlayer> get othersHere =>
      players.where((p) => p.here && p.id != me && !p.left).toList();

  /// Samme spil, men med en ny liste over, hvem der er her (fra live-beskeden).
  TurnState withHere(Iterable<String> ids) {
    final set = ids.toSet();
    return TurnState(
      code: code,
      regionId: regionId,
      regionName: regionName,
      bbox: bbox,
      rounds: rounds,
      current: current,
      finished: finished,
      me: me,
      myTurn: myTurn,
      panoId: panoId,
      updated: updated,
      history: history,
      reactions: reactions,
      chat: chat,
      chatWith: chatWith,
      players: [
        for (final p in players)
          TurnPlayer(
            p.id,
            p.name,
            p.total,
            p.done,
            left: p.left,
            here: set.contains(p.id),
            uid: p.uid,
          ),
      ],
    );
  }

  TurnPlayer get mine => players.firstWhere((p) => p.id == me);

  /// Kort status til listen på forsiden.
  String get status {
    if (finished) {
      final best = [...players]..sort((a, b) => b.total.compareTo(a.total));
      return best.first.id == me
          ? tr('Du vandt! 🏆')
          : tr('{name} vandt', {'name': best.first.name});
    }
    final hereNames = othersHere.map((p) => p.name).toList();
    if (myTurn) {
      return hereNames.isEmpty
          ? tr('Din tur · runde {n} af {m}', {'n': current + 1, 'm': rounds})
          : tr('{names} er her nu – spil med!', {'names': trJoin(hereNames)});
    }
    if (waitingForPlayers) return tr('Venter på, at en ven kommer med');
    final playing = waitingFor.where((p) => p.here).map((p) => p.name).toList();
    if (playing.isNotEmpty) {
      return tr('{names} gætter nu …', {'names': trJoin(playing)});
    }
    final names = waitingFor.map((p) => p.name).toList();
    return names.isEmpty
        ? tr('Venter …')
        : tr('Venter på {names}', {'names': trJoin(names)});
  }

  static TurnState fromJson(Map<String, dynamic> j) {
    final here = ((j['here'] as List?) ?? const []).cast<String>().toSet();
    return TurnState(
      code: j['code'] as String,
      regionId: j['region'] as String,
      regionName: trRegion(j['regionName'] as String? ?? ''),
      bbox: (j['bbox'] as List?)?.map((v) => (v as num).toDouble()).toList(),
      rounds: j['rounds'] as int,
      current: j['current'] as int,
      finished: j['finished'] as bool,
      me: j['me'] as String,
      myTurn: j['myTurn'] as bool,
      panoId: j['panoId'] as String?,
      updated: j['updated'] is int
          ? DateTime.fromMillisecondsSinceEpoch(j['updated'] as int)
          : null,
      players: (j['players'] as List)
          .cast<Map<String, dynamic>>()
          .map(
            (p) => TurnPlayer(
              p['id'] as String,
              p['name'] as String,
              p['total'] as int,
              p['done'] as bool,
              left: p['left'] == true,
              here: here.contains(p['id']),
              uid: p['uid'] as String?,
            ),
          )
          .toList(),
      chat: ChatMessage.listFrom(j['chat']),
      chatWith: (j['chatWith'] as List?)?.whereType<String>().toList(),
      reactions: ((j['reactions'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TurnReaction.fromJson)
          .whereType<TurnReaction>()
          .toList(),
      history: (j['history'] as List).cast<Map<String, dynamic>>().map((h) {
        final t = h['truth'] as Map<String, dynamic>;
        return TurnRound(
          h['index'] as int,
          (t['lat'] as num).toDouble(),
          (t['lng'] as num).toDouble(),
          h['complete'] as bool,
          (h['guesses'] as List)
              .cast<Map<String, dynamic>>()
              .map(
                (g) => TurnGuess(
                  g['playerId'] as String,
                  g['name'] as String,
                  (g['lat'] as num).toDouble(),
                  (g['lng'] as num).toDouble(),
                  (g['km'] as num).toDouble(),
                  g['points'] as int,
                ),
              )
              .toList(),
        );
      }).toList(),
    );
  }
}

class TurnException implements Exception {
  TurnException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Taler med serveren om spil på skift.
class TurnApi {
  static Uri _u(String path) => Uri.parse('${Config.serverUrl}$path');

  static Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw TurnException(tr('Serveren svarede ikke ordentligt. Prøv igen.'));
    }
    if (j['error'] != null) throw TurnException(tr(j['error'] as String));
    return j;
  }

  static Future<TurnRef> create({
    required String name,
    required String region,
    required List<String> areas,
    Map<String, dynamic>? place,
    required int rounds,
    Map<String, String>? user,
    List<String> friends = const [],
  }) async {
    final r = await http
        .post(
          _u('/api/turns'),
          body: jsonEncode({
            'name': name,
            'region': region,
            if (region == 'custom') 'areas': areas,
            if (region == 'point') 'place': place,
            'rounds': rounds,
            'seconds': 0,
            'user': ?user,
            if (user != null && friends.isNotEmpty) 'friends': friends,
          }),
        )
        .timeout(const Duration(seconds: 40));
    final j = _decode(r);
    final ref = TurnRef(
      j['code'] as String,
      j['playerId'] as String,
      j['token'] as String,
    );
    await TurnStore.add(ref);
    return ref;
  }

  /// Et nyt spil med de samme venner: tilfældige indstillinger, eller samme
  /// sted igen. Vennerne får en invitation.
  static Future<TurnRef> rematch(
    TurnRef ref, {
    required bool random,
    required Map<String, String> user,
  }) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/rematch'),
          body: jsonEncode({
            'token': ref.token,
            'user': user,
            'random': random,
          }),
        )
        .timeout(const Duration(seconds: 40));
    final j = _decode(r);
    final next = TurnRef(
      j['code'] as String,
      j['playerId'] as String,
      j['token'] as String,
    );
    await TurnStore.add(next);
    return next;
  }

  static Future<TurnRef> join(
    String code,
    String name, {
    Map<String, String>? user,
  }) async {
    final r = await http
        .post(
          _u('/api/turns/${code.toUpperCase()}/join'),
          body: jsonEncode({'name': name, 'user': ?user}),
        )
        .timeout(const Duration(seconds: 20));
    final j = _decode(r);
    final ref = TurnRef(
      j['code'] as String,
      j['playerId'] as String,
      j['token'] as String,
    );
    await TurnStore.add(ref);
    return ref;
  }

  /// Finder ud af, om en kode hører til et spil på skift ('turn') eller et
  /// samtidigt spil ('room').
  static Future<String> kindOf(String code) async {
    final r = await http
        .get(_u('/api/codes/${code.toUpperCase()}'))
        .timeout(const Duration(seconds: 20));
    return _decode(r)['kind'] as String;
  }

  static Future<TurnState> view(TurnRef ref) async {
    final r = await http
        .get(_u('/api/turns/${ref.code}?token=${ref.token}'))
        .timeout(const Duration(seconds: 20));
    return TurnState.fromJson(_decode(r));
  }

  /// Giv op (eller slet spillet, hvis man er alene).
  static Future<void> leave(TurnRef ref) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/leave'),
          body: jsonEncode({'token': ref.token}),
        )
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    // Findes spillet ikke længere, er det også fint.
    if (j['error'] != null && j['error'] != 'Spillet findes ikke længere.') {
      throw TurnException(j['error'] as String);
    }
  }

  static Future<TurnState> chat(
    TurnRef ref,
    String text, {
    int? replyTo,
  }) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/chat'),
          body: jsonEncode({
            'token': ref.token,
            'text': text,
            'replyTo': ?replyTo,
          }),
        )
        .timeout(const Duration(seconds: 15));
    return TurnState.fromJson(_decode(r));
  }

  /// Anmeld en chatbesked (sendes til Plonkadonk).
  static Future<void> report(TurnRef ref, int messageId) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/report'),
          body: jsonEncode({'token': ref.token, 'id': messageId}),
        )
        .timeout(const Duration(seconds: 15));
    _decode(r);
  }

  static Future<TurnState> react(TurnRef ref, String kind) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/react'),
          body: jsonEncode({'token': ref.token, 'r': kind}),
        )
        .timeout(const Duration(seconds: 15));
    return TurnState.fromJson(_decode(r));
  }

  static Future<TurnState> guess(
    TurnRef ref,
    int round,
    double lat,
    double lng,
  ) async {
    final r = await http
        .post(
          _u('/api/turns/${ref.code}/guess'),
          body: jsonEncode({
            'token': ref.token,
            'round': round,
            'lat': lat,
            'lng': lng,
          }),
        )
        .timeout(const Duration(seconds: 20));
    return TurnState.fromJson(_decode(r));
  }
}

/// Spillene på skift, man er med i, gemt på telefonen.
class TurnStore {
  static const _key = 'turn_games';

  static Future<List<TurnRef>> all() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? [];
    return raw
        .map((s) => TurnRef.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList();
  }

  static Future<void> _save(List<TurnRef> refs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      refs.map((r) => jsonEncode(r.toJson())).toList(),
    );
  }

  static Future<void> add(TurnRef ref) async {
    final refs = (await all()).where((r) => r.code != ref.code).toList();
    await _save([ref, ...refs]);
  }

  static Future<void> remove(String code) async {
    await _save((await all()).where((r) => r.code != code).toList());
    // Huskes, så spillet ikke dukker op igen fra vennelisten.
    final prefs = await SharedPreferences.getInstance();
    final h = prefs.getStringList('turn_hidden') ?? [];
    if (!h.contains(code)) {
      await prefs.setStringList('turn_hidden', [...h, code]);
    }
  }

  static Future<List<String>> hidden() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('turn_hidden') ?? [];
  }
}
