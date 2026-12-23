import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/turn_live.dart';
import 'package:geogaet/turns.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// En falsk WebSocket, testen selv kan sende beskeder ind i.
class FakeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final incoming = StreamController<dynamic>();
  final sent = <dynamic>[];
  late final _sink = _Sink(sent);

  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  WebSocketSink get sink => _sink;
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
  _Sink(this.sent);
  final List<dynamic> sent;
  @override
  void add(dynamic data) => sent.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) async {}
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done => Future.value();
}

void main() {
  test('live-beskeder giver opdatering og hvem der er her', () async {
    final channels = <FakeChannel>[];
    final uris = <Uri>[];
    TurnLive.connect = (uri) {
      uris.add(uri);
      final ch = FakeChannel();
      channels.add(ch);
      return ch;
    };
    var updates = 0;
    List<String>? here;
    final live = TurnLive(
      TurnRef('ABC123', '1', 'tok'),
      onUpdate: () => updates++,
      onHere: (ids) => here = ids,
    )..start();
    expect(uris.single.path, '/ws/turn/ABC123');
    expect(uris.single.queryParameters['token'], 'tok');
    channels.last.incoming.add('{"type":"update","here":["1","2"]}');
    await Future<void>.delayed(Duration.zero);
    expect(updates, 1);
    expect(here, ['1', '2']);
    // Svar på ping og ukendte beskeder giver ingen opdatering.
    channels.last.incoming.add('{"type":"pong"}');
    channels.last.incoming.add('ikke json');
    await Future<void>.delayed(Duration.zero);
    expect(updates, 1);
    live.stop();
  });

  test('presence vises i status og på spillerne', () {
    forceLanguage(danish: true);
    final s = TurnState.fromJson({
      'code': 'ABC123',
      'region': 'dk',
      'regionName': 'Danmark',
      'rounds': 5,
      'current': 1,
      'finished': false,
      'me': '1',
      'myTurn': false,
      'here': ['1', '2'],
      'players': [
        {'id': '1', 'name': 'Rasmus', 'total': 3000, 'done': true},
        {'id': '2', 'name': 'Maja', 'total': 2500, 'done': false},
      ],
      'history': [],
    });
    expect(s.othersHere.map((p) => p.name), ['Maja']);
    expect(s.status, contains('Maja gætter nu'));
    final gone = s.withHere(['1']);
    expect(gone.othersHere, isEmpty);
    expect(gone.status, contains('Venter på Maja'));
  });
}
