import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';

/// Plonk – Plonkadonks maskot. Et buttet lille gråt æsel, der holder en kortnål.
class Mascot extends StatelessWidget {
  const Mascot({
    super.key,
    this.size = 120,
    this.squash = 0,
    this.look = 0,
    this.sad = 0,
    this.holdingPin = true,
    this.lift = 0,
    this.sway = 0,
    this.santaHat,
  });

  /// Nissehue. Standard: på hele december.
  final bool? santaHat;

  /// Datoen der afgør julepynt (kan skiftes i tests).
  static DateTime Function() clock = DateTime.now;
  static bool get isChristmas => clock().month == 12;

  /// Vipper kroppen (radianer) om fødderne. Skyggen ligger stille.
  final double sway;

  /// Hvor højt Plonk er hoppet op (i punkter). Skyggen bliver på jorden.
  final double lift;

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
      label: tr('Plonk, Plonkadonks maskot'),
      image: true,
      child: CustomPaint(
        size: Size(size * 100 / 120, size),
        painter: _MascotPainter(
          squash: squash,
          look: look,
          sad: sad,
          holdingPin: holdingPin,
          lift: lift / size * 120,
          sway: sway,
          santaHat: santaHat ?? Mascot.isChristmas,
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
            child: Mascot(
              size: widget.size,
              squash: squash,
              look: math.sin(t * 2 * math.pi),
              lift: air * widget.size * 0.35,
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
    this.lift = 0,
    this.sway = 0,
    this.santaHat = false,
  });

  final bool santaHat;
  final bool holdingPin;
  final double lift;
  final double sway;

  final double squash;
  final double look;
  final double sad;

  static const _ink = Color(0xFF1C2B3A);
  // Et lille gråt æsel.
  static const _fur = Color(0xFFA7A9B4);
  static const _belly = Color(0xFFE9E4DC);
  static const _muzzle = Color(0xFFEDE6DB);
  static const _dark = Color(0xFF4B5160);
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

    // Skygge på jorden – bliver bredere, når Plonk krøber sig sammen,
    // og mindre og lysere, jo højere han hopper. Den bliver på jorden.
    final up = (lift / 60).clamp(0.0, 1.0);
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(50, 115),
        width: (60 + squash * 8) * (1 - up * 0.45),
        height: 11 * (1 - up * 0.35),
      ),
      _fill(_ink.withValues(alpha: 0.12 * (1 - up * 0.5))),
    );
    canvas.translate(0, -lift);
    if (sway != 0) {
      canvas.translate(50, 112);
      canvas.rotate(sway);
      canvas.translate(-50, -112);
    }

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
    if (santaHat) _hat(canvas);
    _armsAndPin(canvas);

    canvas.restore();
    canvas.restore();
  }

  void _hat(Canvas canvas) {
    // Rød nissehue, der hænger lidt til siden, med hvid kant og kvast.
    final hat = Path()
      ..moveTo(33, 33)
      ..quadraticBezierTo(46, 6, 66, 10)
      ..quadraticBezierTo(76, 14, 80, 26)
      ..quadraticBezierTo(70, 22, 67, 30)
      ..close();
    canvas.drawPath(hat, _fill(const Color(0xFFD2412F)));
    canvas.drawPath(hat, _line(2));
    final trim = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(50, 32), width: 40, height: 9),
      const Radius.circular(4.5),
    );
    canvas.drawRRect(trim, _fill(Colors.white));
    canvas.drawRRect(trim, _line(2));
    canvas.drawCircle(const Offset(81, 27), 5, _fill(Colors.white));
    canvas.drawCircle(const Offset(81, 27), 5, _line(2));
  }

  void _tail(Canvas canvas) {
    // Tynd hale med en dusk for enden.
    final tail = Path()
      ..moveTo(68, 94)
      ..cubicTo(80, 96, 86, 102, 88, 110);
    canvas.drawPath(tail, _line(5)..color = _ink);
    canvas.drawPath(tail, _line(3)..color = _fur);
    final tuft = Path()
      ..moveTo(85, 106)
      ..quadraticBezierTo(92, 109, 91, 117)
      ..quadraticBezierTo(87, 114, 84, 117)
      ..quadraticBezierTo(83, 111, 85, 106)
      ..close();
    canvas.drawPath(tuft, _fill(_dark));
    canvas.drawPath(tuft, _line(1.6));
  }

  void _feet(Canvas canvas) {
    // Små hove.
    for (final x in [39.0, 61.0]) {
      final leg = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, 105), width: 13, height: 14),
        const Radius.circular(5),
      );
      canvas.drawRRect(leg, _fill(_fur));
      canvas.drawRRect(leg, _line());
      final hoof = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, 111), width: 15, height: 7),
        const Radius.circular(3),
      );
      canvas.drawRRect(hoof, _fill(_dark));
      canvas.drawRRect(hoof, _line());
    }
  }

  void _body(Canvas canvas) {
    final body = Rect.fromCenter(
      center: const Offset(50, 86),
      width: 46,
      height: 42,
    );
    canvas.drawOval(body, _fill(_fur));
    canvas.drawOval(body, _line());
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 90), width: 26, height: 26),
      _fill(_belly),
    );
  }

  void _ears(Canvas canvas) {
    void ear(double x, double angle) {
      canvas.save();
      canvas.translate(x, 32);
      canvas.rotate(angle);
      // Lange æselører med mørk spids.
      final r = Rect.fromCenter(
        center: const Offset(0, -17),
        width: 12,
        height: 38,
      );
      canvas.drawOval(r, _fill(_fur));
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, -15), width: 5.5, height: 26),
        _fill(_inner),
      );
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(-8, -40, 8, -30));
      canvas.drawOval(r, _fill(_dark));
      canvas.restore();
      canvas.drawOval(r, _line());
      canvas.restore();
    }

    // Ørerne hænger ud til siden, når Plonk er skuffet.
    ear(38, -0.22 - sad * 1.05);
    ear(62, 0.22 + sad * 1.05);
  }

  void _head(Canvas canvas) {
    // Manken: en lille pandelok mellem ørerne.
    final mane = Path()
      ..moveTo(42, 31)
      ..quadraticBezierTo(43, 21, 47, 25)
      ..quadraticBezierTo(49, 17, 52, 24)
      ..quadraticBezierTo(56, 19, 58, 31)
      ..close();
    canvas.drawPath(mane, _fill(_dark));
    canvas.drawPath(mane, _line(1.8));

    final head = Rect.fromCenter(
      center: const Offset(50, 46),
      width: 46,
      height: 40,
    );
    canvas.drawOval(head, _fill(_fur));
    canvas.drawOval(head, _line());

    // Den store, lyse mule med næsebor – det, der gør ham til et æsel.
    final muzzle = Rect.fromCenter(
      center: const Offset(50, 60),
      width: 36,
      height: 24,
    );
    canvas.drawOval(muzzle, _fill(_muzzle));
    canvas.drawOval(muzzle, _line());
    for (final x in [43.5, 56.5]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 57), width: 4.5, height: 3.2),
        _fill(_ink),
      );
    }
    // Smilet vender om, når Plonk er skuffet.
    final smile = Path()
      ..moveTo(43, 64 + sad * 2.5)
      ..quadraticBezierTo(50, 69 - sad * 8, 57, 64 + sad * 2.5);
    canvas.drawPath(smile, _line(2));

    // Store, blanke øjne.
    for (final x in [40.0, 60.0]) {
      final o = Offset(x, 42);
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
      for (final x in [40.0, 60.0]) {
        final lid = Rect.fromCenter(
          center: Offset(x, 42),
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

    for (final x in [30.0, 70.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 50), width: 8, height: 4.5),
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

    // Forbenene tegnes ovenpå, så det højre lukker om nålens spids.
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
      old.lift != lift ||
      old.sway != sway ||
      old.santaHat != santaHat ||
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
          m = Mascot(
            size: widget.size,
            squash: squash,
            look: math.sin(t * 2 * math.pi),
            lift: air * widget.size * 0.3,
          );
        } else {
          // Langsom, opgivende vuggen.
          m = Mascot(
            size: widget.size,
            sad: (_enter.value * 1.4).clamp(0.0, 1.0),
            sway: math.sin(t * 2 * math.pi) * 0.07,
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
