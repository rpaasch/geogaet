import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';

/// Plonk – Plonkaroos maskot. En buttet lille kænguru, der holder en kortnål.
class Mascot extends StatelessWidget {
  const Mascot({
    super.key,
    this.size = 120,
    this.squash = 0,
    this.look = 0,
    this.sad = 0,
    this.holdingPin = true,
  });

  /// Højden i punkter (bredden er 5/6 af højden).
  final double size;

  /// 0 = står stille, 1 = helt sammenkrøbet (bruges når den lander efter et hop).
  final double squash;

  /// Flytter lysrefleksen i øjnene en smule (-1..1), så de glimter.
  final double look;

  /// Om Plonk holder kortnålen (false, når den lige er plantet på kortet).
  final bool holdingPin;

  /// 0 = glad, 1 = skuffet: hængende ører, halvlukkede øjne, sur mund og en svedperle.
  final double sad;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Plonk, Plonkaroos maskot'),
      image: true,
      child: CustomPaint(
        size: Size(size * 100 / 120, size),
        painter: _MascotPainter(
          squash: squash,
          look: look,
          sad: sad,
          holdingPin: holdingPin,
        ),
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
  _MascotPainter({
    required this.squash,
    required this.look,
    this.sad = 0,
    this.holdingPin = true,
  });

  final bool holdingPin;

  final double squash;
  final double look;
  final double sad;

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

    // Ørerne hænger ud til siden, når Plonk er skuffet.
    ear(37, -0.3 - sad * 0.95);
    ear(63, 0.3 + sad * 0.95);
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
    // Smilet vender om, når Plonk er skuffet.
    final smile = Path()
      ..moveTo(45.5, 59 + sad * 2.5)
      ..quadraticBezierTo(50, 64 - sad * 8, 54.5, 59 + sad * 2.5);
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

    // Tunge øjenlåg og svedperle ved skuffelse.
    if (sad > 0) {
      for (final x in [39.0, 61.0]) {
        final lid = Rect.fromCenter(
          center: Offset(x, 46),
          width: 11,
          height: 13,
        );
        // Øjenlåget hælder ned mod ydersiden – trist, ikke sur.
        final outer = x < 50 ? lid.left : lid.right;
        final inner = x < 50 ? lid.right : lid.left;
        final yIn = lid.top + lid.height * 0.22 * sad;
        final yOut = lid.top + lid.height * 0.5 * sad;
        final cover = Path()
          ..moveTo(outer, lid.top - 1)
          ..lineTo(inner, lid.top - 1)
          ..lineTo(inner, yIn)
          ..lineTo(outer, yOut)
          ..close();
        canvas.save();
        canvas.clipPath(cover);
        canvas.drawOval(lid, _fill(_fur));
        canvas.restore();
        canvas.drawLine(
          Offset(inner + (x < 50 ? -1 : 1), yIn),
          Offset(outer + (x < 50 ? 1 : -1), yOut),
          _line(1.8),
        );
      }
      final drop = Path()
        ..moveTo(75, 30)
        ..quadraticBezierTo(79, 37, 75, 39)
        ..quadraticBezierTo(71, 37, 75, 30)
        ..close();
      canvas.drawPath(drop, _fill(Kort.water.withValues(alpha: sad)));
      canvas.drawPath(drop, _line(1.4)..color = _ink.withValues(alpha: sad));
    }

    for (final x in [31.0, 69.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 55), width: 9, height: 5),
        _fill(_blush),
      );
    }
  }

  void _armsAndPin(Canvas canvas) {
    if (holdingPin) {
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
    }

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
      old.squash != squash ||
      old.look != look ||
      old.sad != sad ||
      old.holdingPin != holdingPin;
}

/// Plonk reagerer på et resultat: hopper af glæde eller rokker skuffet fra side til side.
/// Begge dele popper ind, når skærmen vises.
class ReactingMascot extends StatefulWidget {
  const ReactingMascot({super.key, required this.happy, this.size = 90});
  final bool happy;
  final double size;

  @override
  State<ReactingMascot> createState() => _ReactingMascotState();
}

class _ReactingMascotState extends State<ReactingMascot>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..forward();
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.happy ? 900 : 2200),
  )..repeat();

  @override
  void dispose() {
    _enter.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) {
      return Mascot(size: widget.size, sad: widget.happy ? 0 : 1);
    }
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _loop]),
      builder: (context, _) {
        final pop = Curves.elasticOut.transform(_enter.value);
        final t = _loop.value;
        Widget m;
        if (widget.happy) {
          final air = t < 0.75 ? math.sin(t / 0.75 * math.pi) : 0.0;
          final squash = t >= 0.75
              ? math.sin((t - 0.75) / 0.25 * math.pi)
              : 0.0;
          m = Transform.translate(
            offset: Offset(0, -air * widget.size * 0.3),
            child: Mascot(
              size: widget.size,
              squash: squash,
              look: math.sin(t * 2 * math.pi),
            ),
          );
        } else {
          // Langsom, opgivende vuggen.
          m = Transform.rotate(
            angle: math.sin(t * 2 * math.pi) * 0.07,
            alignment: Alignment.bottomCenter,
            child: Mascot(
              size: widget.size,
              sad: (_enter.value * 1.4).clamp(0.0, 1.0),
            ),
          );
        }
        return SizedBox(
          height: widget.size * (widget.happy ? 1.35 : 1.05),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Transform.scale(
              scale: 0.3 + 0.7 * pop,
              alignment: Alignment.bottomCenter,
              child: m,
            ),
          ),
        );
      },
    );
  }
}

/// Konfetti, der drysser ned over skærmen én gang – til de rigtig gode gæt.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key});

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _ConfettiPainter(_c.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;

  static const _colors = [
    Kort.pin,
    Kort.ink,
    Color(0xFFE59A55),
    Kort.water,
    Color(0xFF8CC47A),
    Color(0xFFE3B23C),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final rnd = math.Random(42);
    final fade = t > 0.75 ? (1 - t) / 0.25 : 1.0;
    for (var i = 0; i < 70; i++) {
      final x0 = rnd.nextDouble() * size.width;
      final delay = rnd.nextDouble() * 0.25;
      final speed = 0.6 + rnd.nextDouble() * 0.6;
      final p = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (p <= 0) continue;
      final y = -20 + p * speed * size.height * 1.1;
      final x = x0 + math.sin(p * 6 + i) * 18;
      final rot = p * 10 * (rnd.nextBool() ? 1 : -1);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-4, -2.5, 8, 5),
          const Radius.circular(1.5),
        ),
        Paint()..color = _colors[i % _colors.length].withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
