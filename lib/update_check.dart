import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'version.dart';

/// En nyere version, der kan hentes.
class UpdateInfo {
  const UpdateInfo(this.version, this.url, {this.build = 0});
  final String version;
  final int build;
  final Uri url;

  /// Det, der vises: "0.26" eller "0.26 (build 104)", når kun buildet er nyt.
  String get label {
    final short = version.endsWith('.0')
        ? version.substring(0, version.length - 2)
        : version;
    return build > 0 && version == appVersion ? '$short (build $build)' : short;
  }

  /// Nøgle for "skjul beskeden" – så et nyere build viser den igen.
  String get key => build > 0 ? '$version+$build' : version;
}

/// Er versionen [a] nyere end [b]? ("0.24.0" mod "0.23.1")
bool isNewer(String a, String b) {
  List<int> parts(String v) =>
      v.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}

/// Spørger serveren, om der er en nyere version til denne platform.
/// Svarer null, hvis der ikke er, hvis man har lukket beskeden for netop den
/// version, eller hvis noget går galt (det er aldrig vigtigt nok til en fejl).
class UpdateCheck {
  static const _dismissedKey = 'update_dismissed';

  /// Kan sættes i test.
  static http.Client? client;
  static String? platformOverride;

  static String? get _platform {
    if (platformOverride != null) return platformOverride;
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => null,
    };
  }

  static Future<UpdateInfo?> check() async {
    final platform = _platform;
    if (platform == null) return null;
    try {
      final c = client ?? http.Client();
      final res = await c
          .get(Uri.parse('${Config.serverUrl}/api/version'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      final entry = data is Map ? data[platform] : null;
      if (entry is! Map) return null;
      final version = entry['version'], url = entry['url'];
      if (version is! String || url is! String) return null;
      final build = entry['build'] is num ? (entry['build'] as num).toInt() : 0;
      // Nyere version – eller samme version med et nyere build.
      final newer =
          isNewer(version, appVersion) ||
          (version == appVersion && appBuild > 0 && build > appBuild);
      if (!newer) return null;
      final info = UpdateInfo(version, Uri.parse(url), build: build);
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_dismissedKey) == info.key) return null;
      return info;
    } catch (_) {
      return null;
    }
  }

  /// Skjul beskeden, indtil en endnu nyere version kommer.
  static Future<void> dismiss(UpdateInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedKey, info.key);
  }
}
