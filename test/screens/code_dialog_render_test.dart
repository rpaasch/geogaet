@Tags(['screens'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/screens/home_screen.dart';
import 'package:geogaet/theme.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Bricolage');
    for (final w in ['400Regular', '600SemiBold', '700Bold', '800ExtraBold']) {
      loader.addFont(rootBundle.load('assets/fonts/BricolageGrotesque_$w.ttf'));
    }
    await loader.load();
  });

  testWidgets('kodefelt', (tester) async {
    forceLanguage(danish: true);
    tester.view.physicalSize = const Size(390, 600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: Center(child: CodeDialog())),
      ),
    );
    await tester.enterText(find.byType(TextField), 'K7Q');
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/kodefelt.png'),
    );
  });
}
