import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';

enum Phase {
  connecting,
  matchmaking,
  lobby,
  loading,
  round,
  result,
  finished,
  error,
}

class PlayerInfo {
  final String id;
  final String name;
  final int score;
  final bool connected;
  PlayerInfo(this.id, this.name, this.score, this.connected);
}

class GuessResult {
  final String playerId;
  final String name;
  final double? lat;
  final double? lng;
  final double? km;
  final int points;
  final int total;
  GuessResult(
    this.playerId,
    this.name,
    this.lat,
    this.lng,
    this.km,
    this.points,
    this.total,
  );
}

class Standing {
  final String playerId;
  final String name;
  final int total;
  Standing(this.playerId, this.name, this.total);
}

/// Holder forbindelsen til serveren og hele spillets tilstand.
class GameClient extends ChangeNotifier {
  GameClient({
    required this.name,
    required this.regionId,
    this.rounds = 5,
    this.seconds = 90,
    this.areaIds = const [],
  });

  /// Valgte kommuner/postnumre, når regionId er 'custom'.
  final List<String> areaIds;

  /// Områdets afgrænsning [minLng, minLat, maxLng, maxLat] ved egne områder.
  List<double>? bbox;

  final String name;
  String regionId;

  /// Antal runder og sekunder pr. runde (0 = ingen tidsgrænse).
  /// Sendes med, når man opretter et spil; serveren melder de gældende værdier tilbage.
  int rounds;
  int seconds;

  Phase phase = Phase.connecting;
  String? errorMessage;

  // Matchmaking
  int waiting = 0;

  // Rummet
  String? code;
  String? playerId;
  String? hostId;
  String regionName = '';
  bool quick = false;
  bool solo = false;
  List<PlayerInfo> players = [];

  // Runden
  int roundIndex = 0;
  int roundTotal = 5;
  String? panoId;
  DateTime? deadline;
  int guessedCount = 0;
  bool hasGuessed = false;

  // Resultater
  double? truthLat;
  double? truthLng;
  List<GuessResult> results = [];
  DateTime? nextAt;
  bool lastRound = false;
  List<Standing> standings = [];

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _ping;
  bool _disposed = false;

  bool get isHost => playerId != null && playerId == hostId;

  // ------------------------------------------------------------ start

  /// Spil alene: et rum uden andre, der starter med det samme.
  Future<void> playSolo() async {
    solo = true;
    await createAndJoin();
  }

  /// Opret et rum med kode, som vennerne kan deltage i.
  Future<void> createAndJoin() async {
    try {
      final res = await http.post(
        Uri.parse('${Config.serverUrl}/api/rooms'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'region': regionId,
          if (regionId == 'custom') 'areas': areaIds,
          'rounds': rounds,
          'seconds': seconds,
        }),
      );
      if (res.statusCode == 400) {
        final err =
            (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['error'] as String?;
        _fail(err ?? 'Ugyldige indstillinger.');
        return;
      }
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final code =
          (jsonDecode(res.body) as Map<String, dynamic>)['code'] as String;
      joinRoom(code);
    } catch (e) {
      _fail('Kunne ikke kontakte serveren. Tjek din forbindelse.');
    }
  }

  /// Deltag i et rum med en kode.
  void joinRoom(String code) {
    _close();
    phase = Phase.connecting;
    this.code = code.toUpperCase().trim();
    _notify();
    final uri = Uri.parse(
      '${Config.wsUrl}/ws/room/${this.code}?name=${Uri.encodeQueryComponent(name)}',
    );
    _open(uri, _onRoomMessage);
  }

  /// Find tilfældige modspillere i samme region.
  void findOpponents() {
    _close();
    phase = Phase.matchmaking;
    waiting = 1;
    _notify();
    final uri = Uri.parse(
      '${Config.wsUrl}/ws/quick?name=${Uri.encodeQueryComponent(name)}&region=$regionId',
    );
    _open(uri, (msg) {
      switch (msg['type']) {
        case 'queue':
          waiting = msg['waiting'] as int;
          regionName = msg['region'] as String? ?? regionName;
          _notify();
        case 'matched':
          joinRoom(msg['code'] as String);
      }
    });
  }

  // ------------------------------------------------------------ handlinger

  void start() => _send({'type': 'start'});

