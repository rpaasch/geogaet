import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';
import 'turns.dart';

/// Live-forbindelse til ét spil med venner, mens det er åbent på skærmen.
///
/// Serveren sender en kort besked, hver gang spillet ændrer sig (et gæt, en ny
/// spiller, en der giver op), og hvem der har spillet åbent. Appen henter så
/// spillet igen. Forbindelsen genoprettes af sig selv, hvis den falder.
class TurnLive {
  TurnLive(this.ref, {required this.onUpdate, required this.onHere});

  final TurnRef ref;

  /// Spillet er ændret – hent det igen.
  final void Function() onUpdate;

  /// Dem, der har spillet åbent lige nu (spiller-id'er).
  final void Function(List<String> ids) onHere;

  /// Kan sættes i test.
  static WebSocketChannel Function(Uri uri) connect = WebSocketChannel.connect;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping;
  Timer? _retry;
  var _wait = const Duration(seconds: 2);
  var _stopped = true;

  /// Er forbindelsen oppe? (Ellers kigger skærmen selv efter ændringer.)
  bool get connected => _channel != null;

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _open();
  }

  void stop() {
    _stopped = true;
    _retry?.cancel();
    _close();
  }

  void _open() {
    if (_stopped) return;
    final uri = Uri.parse('${Config.wsUrl}/ws/turn/${ref.code}')
        .replace(queryParameters: {'token': ref.token});
    try {
      final ch = connect(uri);
      _channel = ch;
      _sub = ch.stream.listen(
        _message,
        onError: (_) => _lost(ch),
        onDone: () => _lost(ch),
      );
      ch.ready.then((_) {
        _wait = const Duration(seconds: 2);
      }, onError: (_) => _lost(ch));
      // Holder forbindelsen i live gennem mobilnet og routere.
      _ping = Timer.periodic(const Duration(seconds: 30), (_) {
        try {
          ch.sink.add('ping');
        } catch (_) {}
      });
    } catch (_) {
      _schedule();
    }
  }

  void _message(dynamic data) {
    if (data is! String) return;
    try {
      final j = jsonDecode(data);
      if (j is! Map || j['type'] != 'update') return;
      final here = (j['here'] as List?)?.whereType<String>().toList();
      if (here != null) onHere(here);
      onUpdate();
    } catch (_) {}
  }

  void _lost(WebSocketChannel ch) {
    if (_channel != ch) return;
    _close();
    _schedule();
  }

  void _schedule() {
    if (_stopped) return;
    _retry?.cancel();
    _retry = Timer(_wait, _open);
    final next = _wait * 2;
    _wait = next > const Duration(seconds: 30)
        ? const Duration(seconds: 30)
        : next;
  }

  void _close() {
    _ping?.cancel();
    _ping = null;
    _sub?.cancel();
    _sub = null;
    final ch = _channel;
    _channel = null;
    try {
      ch?.sink.close();
    } catch (_) {}
  }
}
