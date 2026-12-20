// Renderer skærmbilleder med de rigtige skrifttyper til visuel gennemgang.
// Kør: flutter test --update-goldens --tags screens
@Tags(['screens'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/areas.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:geogaet/screens/area_picker_screen.dart';
import 'package:geogaet/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(
      Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
    );
  }
  await loader.load();
}

void main() {
  // Ingen julesne i tests (uendelig animation).
  Mascot.clock = () => DateTime(2026, 6, 1);
  setUpAll(() async {
    await _font('Bricolage', [
      for (final w in [
        '400Regular',
        '500Medium',
        '600SemiBold',
        '700Bold',
        '800ExtraBold',
      ])
        'assets/fonts/BricolageGrotesque_$w.ttf',
    ]);
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter';
    await _font('MaterialIcons', [
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  for (final (label, prefs) in [
    ('home_ny', <String, Object>{}),
    ('home_en', <String, Object>{'name': 'Rasmus'}),
    (
      'home_valgt',
      <String, Object>{
        'name': 'Rasmus',
        'region': 'custom',
        'rounds': 3,
        'seconds': 0,
        'areas': '[{"id":"k0157","n":"Gentofte Kommune"}]',
      },
    ),
  ]) {
    testWidgets('forside $label', (tester) async {
      forceLanguage(danish: !label.endsWith('_en'));
      SharedPreferences.setMockInitialValues(prefs);
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const PlonkadonkApp());
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/$label.png'),
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/${label}_scroll.png'),
      );
    });
  }

  testWidgets('områdevælger', (tester) async {
    AreaCatalog.seed(const [
      Area('k0157', 'Gentofte Kommune'),
      Area('k0350', 'Lejre Kommune'),
      Area('p2820', '2820 Gentofte'),
      Area('p2860', '2860 Søborg'),
      Area('p2870', '2870 Dyssegård'),
      Area('p4060', '4060 Kirke Såby'),
      Area('p4320', '4320 Lejre'),
    ]);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const AreaPickerScreen(
          initial: [
            Area('k0157', 'Gentofte Kommune'),
            Area('p2870', '2870 Dyssegård'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/picker.png'),
    );
  });
}