  void guess(double lat, double lng) {
    if (hasGuessed) return;
    hasGuessed = true;
    _send({'type': 'guess', 'lat': lat, 'lng': lng});
    _notify();
  }

  // ------------------------------------------------------------ beskeder

  void _onRoomMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'welcome':
        playerId = msg['playerId'] as String;
      case 'room':
        code = msg['code'] as String;
        hostId = msg['hostId'] as String?;
        regionId = msg['region'] as String;
        regionName = msg['regionName'] as String;
        quick = msg['quick'] as bool;
        rounds = msg['rounds'] as int;
        seconds = msg['seconds'] as int? ?? 90;
        bbox = (msg['bbox'] as List?)
            ?.map((v) => (v as num).toDouble())
            .toList();
        players = (msg['players'] as List)
            .cast<Map<String, dynamic>>()
            .map(
              (p) => PlayerInfo(
                p['id'] as String,
                p['name'] as String,
                p['score'] as int,
                p['connected'] as bool,
              ),
            )
            .toList();
        if (msg['phase'] == 'lobby' &&
            (phase == Phase.connecting || phase == Phase.loading)) {
          phase = Phase.lobby;
          if (solo && isHost) start();
        }
      case 'loading':
        phase = Phase.loading;
      case 'round':
        phase = Phase.round;
        roundIndex = msg['index'] as int;
        roundTotal = msg['total'] as int;
        panoId = msg['panoId'] as String;
        final secs = msg['seconds'] as int? ?? 0;
        deadline = secs > 0
            ? DateTime.now().add(Duration(seconds: secs))
            : null;
        guessedCount = 0;
        hasGuessed = false;
      case 'guessed':
        guessedCount = msg['count'] as int;
      case 'roundResult':
        phase = Phase.result;
        final truth = msg['truth'] as Map<String, dynamic>;
        truthLat = (truth['lat'] as num).toDouble();
        truthLng = (truth['lng'] as num).toDouble();
        lastRound = msg['isLast'] as bool;
        nextAt = DateTime.now().add(const Duration(seconds: 10));
        results = (msg['guesses'] as List)
            .cast<Map<String, dynamic>>()
            .map(
              (g) => GuessResult(
                g['playerId'] as String,
                g['name'] as String,
                (g['lat'] as num?)?.toDouble(),
                (g['lng'] as num?)?.toDouble(),
                (g['km'] as num?)?.toDouble(),
                g['points'] as int,
                g['total'] as int,
              ),
            )
            .toList();
      case 'final':
        phase = Phase.finished;
        standings = (msg['standings'] as List)
            .cast<Map<String, dynamic>>()
            .map(
              (s) => Standing(
                s['playerId'] as String,
                s['name'] as String,
                s['total'] as int,
              ),
            )
            .toList();
        _close();
      case 'error':
        _fail(msg['message'] as String? ?? 'Der skete en fejl.');
        return;
    }
    _notify();
  }

  // ------------------------------------------------------------ forbindelse

  void _open(Uri uri, void Function(Map<String, dynamic>) onMessage) {
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;
    _sub = channel.stream.listen(
      (data) {
        try {
          onMessage(jsonDecode(data as String) as Map<String, dynamic>);
        } catch (e) {
          debugPrint('Ugyldig besked: $e');
        }
      },
      onError: (_) => _connectionLost(channel),
      onDone: () => _connectionLost(channel),
    );
    // Holder forbindelsen i live gennem mobilnetværk, der lukker tavse forbindelser.
    _ping = Timer.periodic(
      const Duration(seconds: 25),
      (_) => _send({'type': 'ping'}),
    );
  }

  void _connectionLost(WebSocketChannel channel) {
    // En gammel forbindelse, vi selv har lukket.
    if (channel != _channel) return;
    if (phase == Phase.finished || phase == Phase.error) return;
    _fail('Forbindelsen til spillet blev afbrudt.');
  }

  void _send(Map<String, dynamic> msg) {
    try {
      _channel?.sink.add(jsonEncode(msg));
    } catch (_) {}
  }

  void _fail(String message) {
    errorMessage = message;
    phase = Phase.error;
    _close();
    _notify();
  }

  void _close() {
    _ping?.cancel();
    _ping = null;
    _sub?.cancel();
    _sub = null;
    final ch = _channel;
    _channel = null;
    ch?.sink.close();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _close();
    super.dispose();
  }
}
