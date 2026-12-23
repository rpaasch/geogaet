import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'l10n.dart';
import 'push.dart';

/// Profilen, man får ved at logge ind med e-mail.
class LoginResult {
  const LoginResult(this.id, this.secret, this.name, this.email);
  final String id;
  final String secret;
  final String name;
  final String email;
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Log ind med e-mail: serveren sender en mail med et link og en sekscifret
/// kode. Enten åbner linket appen (plonkadonk://login/NØGLE/TOKEN), eller
/// man skriver koden i appen.
class AuthApi {
  static Uri _u(String p) => Uri.parse('${Config.serverUrl}$p');

  static Future<Map<String, String>?> _user() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    final secret = prefs.getString('user_secret');
    return id == null || secret == null ? null : {'id': id, 'secret': secret};
  }

  static Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await http
        .post(
          _u(path),
          headers: {'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (j['error'] != null) throw AuthException(j['error'] as String);
    return j;
  }

  /// Send en login-mail. Er man allerede en profil på telefonen, bliver en ny
  /// e-mail knyttet til den.
  static Future<void> start(String email) async {
    await _post('/api/auth/start', {
      'email': email.trim(),
      'user': await _user(),
      'lang': isDanish ? 'da' : 'en',
    });
  }

  static Future<LoginResult> _verify(Map<String, dynamic> body) async {
    final prefs = await SharedPreferences.getInstance();
    final j = await _post('/api/auth/verify', {
      ...body,
      'user': await _user(),
      'name': prefs.getString('name') ?? '',
      'lang': isDanish ? 'da' : 'en',
    });
    return LoginResult(
      j['id'] as String,
      j['secret'] as String,
      j['name'] as String,
      j['email'] as String,
    );
  }

  static Future<LoginResult> verifyCode(String email, String code) =>
      _verify({'email': email.trim(), 'code': code});

  static Future<LoginResult> verifyLink(String key, String token) =>
      _verify({'key': key, 'token': token});

  /// (nøgle, token) fra et login-link, eller null.
  static (String, String)? linkFromUri(Uri uri) {
    if (uri.scheme != 'plonkadonk' || uri.host != 'login') return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final hex = RegExp(r'^[0-9a-f]{32}$');
    if (segs.length < 2 || !hex.hasMatch(segs[0]) || !hex.hasMatch(segs[1])) {
      return null;
    }
    return (segs[0], segs[1]);
  }

  /// Er det en anden profil end den, telefonen har nu?
  static Future<bool> replacesProfile(LoginResult r) async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('user_id');
    return id != null && id != r.id;
  }

  /// Gem profilen på telefonen.
  static Future<void> apply(LoginResult r) async {
    final prefs = await SharedPreferences.getInstance();
    // Den gamle profil skal ikke længere have notifikationer på denne telefon.
    final oldId = prefs.getString('user_id');
    final oldSecret = prefs.getString('user_secret');
    if (oldId != null && oldSecret != null && oldId != r.id) {
      await Push.forget(oldId, oldSecret);
    }
    await prefs.setString('user_id', r.id);
    await prefs.setString('user_secret', r.secret);
    await prefs.setString('name', r.name);
    await prefs.setString('email', r.email);
    await prefs.setBool('asked_name', true);
    await Push.register();
  }
}
