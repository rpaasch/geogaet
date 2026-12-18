import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Plonk – Plonkaroos maskot. En kortnål, der er halvt kænguru:
/// lange ører, store blanke øjne, en lille jordklode i pungen og en fjeder,
/// hvor nålens spids skulle have været.
class Mascot extends StatelessWidget {
  const Mascot({super.key, this.size = 120, this.squash = 0, this.look = 0});

  /// Højden i punkter (bredden er 5/6 af højden).
  final double size;

  /// 0 = hvilende, 1 = helt sammentrykket på fjederen (bruges når den lander).
  final double squash;

  /// Flytter pupillerne en smule (-1..1), så øjnene kan rulle.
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

/// Plonk hopper op og ned på sin fjeder – til ventetid og indlæsning.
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
        // Luftfase 0–0.75, landing (sammentrykning) 0.75–1.
        final air = t < 0.75 ? math.sin(t / 0.75 * math.pi) : 0.0;
        final squash = t >= 0.75 ? math.sin((t - 0.75) / 0.25 * math.pi) : 0.0;
        return SizedBox(
          height: widget.size * 1.45,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Transform.translate(
              offset: Offset(0, -air * widget.size * 0.4),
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

  static const _ink = Kort.ink;
  static const _red = Kort.pin;
  static const _redLight = Color(0xFFE8705C);
  static const _pink = Color(0xFFF4B3A6);

  @override
  void paint(Canvas canvas, Size size) {
    // Tegnes i et 100×120-koordinatsystem og skaleres.
    canvas.save();
    canvas.scale(size.width / 100, size.height / 120);

    final outline = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    // Fjederen trykkes sammen, og kroppen sænkes tilsvarende.
    final springTop = 94 + squash * 9;
    final drop = squash * 9;

    _spring(canvas, springTop, outline);

    canvas.save();
    canvas.translate(0, drop);
    // Lidt bredere, når den lander.
    canvas.translate(50, 60);
    canvas.scale(1 + squash * 0.08, 1 - squash * 0.06);
    canvas.translate(-50, -60);

    _tail(canvas, outline);
    _ears(canvas, outline);
    _body(canvas, outline);
    _pouch(canvas, outline);
    _paws(canvas, outline);
    _face(canvas, outline);

    canvas.restore();
    canvas.restore();
  }

  void _spring(Canvas canvas, double top, Paint outline) {
    const bottom = 118.0;
    final coils = 4;
    final h = (bottom - top) / coils;
    final path = Path()..moveTo(50, top);
    for (var i = 0; i < coils; i++) {
      final y = top + i * h;
      path.cubicTo(62, y + h * 0.15, 62, y + h * 0.85, 50, y + h);
      if (i < coils - 1) {
        path.cubicTo(38, y + h * 1.15, 38, y + h * 0.85, 50, y + h);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = _ink.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    // Lille fod, der står på kortet.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 117.5), width: 22, height: 5),
      Paint()..color = _ink,
    );
  }

  void _tail(Canvas canvas, Paint outline) {
    // Tyk kænguruhale, der svinger ud bag kroppen.
    final tail = Path()
      ..moveTo(70, 74)
      ..cubicTo(84, 80, 92, 92, 97, 104)
      ..cubicTo(98, 108, 93, 109, 91, 105)
      ..cubicTo(86, 96, 78, 89, 64, 86)
      ..close();
    canvas.drawPath(tail, Paint()..color = _red);
    canvas.drawPath(tail, outline);
  }

  void _paws(Canvas canvas, Paint outline) {
    // To små poter, der holder om kanten af pungen.
    for (final c in const [Offset(39.5, 85.5), Offset(60.5, 85.5)]) {
      final r = Rect.fromCenter(center: c, width: 9, height: 7);
      canvas.drawOval(r, Paint()..color = _red);
      canvas.drawOval(r, outline);
    }
  }

  void _ears(Canvas canvas, Paint outline) {
    void ear(Offset base, double angle, double length) {
      canvas.save();
      canvas.translate(base.dx, base.dy);
      canvas.rotate(angle);
      final outer = Rect.fromCenter(
        center: Offset(0, -length / 2),
        width: 15,
        height: length,
      );
      canvas.drawOval(outer, Paint()..color = _red);
      canvas.drawOval(outer, outline);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -length / 2 + 2),
          width: 7,
          height: length - 12,
        ),
        Paint()..color = _pink,
      );
      canvas.restore();
    }

    ear(const Offset(37, 34), -0.42, 34); // venstre øre peger skævt ud
    ear(const Offset(62, 32), 0.22, 40); // højre øre er længere – det er skørt
  }

