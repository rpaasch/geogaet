/// Appens version – skal følge `version:` i pubspec.yaml (tjekkes af en test).
const appVersion = '0.26.0';

/// Build-nummeret (GitHub-kørslens nummer), sat af buildet med --dart-define.
/// Små opdateringer beholder versionen og får kun et nyt build-nummer – så
/// skal Apple ikke gennemgå hver eneste opdatering igen. 0 ved lokale builds.
const appBuild = int.fromEnvironment('BUILD_NUMBER');

/// Til visning: "0.26 (build 101)" – eller bare versionen uden build-nummer.
String get appVersionLabel {
  final short = appVersion.endsWith('.0')
      ? appVersion.substring(0, appVersion.length - 2)
      : appVersion;
  return appBuild > 0 ? '$short (build $appBuild)' : short;
}
