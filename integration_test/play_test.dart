// Spiller en runde på en Android-emulator i CI.
// Workflowet tager skærmbilleder med adb undervejs; testen skriver STEP-linjer,
// så billederne kan sættes i forhold til, hvor langt den er nået.
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart' as app;

Future<void> step(WidgetTester tester, String name, {int seconds = 4}) async {
  // ignore: avoid_print
  print('STEP $name');
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<bool> waitFor(WidgetTester tester, Finder f, {int seconds = 60}) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return true;
  }
  // Skriv, hvad der står på skærmen, så vi kan se hvorfor.
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data ?? '')
      .where((t) => t.isNotEmpty)
      .join(' | ');
  // ignore: avoid_print
  print('SCREEN $texts');
  return false;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('spil en runde alene', (tester) async {
    // Brugeren markeres som test, så serveren sletter den igen efter 6 timer.
    SharedPreferences.setMockInitialValues({'name': 'Robot', 'ci_test': true});
    forceLanguage(danish: true);
    app.main();
    await step(tester, '01-forside', seconds: 6);

    // Spil "Verden" – der var et nedbrud, da gættet blev sendt.
    // På en liggende telefon står knapperne under folden – rul dem frem.
    Future<void> tapText(String text) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          f,
          120,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(f.first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(f.first);
    }

    await tapText('Nyt spil');
    await step(tester, '01b-nyt-spil', seconds: 2);
    await tapText('Alene');
    await tester.pump(const Duration(milliseconds: 300));
    await tapText('Verden');
    await tester.pump(const Duration(milliseconds: 300));
    final solo = find.text('Start');
    await tester.tap(solo);
    await step(tester, '02-indlaeser', seconds: 2);

    expect(
      await waitFor(tester, find.text('Gæt på kortet')),
      isTrue,
      reason: 'ingen runde',
    );
    await step(tester, '03-streetview', seconds: 10);

    await tester.tap(find.text('Gæt på kortet'));
    await step(tester, '04-kort', seconds: 6);

    // Tryk midt på kortet – Plonk hopper derhen og planter nålen.
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width / 2, size.height / 2));
    // Testens tryk når ikke ind i Googles native kort, så vi kalder kortets onTap
    // selv – med samme skærmpunkt, så Plonk hopper det rigtige sted hen.
    await tester.pump(const Duration(milliseconds: 100));
    // Et sted langt væk (på den anden side af jorden) – som i nedbruddet.
    tester.widget<GoogleMap>(find.byType(GoogleMap)).onTap!(
      const LatLng(-33.9, 151.2),
    );
    await step(tester, '05-plonk-hopper', seconds: 1);
    await step(tester, '06-naal-plantet', seconds: 3);

    final confirm = find.text('Bekræft gæt');
    if (confirm.evaluate().isNotEmpty) {
      await tester.tap(confirm);
      expect(
        await waitFor(tester, find.text('Næste runde')),
        isTrue,
        reason: 'intet resultat',
      );
      await step(tester, '07-resultat', seconds: 6);
    } else {
      // ignore: avoid_print
      print('STEP tryk-paa-kortet-gav-ingen-naal');
      await step(tester, '07-ingen-naal', seconds: 2);
    }
  });
}
