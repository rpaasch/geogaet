// Renderer app-ikonet (1024×1024). Kør: flutter test --update-goldens --tags screens --run-skipped test/screens/icon_render_test.dart
@Tags(['screens'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/mascot.dart';
import 'package:geogaet/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('app-ikon', (tester) async {
    tester.view.physicalSize = const Size(1024, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        child: Stack(
          textDirection: TextDirection.ltr,
          children: [
            const Positioned.fill(child: ColoredBox(color: Kort.paper)),
            Positioned.fill(
              child: CustomPaint(
                painter: ContourPainter(
                  center: const Offset(0.5, 0.62),
                  seed: 3,
                ),
              ),
            ),
            const Positioned(
              left: 112,
              top: 30,
              child: Mascot(size: 960, look: 0.3),
            ),
          ],
        ),
      ),
    );
    await expectLater(
      find.byType(RepaintBoundary).first,
      matchesGoldenFile('out/icon_1024.png'),
    );
  });
}
