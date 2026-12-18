@Tags(['screens'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Plonk', (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Container(
          color: Kort.paper,
          alignment: Alignment.center,
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Mascot(size: 220),
              Mascot(size: 220, squash: 1, look: 1),
              Mascot(size: 60),
            ],
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(Container),
      matchesGoldenFile('out/plonk.png'),
    );
  });
}