  void _body(Canvas canvas, Paint outline) {
    // Nåleform: rundt hoved, der løber spidst ned mod fjederen.
    const c = Offset(50, 58);
    const r = 31.0;
    final body = Path()
      ..moveTo(50, 96)
      ..cubicTo(36, 86, 19, 74, c.dx - r, c.dy)
      ..arcToPoint(const Offset(81, 58), radius: const Radius.circular(r))
      ..cubicTo(81, 74, 64, 86, 50, 96)
      ..close();
    canvas.drawPath(body, Paint()..color = _red);
    // Glans øverst til venstre.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(36, 40), width: 12, height: 7),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
    canvas.drawPath(body, outline);
  }

  void _pouch(Canvas canvas, Paint outline) {
    // Lille jordklode, der kigger op af pungen.
    const g = Offset(50, 81.5);
    canvas.drawCircle(g, 7.5, Paint()..color = Kort.water);
    final land = Path()
      ..moveTo(45, 78.5)
      ..quadraticBezierTo(49, 74.5, 53, 77.5)
      ..quadraticBezierTo(56, 80.5, 52, 82.5)
      ..quadraticBezierTo(47, 81.5, 45, 78.5)
      ..close();
    canvas.drawPath(land, Paint()..color = const Color(0xFF7FA86A));
    canvas.drawCircle(g, 7.5, outline..strokeWidth = 2);
    outline.strokeWidth = 2.6;

    // Pungen foran kloden.
    final pouch = Path()
      ..moveTo(38, 83)
      ..quadraticBezierTo(50, 87, 62, 83)
      ..quadraticBezierTo(60, 94, 50, 94)
      ..quadraticBezierTo(40, 94, 38, 83)
      ..close();
    canvas.drawPath(pouch, Paint()..color = _redLight);
    canvas.drawPath(pouch, outline);
  }

  void _face(Canvas canvas, Paint outline) {
    // Kinder.
    final cheek = Paint()..color = _pink.withValues(alpha: 0.9);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(30, 62), width: 9, height: 6),
      cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(71, 61), width: 9, height: 6),
      cheek,
    );

    // Store, blanke øjne med lysreflekser – søde frem for skøre.
    void eye(Offset c) {
      final shift = Offset(look * 0.8, 0);
      final rect = Rect.fromCenter(
        center: c + shift * 0.4,
        width: 13.5,
        height: 16.5,
      );
      canvas.drawOval(rect, Paint()..color = _ink);
      // Svag blå glød nederst i øjet giver dybde.
      canvas.save();
      canvas.clipPath(Path()..addOval(rect));
      canvas.drawOval(
        Rect.fromCenter(
          center: rect.center + const Offset(0, 6),
          width: 12,
          height: 8,
        ),
        Paint()..color = const Color(0xFF2E5A82),
      );
      canvas.restore();
      // Stor og lille reflektion.
      canvas.drawCircle(
        rect.center + const Offset(-2.6, -3.6) + shift,
        3.4,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        rect.center + const Offset(2.9, 3.4) + shift,
        1.5,
        Paint()..color = Colors.white,
      );
    }

    eye(const Offset(39, 50));
    eye(const Offset(61, 50));

    // Stort, skævt grin med én tand og tunge.
    final mouth = Path()
      ..moveTo(38, 61)
      ..quadraticBezierTo(50, 64, 63, 59)
      ..quadraticBezierTo(60, 72, 49, 72)
      ..quadraticBezierTo(40, 71, 38, 61)
      ..close();
    canvas.drawPath(mouth, Paint()..color = const Color(0xFF5A1A14));
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(51, 72), width: 15, height: 8),
      Paint()..color = _pink,
    );
    canvas.drawRect(
      const Rect.fromLTWH(45, 60, 6, 5),
      Paint()..color = Colors.white,
    );
    canvas.restore();
    canvas.drawPath(mouth, outline);
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.squash != squash || old.look != look;
}
