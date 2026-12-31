import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'chat.dart';
import 'config.dart';

/// Live-forbindelse til chatten, mens den er åben på skærmen: nye beskeder
/// og "skriver …" kommer med det samme. Hemmeligheden sendes i forbindelsens
/// første besked, ikke i adressen. Forbindelsen genoprettes af sig selv.
class ChatLive {
  ChatLive(this.withUids, {required this.onMessage, required this.onTyping});

  final List<String> withUids;

  /// Der er kommet en ny besked. [m] er selve beskeden, hvis serveren sendte
  /// den med; ellers skal chatten hentes igen.
  final void Function(ChatMessage? m) onMessage;

  /// [from] skriver ([typing]) eller er holdt op.
  final void Function(String from, String name, bool typing) onTyping;

  /// Kan sættes i test.
  static WebSocketChannel Function(Uri uri) connect = WebSocketChannel.connect;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping;
  Timer? _retry;
  var _wait = const Duration(seconds: 1);
  var _stopped = true;
  var _ready = false;
  DateTime? _lastTyping;

  /// Er forbindelsen oppe og logget ind?
  bool get connected => _ready;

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

  /// Kaldes, mens man skriver. Sendes højst hvert tredje sekund.
  void typing() {
    final now = DateTime.now();
    if (_lastTyping != null &&
        now.difference(_lastTyping!) < const Duration(seconds: 3)) {
      return;
    }
    _lastTyping = now;
    _send({'type': 'typing'});
  }

  /// Kaldes, når man har sendt eller tømt feltet.
  void stoppedTyping() {
    if (_lastTyping == null) return;
    _lastTyping = null;
    _send({'type': 'stopped'});
  }

  void _send(Map<String, Object?> msg) {
    if (!_ready) return;
    try {
      _channel?.sink.add(jsonEncode(msg));
    } catch (_) {}
  }

  Future<void> _open() async {
    if (_stopped) return;
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id == null || secret == null || _stopped) return;
    final uri = Uri.parse('${Config.wsUrl}/ws/chat')
        .replace(queryParameters: {'u': id, 'with': withUids.join(',')});
    try {
      final ch = connect(uri);
      _channel = ch;
      _sub = ch.stream.listen(
        _message,
        onError: (_) => _lost(ch),
        onDone: () => _lost(ch),
      );
      ch.ready.then((_) {
        try {
          ch.sink.add(jsonEncode({'type': 'hello', 'secret': secret}));
        } catch (_) {}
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
      if (j is! Map) return;
      switch (j['type']) {
        case 'ready':
          _ready = true;
          _wait = const Duration(seconds: 1);
          // Måske kom der noget, mens forbindelsen var nede.
          onMessage(null);
        case 'message':
          final from = j['from'];
          if (from is String) onTyping(from, '', false);
          final m = j['m'];
          onMessage(m is Map<String, dynamic> ? ChatMessage.fromJson(m) : null);
        case 'typing':
        case 'stopped':
          final from = j['from'], name = j['name'];
          if (from is String) {
            onTyping(from, name is String ? name : '', j['type'] == 'typing');
          }
      }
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
    _ready = false;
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
