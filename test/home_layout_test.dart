import 'package:material_ui/material_ui.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final size in const [Size(390, 844), Size(760, 900), Size(360, 640)]) {
    testWidgets('Forsiden passer på ${size.width}x${size.height}', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const GeoGaetApp());
      await tester.pumpAndSettle();
      expect(find.text('GeoGæt'), findsOneWidget);
      expect(find.text('Danmark'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Spil alene'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Spil alene'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Find tilfældige modspillere'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ingen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
