import 'l10n.dart';

/// Byggekonfiguration. Værdierne sættes med --dart-define i GitHub Actions.
class Config {
  /// Adressen på Plonkadonk-serveren (Cloudflare Worker), fx https://geogaet.xxx.workers.dev
  static const serverUrl = String.fromEnvironment(
    'GAME_SERVER',
    defaultValue: 'https://geogaet.78fvr47qyz.workers.dev',
  );

  /// Google Maps-nøglen. Bruges kun på iOS, hvor den gives til SDK'et ved opstart.
  /// (Android får nøglen via AndroidManifest i byggetrinnet.)
  static const mapsApiKey = String.fromEnvironment('MAPS_API_KEY');

  static String get wsUrl => serverUrl.replaceFirst(RegExp(r'^http'), 'ws');
}

class RegionInfo {
  final String id;
  final String labelDa;
  String get label => tr(labelDa);
  final double lat;
  final double lng;
  final double zoom;
  final String flag;
  const RegionInfo(
    this.id,
    this.labelDa,
    this.lat,
    this.lng,
    this.zoom,
    this.flag,
  );
}

const regions = [
  RegionInfo('dk', 'Danmark', 56.0, 10.8, 5.8, '🇩🇰'),
  RegionInfo('cities', 'Hovedstæder', 25.0, 10.0, 0.8, '🏙️'),
  RegionInfo('eu', 'Europa', 50.0, 12.0, 3.0, '🇪🇺'),
  RegionInfo('world', 'Verden', 20.0, 0.0, 0.8, '🌍'),
];

/// Egne områder: kommuner og/eller postnumre (kortet zoomer til områdets bbox).
const customRegion = RegionInfo('custom', 'Vælg område', 56.0, 10.8, 5.8, '📍');

/// Hvor som helst: et sted og en radius (kortet zoomer til cirklens bbox).
const pointRegion = RegionInfo('point', 'Hvor som helst', 20.0, 0.0, 0.8, '🌍');

RegionInfo regionById(String id) => switch (id) {
  'custom' => customRegion,
  'point' => pointRegion,
  _ => regions.firstWhere((r) => r.id == id, orElse: () => regions.first),
};
