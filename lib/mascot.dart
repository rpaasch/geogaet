import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Plonk – Plonkaroos maskot. En buttet lille kænguru, der holder en kortnål.
class Mascot extends StatelessWidget {
  const Mascot({super.key, this.size = 120, this.squash = 0, this.look = 0});

  /// Højden i punkter (bredden er 5/6 af højden).
  final double size;

  /// 0 = står stille, 1 = helt sammenkrøbet (bruges når den lander efter et hop).
  final double squash;

  /// Flytter lysrefleksen i øjnene en smule (-1..1), så de glimter.
  final double look;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Plonk, Plonkaroos maskot',
      image: true,
      child: CustomPaint(
        size: Size(size * 100 / 120, size),
        painter: _MascotPainter(squash: squash, look: look),
      ),
    );
  }
}

/// Plonk hopper – til ventetid og indlæsning.
class BouncingMascot extends StatefulWidget {
  const BouncingMascot({super.key, this.size = 120});
  final double size;

  @override
  State<BouncingMascot> createState() => _BouncingMascotState();
}

class _BouncingMascotState extends State<BouncingMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return Mascot(size: widget.size);
    }
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        // Luftfase 0–0.75, landing (krøbe sammen) 0.75–1.
        final air = t < 0.75 ? math.sin(t / 0.75 * math.pi) : 0.0;
        final squash = t >= 0.75 ? math.sin((t - 0.75) / 0.25 * math.pi) : 0.0;
        return SizedBox(
          height: widget.size * 1.4,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Transform.translate(
              offset: Offset(0, -air * widget.size * 0.35),
              child: Mascot(
                size: widget.size,
                squash: squash,
                look: math.sin(t * 2 * math.pi),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter({required this.squash, required this.look});

  final double squash;
  final double look;

  static const _ink = Color(0xFF1C2B3A);
  static const _fur = Color(0xFFE59A55);
  static const _belly = Color(0xFFF7D9B4);
  static const _pouch = Color(0xFFEDC08E);
  static const _inner = Color(0xFFF2B8A0);
  static const _blush = Color(0xB3F29A8E);

  Paint _fill(Color c) => Paint()..color = c;

  Paint _line([double w = 2.2]) => Paint()
    ..color = _ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    // Tegnes i et 100×120-koordinatsystem og skaleres.
    canvas.save();
    canvas.scale(size.width / 100, size.height / 120);

    // Skygge på jorden – bliver bredere, når Plonk krøber sig sammen.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(50, 115),
        width: 60 + squash * 8,
        height: 11,
      ),
      _fill(_ink.withValues(alpha: 0.12)),
    );

    // Alt over fødderne trykkes sammen omkring fodhøjden.
    canvas.save();
    canvas.translate(50, 112);
    canvas.scale(1 + squash * 0.06, 1 - squash * 0.1);
    canvas.translate(-50, -112);

    _tail(canvas);
    _feet(canvas);
    _body(canvas);
    _ears(canvas);
    _head(canvas);
    _armsAndPin(canvas);

    canvas.restore();
    canvas.restore();
  }

  void _tail(Canvas canvas) {
    final tail = Path()
      ..moveTo(66, 92)
      ..cubicTo(82, 96, 92, 104, 96, 112)
      ..cubicTo(90, 114, 80, 110, 62, 103)
      ..close();
    canvas.drawPath(tail, _fill(_fur));
    canvas.drawPath(tail, _line());
  }

  void _feet(Canvas canvas) {
    for (final x in [38.0, 62.0]) {
      final r = Rect.fromCenter(center: Offset(x, 110), width: 22, height: 9);
      canvas.drawOval(r, _fill(_fur));
      canvas.drawOval(r, _line());
    }
  }

  void _body(Canvas canvas) {
    final body = Rect.fromCenter(
      center: const Offset(50, 86),
      width: 46,
      height: 46,
    );
    canvas.drawOval(body, _fill(_fur));
    canvas.drawOval(body, _line());
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 89), width: 28, height: 32),
      _fill(_belly),
    );

    // Pungen: en lille lomme med lige overkant, så den ikke ligner en mund.
    final pouch = Path()
      ..moveTo(40, 93)
      ..lineTo(60, 93)
      ..cubicTo(60, 101, 56, 104, 50, 104)
      ..cubicTo(44, 104, 40, 101, 40, 93)
      ..close();
    canvas.drawPath(pouch, _fill(_pouch));
    canvas.drawPath(pouch, _line(1.5));
  }

  void _ears(Canvas canvas) {
    void ear(double x, double angle) {
      canvas.save();
      canvas.translate(x, 30);
      canvas.rotate(angle);
      final r = Rect.fromCenter(
        center: const Offset(0, -12),
        width: 13,
        height: 28,
      );
      canvas.drawOval(r, _fill(_fur));
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, -11), width: 6, height: 18),
        _fill(_inner),
      );
      canvas.drawOval(r, _line());
      canvas.restore();
    }

    ear(37, -0.3);
    ear(63, 0.3);
  }

  void _head(Canvas canvas) {
    final head = Rect.fromCenter(
      center: const Offset(50, 48),
      width: 50,
      height: 44,
    );
    canvas.drawOval(head, _fill(_fur));
    canvas.drawOval(head, _line());

    // Snude med næse og lille smil.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 58), width: 24, height: 16),
      _fill(_belly),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 54), width: 6, height: 4),
      _fill(_ink),
    );
    final smile = Path()
      ..moveTo(45.5, 59)
      ..quadraticBezierTo(50, 64, 54.5, 59);
    canvas.drawPath(smile, _line(2));

    // Store, blanke øjne.
    for (final x in [39.0, 61.0]) {
      final o = Offset(x, 46);
      canvas.drawOval(
        Rect.fromCenter(center: o, width: 9, height: 11),
        _fill(_ink),
      );
      final shift = Offset(look * 0.6, 0);
      canvas.drawCircle(
        o + const Offset(-1.6, -2.2) + shift,
        2.2,
        _fill(Colors.white),
      );
      canvas.drawCircle(
        o + const Offset(1.8, 2.2) + shift,
        0.9,
        _fill(Colors.white),
      );
    }

    for (final x in [31.0, 69.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 55), width: 9, height: 5),
        _fill(_blush),
      );
    }
  }

  void _armsAndPin(Canvas canvas) {
    // Kortnålen: Plonk holder om spidsen og løfter den skråt i vejret.
    canvas.save();
    canvas.translate(71, 84);
    canvas.rotate(0.28);
    final pin = Path()
      ..moveTo(0, 0)
      ..cubicTo(-6, -8, -8, -12, -8, -17)
      ..arcToPoint(const Offset(8, -17), radius: const Radius.circular(8))
      ..cubicTo(8, -12, 6, -8, 0, 0)
      ..close();
    canvas.drawPath(pin, _fill(Kort.pin));
    canvas.drawPath(pin, _line(1.8));
    canvas.drawCircle(const Offset(0, -17), 3, _fill(Colors.white));
    canvas.restore();

    // Poterne tegnes ovenpå, så den højre lukker om nålens spids.
    for (final (o, w, h) in [
      (const Offset(36, 82), 10.0, 8.0),
      (const Offset(71, 83), 11.0, 9.0),
    ]) {
      final r = Rect.fromCenter(center: o, width: w, height: h);
      canvas.drawOval(r, _fill(_fur));
      canvas.drawOval(r, _line(1.8));
    }
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.squash != squash || old.look != look;
}
