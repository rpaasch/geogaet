import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'config.dart';

/// Live-forbindelse for hele appen: serveren siger til med det samme, når et
/// spil ændrer sig ("turn"), der kommer en besked ("chat"), eller det røde
/// tal skifter ("badge"). Forsiden og listen over samtaler lytter med.
/// Hemmeligheden sendes i første besked, ikke i adressen.
class MeLive {
  MeLive._();
  static final instance = MeLive._();

  /// Kan sættes i test.
  static WebSocketChannel Function(Uri uri) connect = WebSocketChannel.connect;

  final _events = StreamController<Map<String, dynamic>>.broadcast();

  /// Hændelser fra serveren: {'type': 'turn' | 'chat' | 'badge' | 'ready', …}.
  /// "ready" kommer, hver gang forbindelsen (igen) er oppe – hent alt da.
  Stream<Map<String, dynamic>> get events => _events.stream;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping;
  Timer? _retry;
  var _wait = const Duration(seconds: 1);
  var _users = 0;
  var _ready = false;

  bool get connected => _ready;

  /// Hver skærm, der vil have hændelser, kalder start og senere stop.
  void start() {
    _users++;
    if (_users == 1) _open();
  }

  void stop() {
    if (_users == 0) return;
    _users--;
    if (_users == 0) {
      _retry?.cancel();
      _close();
    }
  }

  /// Appen kom tilbage fra baggrunden: forbind igen med det samme.
  void wake() {
    if (_users == 0 || _ready) return;
    _retry?.cancel();
    _wait = const Duration(seconds: 1);
    _close();
    _open();
  }

  /// Appen gik i baggrunden: telefonen lukker alligevel forbindelsen.
  void sleep() {
    _retry?.cancel();
    _close();
  }

  Future<void> _open() async {
    if (_users == 0 || _channel != null) return;
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id == null || secret == null || _users == 0 || _channel != null) return;
    final uri = Uri.parse('${Config.wsUrl}/ws/me')
        .replace(queryParameters: {'u': id});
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
      if (j is! Map<String, dynamic>) return;
      if (j['type'] == 'pong') return;
      if (j['type'] == 'ready') {
        _ready = true;
        _wait = const Duration(seconds: 1);
      }
      _events.add(j);
    } catch (_) {}
  }

  void _lost(WebSocketChannel ch) {
    if (_channel != ch) return;
    _close();
    _schedule();
  }

  void _schedule() {
    if (_users == 0) return;
    _retry?.cancel();
    _retry = Timer(_wait, _open);
    final next = _wait * 2;
    _wait = next > const Duration(seconds: 20)
        ? const Duration(seconds: 20)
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
