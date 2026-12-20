import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Ingen julesne i tests (uendelig animation).
  Mascot.clock = () => DateTime(2026, 6, 1);
  for (final danish in const [true, false]) {
    for (final size in const [Size(390, 844), Size(760, 900), Size(360, 640)]) {
      testWidgets(
        'Forsiden passer på ${size.width}x${size.height} (${danish ? 'da' : 'en'})',
        (tester) async {
          forceLanguage(danish: danish);
          SharedPreferences.setMockInitialValues({'asked_name': true});
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(const PlonkadonkApp());
          await tester.pumpAndSettle();
          expect(find.text('Plonkadonk'), findsOneWidget);
          expect(find.text(danish ? 'Danmark' : 'Denmark'), findsOneWidget);
          final solo = danish ? 'Spil alene' : 'Play solo';
          // Brede skærme viser alt uden at scrolle.
          if (find.text(solo).hitTestable().evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(solo),
              200,
              scrollable: find.byType(Scrollable).first,
            );
          }
          expect(find.text(solo), findsOneWidget);
          final random = find.text(
            danish ? 'Find tilfældige modspillere' : 'Find random opponents',
          );
          if (random.hitTestable().evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              random,
              200,
              scrollable: find.byType(Scrollable).first,
            );
          }
          expect(find.text(danish ? 'Fri' : 'None'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('første start spørger efter fornavnet', (tester) async {
    forceLanguage(danish: true);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const PlonkadonkApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hej! Hvad er dit fornavn?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Maja');
    await tester.tap(find.text('Gem'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hej, Maja'), findsOneWidget);
  });
}
