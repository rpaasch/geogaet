// Token-metoden er markeret forældet til fordel for "registrering via FID",
// men den er stadig standard og den, serveren sender til.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'l10n.dart';

/// Notifikationer: "din tur", "en ven er med", "spillet er slut" og invitationer.
///
/// Firebase-oplysningerne kommer fra GitHub-secrets via --dart-define, så de
/// aldrig ligger i repoet. Mangler de (fx i test), gør denne klasse ingenting.
class Push {
  static const _apiKeyIos = String.fromEnvironment('FB_API_KEY_IOS');
  static const _appIdIos = String.fromEnvironment('FB_APP_ID_IOS');
  static const _apiKeyAndroid = String.fromEnvironment('FB_API_KEY_ANDROID');
  static const _appIdAndroid = String.fromEnvironment('FB_APP_ID_ANDROID');
  static const _senderId = String.fromEnvironment('FB_SENDER_ID');
  static const _projectId = String.fromEnvironment('FB_PROJECT_ID');

  static const _askedKey = 'push_asked';
  static bool _ready = false;

  /// Spilkoder fra notifikationer, man har trykket på.
  static final _opened = StreamController<String>.broadcast();
  static final _received = StreamController<Map<String, dynamic>>.broadcast();

  /// Notifikationer, der kommer, mens appen er åben.
  static Stream<Map<String, dynamic>> get received => _received.stream;
  static Stream<String> get opened => _opened.stream;

  /// Koden fra den notifikation, der åbnede appen (hentes én gang).
  static String? _initialCode;
  static String? takeInitialCode() {
    final c = _initialCode;
    _initialCode = null;
    return c;
  }

  static FirebaseOptions? get _options {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS when _apiKeyIos.isNotEmpty && _appIdIos.isNotEmpty =>
        const FirebaseOptions(
          apiKey: _apiKeyIos,
          appId: _appIdIos,
          messagingSenderId: _senderId,
          projectId: _projectId,
          iosBundleId: 'dk.rpaasch.geogaet',
        ),
      TargetPlatform.android
          when _apiKeyAndroid.isNotEmpty && _appIdAndroid.isNotEmpty =>
        const FirebaseOptions(
          apiKey: _apiKeyAndroid,
          appId: _appIdAndroid,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      _ => null,
    };
  }

  static String get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// Hvor en notifikation fører hen: spillets kode, eller "chat:NØGLE|Navn"
  /// for en besked i chatten med venner uden for et spil.
  static String? target(Map<String, dynamic>? data) {
    final code = data?['code'];
    if (code is String && code.isNotEmpty) return code;
    final chat = data?['chat'];
    if (chat is String && chat.isNotEmpty) {
      return 'chat:$chat|${data?['name'] ?? ''}';
    }
    return null;
  }

  /// Kaldes ved start. Har man allerede sagt ja, sendes adressen til serveren.
  static Future<void> init() async {
    final options = _options;
    if (options == null) return;
    try {
      await Firebase.initializeApp(options: options);
      _ready = true;
      final m = FirebaseMessaging.instance;
      _initialCode = target((await m.getInitialMessage())?.data);
      // Kommer der noget, mens appen er åben, opdateres de røde markeringer.
      FirebaseMessaging.onMessage.listen((msg) => _received.add(msg.data));
      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final t = target(msg.data);
        if (t != null) _opened.add(t);
      });
      m.onTokenRefresh.listen((t) => _send(t));
      final s = await m.getNotificationSettings();
      if (s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional) {
        unawaited(register());
      }
    } catch (e) {
      debugPrint('Notifikationer kunne ikke startes: $e');
    }
  }

  /// Spørg om lov – kun første gang (kaldes, når man starter eller kommer med
  /// i et spil med venner, så man forstår, hvorfor appen spørger).
  static Future<void> askOnce() async {
    if (!_ready) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) == true) return;
    await prefs.setBool(_askedKey, true);
    try {
      final s = await FirebaseMessaging.instance.requestPermission();
      if (s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional) {
        await register();
      }
    } catch (_) {}
  }

  /// Send telefonens adresse til serveren (igen), fx efter skift af profil.
  static Future<void> register() async {
    if (!_ready) return;
    try {
      final m = FirebaseMessaging.instance;
      if (_platform == 'ios') {
        // Apple skal først give telefonen en adresse.
        for (var i = 0; i < 10 && await m.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final t = await m.getToken();
      if (t != null) await _send(t);
    } catch (e) {
      debugPrint('Notifikationer: $e');
    }
  }

  /// Glem telefonen for en profil, man forlader (ved skift til en anden).
  static Future<void> forget(String userId, String secret) async {
    if (!_ready) return;
    try {
      final t = await FirebaseMessaging.instance.getToken();
      if (t == null) return;
      await http
          .post(
            Uri.parse('${Config.serverUrl}/api/users/$userId/push'),
            body: jsonEncode({'secret': secret, 'token': t, 'remove': true}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  static Future<void> _send(String token) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    if (id == null || secret == null) return;
    try {
      await http
          .post(
            Uri.parse('${Config.serverUrl}/api/users/$id/push'),
            body: jsonEncode({
              'secret': secret,
              'token': token,
              'platform': _platform,
              'lang': isDanish ? 'da' : 'en',
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {}
  }
}
