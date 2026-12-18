import 'package:geogaet/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/areas.dart';
import 'package:geogaet/screens/area_picker_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  forceLanguage(danish: true);
  setUp(() {
    AreaCatalog.seed([
      const Area('k0350', 'Lejre Kommune'),
      const Area('k0101', 'København Kommune'),
      const Area('p4060', '4060 Kirke Såby'),
      const Area('p4320', '4320 Lejre'),
      for (var i = 0; i < 12; i++) Area('p${5000 + i}', '${5000 + i} Testby'),
    ]);
  });

  Future<void> pump(
    WidgetTester tester,
    List<Area> initial,
    List<List<Area>?> out,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  out.add(
                    await Navigator.of(context).push<List<Area>>(
                      MaterialPageRoute(
                        builder: (_) => AreaPickerScreen(initial: initial),
                      ),
                    ),
                  );
                },
                child: const Text('Åbn'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Åbn'));
    await tester.pumpAndSettle();
  }

  testWidgets('søg, vælg to områder og returnér dem', (tester) async {
    final out = <List<Area>?>[];
    await pump(tester, [], out);

    await tester.enterText(find.byType(TextField), 'lejre');
    await tester.pumpAndSettle();
    expect(find.text('Lejre Kommune'), findsOneWidget);
    expect(find.text('4320 Lejre'), findsOneWidget);
    expect(find.text('København Kommune'), findsNothing);

    await tester.tap(find.text('Lejre Kommune'));
    await tester.tap(find.text('4320 Lejre'));
    await tester.pumpAndSettle();
    expect(find.text('Brug 2 områder'), findsOneWidget);

    await tester.tap(find.text('Færdig'));
    await tester.pumpAndSettle();
    expect(out.single!.map((a) => a.id), ['k0350', 'p4320']);
  });

  testWidgets('filter på postnumre og maks 10 områder', (tester) async {
    final out = <List<Area>?>[];
    await pump(tester, [], out);

    await tester.tap(find.text('Postnumre'));
    await tester.pumpAndSettle();
    expect(find.text('Lejre Kommune'), findsNothing);

    await tester.enterText(find.byType(TextField), 'testby');
    await tester.pumpAndSettle();
    for (var i = 0; i < 11; i++) {
      final f = find.text('${5000 + i} Testby');
      await tester.scrollUntilVisible(
        f,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(f);
      await tester.pumpAndSettle();
    }
    expect(find.text('Du kan højst vælge 10 områder.'), findsOneWidget);
    expect(find.text('Brug 10 områder'), findsOneWidget);
  });
}
