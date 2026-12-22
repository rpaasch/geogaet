import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'l10n.dart';

/// Et sted hvor som helst på jorden, med en radius at spille inden for.
class Place {
  const Place({
    required this.name,
    required this.lat,
    required this.lng,
    this.detail = '',
    this.km = 10,
  });

  final String name;

  /// Fx "Valloniet, Belgien" – så man kan skelne Waterloo fra Waterloo.
  final String detail;
  final double lat;
  final double lng;

  /// Radius i km (en af [radiusChoices]).
  final int km;

  static const radiusChoices = [1, 3, 10, 30, 100, 300];

  Place withKm(int km) =>
      Place(name: name, detail: detail, lat: lat, lng: lng, km: km);

  /// Sidste del af [detail], typisk landet.
  String get country {
    final parts = detail.split(', ');
    return parts.isEmpty ? '' : parts.last;
  }

  factory Place.fromJson(Map<String, dynamic> j) {
    final km = (j['km'] as num?)?.toInt() ?? 10;
    return Place(
      name: j['name'] as String,
      detail: j['detail'] as String? ?? '',
      lat: (j['lat'] as num).toDouble(),
      lng: (j['lng'] as num).toDouble(),
      km: radiusChoices.contains(km) ? km : 10,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'detail': detail,
    'lat': lat,
    'lng': lng,
    'km': km,
  };

  /// Det, serveren skal have, når spillet oprettes.
  Map<String, dynamic> toRequest() => {
    'name': name,
    'lat': lat,
    'lng': lng,
    'km': km,
  };
}

class PlaceSearch {
  static Future<List<Place>> search(String query) async {
    final q = query.trim();
    if (q.length < 2) return [];
    final res = await http
        .get(
          Uri.parse(
            '${Config.serverUrl}/api/places',
          ).replace(queryParameters: {'q': q, 'lang': isDanish ? 'da' : 'en'}),
        )
        .timeout(const Duration(seconds: 15));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is Map && body['error'] != null) {
      throw Exception(tr(body['error'] as String));
    }
    return (body as List)
        .cast<Map<String, dynamic>>()
        .map(Place.fromJson)
        .toList();
  }

  /// Hvor mange Street View-steder serveren kunne finde i området (højst 3).
  /// null, hvis tjekket ikke kunne gennemføres – så lader vi det gå.
  static Future<int?> coverage(Place p) async {
    try {
      final res = await http
          .get(
            Uri.parse('${Config.serverUrl}/api/places/check').replace(
              queryParameters: {
                'lat': '${p.lat}',
                'lng': '${p.lng}',
                'km': '${p.km}',
              },
            ),
          )
          .timeout(const Duration(seconds: 25));
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map && j['found'] is num) return (j['found'] as num).toInt();
      return null;
    } catch (_) {
      return null;
    }
  }
}
