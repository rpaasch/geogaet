import 'package:shared_preferences/shared_preferences.dart';

import 'areas.dart';

/// Hvordan et spil er sat op: hvor, hvor mange runder og hvor lang tid.
/// Huskes fra gang til gang, så man oftest bare kan trykke Start.
class GameSettings {
  GameSettings({
    this.region = 'dk',
    this.areas = const [],
    this.rounds = 5,
    this.seconds = 90,
  });

  final String region;
  final List<Area> areas;
  final int rounds;

  /// 0 = ingen tidsgrænse.
  final int seconds;

  bool get custom => region == 'custom';

  GameSettings copyWith({
    String? region,
    List<Area>? areas,
    int? rounds,
    int? seconds,
  }) => GameSettings(
    region: region ?? this.region,
    areas: areas ?? this.areas,
    rounds: rounds ?? this.rounds,
    seconds: seconds ?? this.seconds,
  );

  static Future<GameSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return GameSettings(
      region: prefs.getString('region') ?? 'dk',
      areas: await AreaSelection.read(),
      rounds: prefs.getInt('rounds') ?? 5,
      seconds: prefs.getInt('seconds') ?? 90,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('region', region);
    await prefs.setInt('rounds', rounds);
    await prefs.setInt('seconds', seconds);
    await AreaSelection.write(areas);
  }
}
