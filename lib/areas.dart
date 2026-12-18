import 'l10n.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// En kommune (`k0350`) eller et postnummer (`p4060`).
class Area {
  final String id;
  final String name;
  const Area(this.id, this.name);

  bool get isKommune => id.startsWith('k');

  factory Area.fromJson(Map<String, dynamic> j) =>
      Area(j['id'] as String, j['n'] as String);
  Map<String, dynamic> toJson() => {'id': id, 'n': name};

  @override
  bool operator ==(Object other) => other is Area && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

const maxAreas = 10;

/// Henter listen over alle kommuner og postnumre fra serveren (én gang pr. app-start).
class AreaCatalog {
  static List<Area>? _cache;

  /// Til tests: læg en færdig liste i cachen, så der ikke hentes fra nettet.
  static void seed(List<Area> areas) => _cache = areas;

  static Future<List<Area>> load() async {
    if (_cache != null) return _cache!;
    final res = await http.get(Uri.parse('${Config.serverUrl}/api/areas'));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final list = (jsonDecode(utf8.decode(res.bodyBytes)) as List)
        .cast<Map<String, dynamic>>()
        .map(Area.fromJson)
        .toList();
    return _cache = list;
  }
}

/// Husker de valgte områder mellem app-starter.
class AreaSelection {
  static const _key = 'areas';

  static Future<List<Area>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .cast<Map<String, dynamic>>()
          .map(Area.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> write(List<Area> areas) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(areas.map((a) => a.toJson()).toList()),
    );
  }

  static String summary(List<Area> areas) {
    if (areas.isEmpty) return tr('Vælg område');
    if (areas.length == 1) return areas.first.name;
    return tr('{n} områder', {'n': areas.length});
  }
}
