import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Plonkadonks udtryk er lånt fra topografiske kort: kortpapir, højdekurver,
/// blåt blæk og en rød nål.
class Kort {
  static const paper = Color(0xFFEEF0E6); // kortpapir
  static const land = Color(0xFFD6E2C3); // lavland
  static const ink = Color(0xFF12324F); // blæk – tekst og streger
  static const inkSoft = Color(0xFF4C6276);
  static const contour = Color(0xFFB58A5E); // højdekurver
  static const pin = Color(0xFFD2412F); // nålen – den ene stærke farve
  static const water = Color(0xFF9CC9DD);
}

const fontFamily = 'Bricolage';

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Kort.ink,
        brightness: Brightness.light,
      ).copyWith(
        primary: Kort.pin,
        onPrimary: Colors.white,
        secondary: Kort.ink,
        onSecondary: Colors.white,
        surface: Kort.paper,
        onSurface: Kort.ink,
        onSurfaceVariant: Kort.inkSoft,
        outline: Kort.ink.withValues(alpha: 0.25),
        outlineVariant: Kort.ink.withValues(alpha: 0.12),
        primaryContainer: const Color(0xFFF6D9D3),
        onPrimaryContainer: Kort.ink,
        surfaceContainerHighest: Kort.land,
      );

  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: Kort.paper,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: Kort.ink,
      displayColor: Kort.ink,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Kort.paper,
      foregroundColor: Kort.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: Kort.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Kort.pin,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Kort.ink,
        side: const BorderSide(color: Kort.ink, width: 1.5),
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Kort.ink,
        textStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.7),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Kort.ink.withValues(alpha: 0.2)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Kort.ink.withValues(alpha: 0.2)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Kort.ink, width: 1.5),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Kort.ink,
      behavior: SnackBarBehavior.floating,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected)
              ? Kort.ink
              : Colors.white.withValues(alpha: 0.7),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? Kort.paper : Kort.ink,
        ),
        side: WidgetStatePropertyAll(
          BorderSide(color: Kort.ink.withValues(alpha: 0.25), width: 1.5),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    dividerTheme: DividerThemeData(color: Kort.ink.withValues(alpha: 0.12)),
  );
}

/// Højdekurver som baggrund: uregelmæssige, koncentriske ringe omkring en "top",
/// som på et topografisk kort. Tegnes deterministisk, så de ikke hopper rundt.
class ContourPainter extends CustomPainter {
  ContourPainter({this.center = const Offset(0.78, 0.38), this.seed = 7});

  final Offset center; // relativ placering af toppen (0–1)
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * center.dx, size.height * center.dy);
    final rnd = math.Random(seed);
    // Faste "bølger" giver ringene en naturlig, ujævn form.
    final waves = List.generate(
      4,
      (i) => (
        rnd.nextDouble() * 2 * math.pi,
        2 + i * 1.0,
        0.05 + rnd.nextDouble() * 0.06,
      ),
    );
    final maxR = size.longestSide * 0.9;

    for (var i = 1; i <= 16; i++) {
      final r = maxR * i / 16;
      final path = Path();
      for (var a = 0; a <= 120; a++) {
        final t = a / 120 * 2 * math.pi;
        var k = 1.0;
        for (final (phase, freq, amp) in waves) {
          k += amp * math.sin(freq * t + phase + i * 0.35);
        }
        final p = c + Offset(math.cos(t), math.sin(t) * 0.8) * (r * k);
        a == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      final index = i % 5 == 0; // hver femte kurve er en tykkere "tællekurve"
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = index ? 1.6 : 0.8
          ..color = Kort.contour.withValues(alpha: index ? 0.45 : 0.28),
      );
    }
  }

  @override
  bool shouldRepaint(ContourPainter old) =>
      old.center != center || old.seed != seed;
}

/// Den røde kortnål.
class PinIcon extends StatelessWidget {
  const PinIcon({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size * 0.72, size), painter: _PinPainter());
}

class _PinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final r = w / 2;
    final head = Offset(w / 2, r);
    final path = Path()
      ..moveTo(w / 2, h)
      ..quadraticBezierTo(w * 0.08, h * 0.55, head.dx - r, head.dy)
      ..arcToPoint(Offset(head.dx + r, head.dy), radius: Radius.circular(r))
      ..quadraticBezierTo(w * 0.92, h * 0.55, w / 2, h)
      ..close();
    canvas.drawPath(path, Paint()..color = Kort.pin);
    canvas.drawCircle(head, r * 0.38, Paint()..color = Kort.paper);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
