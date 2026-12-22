import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'areas.dart';
import 'places.dart';

/// Hvordan et spil er sat op: hvor, hvor mange runder og hvor lang tid.
/// Huskes fra gang til gang, så man oftest bare kan trykke Start.
class GameSettings {
  GameSettings({
    this.region = 'dk',
    this.areas = const [],
    this.place,
    this.rounds = 5,
    this.seconds = 90,
    this.who = 'solo',
    this.turnBased = false,
  });

  /// Sidste valg under "Hvem?": solo | friends | random.
  final String who;

  /// Med venner: på skift (true) eller samtidig (false).
  final bool turnBased;

  /// dk | cities | eu | world | custom (egne områder) | point (hvor som helst)
  final String region;
  final List<Area> areas;

  /// Stedet ved "hvor som helst".
  final Place? place;
  final int rounds;

  /// 0 = ingen tidsgrænse.
  final int seconds;

  bool get custom => region == 'custom';
  bool get point => region == 'point';

  /// Om man kan starte (egne områder/et sted skal være valgt).
  bool get ready => !(custom && areas.isEmpty) && !(point && place == null);

  GameSettings copyWith({
    String? region,
    List<Area>? areas,
    Place? place,
    int? rounds,
    int? seconds,
    String? who,
    bool? turnBased,
  }) => GameSettings(
    who: who ?? this.who,
    turnBased: turnBased ?? this.turnBased,
    region: region ?? this.region,
    areas: areas ?? this.areas,
    place: place ?? this.place,
    rounds: rounds ?? this.rounds,
    seconds: seconds ?? this.seconds,
  );

  /// Felterne, der beskriver området, når et spil oprettes på serveren.
  Map<String, dynamic> get request => {
    'region': region,
    if (custom) 'areas': areas.map((a) => a.id).toList(),
    if (point && place != null) 'place': place!.toRequest(),
  };

  static Future<GameSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    Place? place;
    try {
      final raw = prefs.getString('place');
      if (raw != null) {
        place = Place.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    var region = prefs.getString('region') ?? 'dk';
    if (region == 'point' && place == null) region = 'dk';
    return GameSettings(
      region: region,
      areas: await AreaSelection.read(),
      place: place,
      rounds: prefs.getInt('rounds') ?? 5,
      seconds: prefs.getInt('seconds') ?? 90,
      who: prefs.getString('who') ?? 'solo',
      turnBased: prefs.getBool('turn_based') ?? false,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('region', region);
    await prefs.setInt('rounds', rounds);
    await prefs.setInt('seconds', seconds);
    await prefs.setString('who', who);
    await prefs.setBool('turn_based', turnBased);
    await AreaSelection.write(areas);
    if (place != null) {
      await prefs.setString('place', jsonEncode(place!.toJson()));
    }
  }
}
