import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'mascot.dart';
import 'theme.dart';

/// Easter egg: hele skærmen bliver til en gave, der åbner sig – og ud
/// springer Plonk. I december er det en julegave med sne og nissehue.
Future<void> showGiftSurprise(
  BuildContext context, {
  String name = '',
  DateTime? now,
}) {
  final christmas = (now ?? DateTime.now()).month == 12;
  HapticFeedback.heavyImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (context, _, _) =>
        _GiftScreen(christmas: christmas, name: name.trim()),
    transitionBuilder: (context, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
  );
}

class _GiftScreen extends StatefulWidget {
  const _GiftScreen({required this.christmas, required this.name});
  final bool christmas;
  final String name;

  @override
  State<_GiftScreen> createState() => _GiftScreenState();
}

class _GiftScreenState extends State<_GiftScreen>
    with TickerProviderStateMixin {
  // Gaven lander, vrikker, låget flyver af, og Plonk springer op.
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );
  // Plonk hopper af glæde bagefter, og sneen falder.
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _open.addListener(() {
      if (!_popped && _open.value > 0.58) {
        _popped = true;
        HapticFeedback.mediumImpact();
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.of(context).disableAnimations) {
        _open.value = 1;
        _loop.stop();
      } else {
        _open.forward();
      }
    });
  }

  @override
  void dispose() {
    _open.dispose();
    _loop.dispose();
    super.dispose();
  }

  double _seg(double a, double b, [Curve c = Curves.easeInOut]) =>
      c.transform(((_open.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final xmas = widget.christmas;
    final bg = xmas ? const Color(0xFF12324F) : Kort.paper;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_open.value >= 0.95) Navigator.of(context).pop();
      },
      child: Material(
        color: bg,
        child: AnimatedBuilder(
          animation: Listenable.merge([_open, _loop]),
          builder: (context, _) {
            final size = MediaQuery.of(context).size;
            final box = math.min(size.width * 0.62, size.height * 0.42);
            // Landing (0–0.18), vrik (0.22–0.45), låg af (0.45–0.62),
            // Plonk op (0.55–0.8), tekst (0.75–0.95).
            final drop = _seg(0, 0.18, Curves.bounceOut);
            final wiggle = _open.value > 0.22 && _open.value < 0.45
                ? math.sin(_open.value * 90) * 0.06 * (1 - _seg(0.22, 0.45))
                : 0.0;
            final lid = _seg(0.45, 0.62, Curves.easeOutCubic);
            final rise = _seg(0.55, 0.8, Curves.elasticOut);
            final text = _seg(0.75, 0.95);
            final hop = _open.value >= 1
                ? math.max(0.0, math.sin(_loop.value * math.pi * 2)) * 18
                : 0.0;

            return Stack(
              children: [
                if (xmas)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _SnowPainter(
                        (DateTime.now().millisecondsSinceEpoch % 9000) / 9000,
                      ),
                    ),
                  ),
                Align(
                  alignment: const Alignment(0, 0.2),
                  child: Transform.translate(
                    offset: Offset(0, -(1 - drop) * size.height * 0.7),
                    child: Transform.rotate(
                      angle: wiggle,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: box,
                        height: box * 1.6,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomCenter,
                          children: [
                            // Plonk – skjult i kassen, til låget er af.
                            Positioned(
                              // Fødderne bliver nede i kassen – han stikker op af den.
                              bottom: box * 0.02 + rise * box * 0.46 + hop,
                              child: Opacity(
                                opacity: rise > 0 ? 1 : 0,
                                child: Mascot(
                                  size: box * 0.72,
                                  santaHat: xmas,
                                  squash: hop > 0 ? 0 : (1 - rise) * 0.3,
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _BoxPainter(lid: lid, christmas: xmas),
                              ),
                            ),
                            // Til/fra-kortet hænger i båndet og svinger lidt.
                            Positioned(
                              left: box * 0.57,
                              bottom: box * 0.72 - box * 0.06,
                              child: Opacity(
                                opacity: text,
                                child: Transform.rotate(
                                  alignment: Alignment.topLeft,
                                  angle:
                                      0.22 +
                                      math.sin(_loop.value * math.pi * 2) *
                                          0.05,
                                  child: FractionalTranslation(
                                    translation: const Offset(0, 1),
                                    child: _GiftTag(
                                      width: box * 0.42,
                                      to: widget.name,
                                      christmas: xmas,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_popped)
                  const Positioned.fill(
                    child: IgnorePointer(child: ConfettiBurst()),
                  ),
                Positioned(
                  left: 24 + MediaQuery.of(context).padding.left,
                  right: 24 + MediaQuery.of(context).padding.right,
                  top: math.max(
                    size.height * 0.12,
                    MediaQuery.of(context).padding.top + 16,
                  ),
                  child: Opacity(
                    opacity: text,
                    child: Transform.translate(
                      offset: Offset(0, (1 - text) * 20),
                      child: Column(
                        children: [
                          Text(
                            xmas ? tr('Glædelig jul!') : tr('Overraskelse!'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 44,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                              color: xmas ? Colors.white : Kort.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 36 + MediaQuery.of(context).padding.bottom,
                  child: Opacity(
                    opacity: _seg(0.92, 1),
                    child: Text(
                      tr('Tryk for at lukke'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: xmas
                            ? Colors.white.withValues(alpha: 0.6)
                            : Kort.inkSoft,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Til/fra-kort: et lille pap-mærke med hul og snor.
class _GiftTag extends StatelessWidget {
  const _GiftTag({
    required this.width,
    required this.to,
    required this.christmas,
  });
  final double width;
  final String to;
  final bool christmas;

  @override
  Widget build(BuildContext context) {
    final line = TextStyle(
      fontSize: width * 0.13,
      height: 1.25,
      color: Kort.ink,
      fontWeight: FontWeight.w600,
    );
    final label = line.copyWith(
      fontWeight: FontWeight.w400,
      color: Kort.inkSoft,
    );
    Widget row(String l, String v) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$l ', style: label),
          TextSpan(text: v, style: line),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return CustomPaint(
      painter: _TagPainter(christmas: christmas),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            width * 0.1,
            width * 0.3,
            width * 0.1,
            width * 0.12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (to.isNotEmpty) row(tr('Til:'), to),
              row(tr('Fra:'), 'Rasmus'),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagPainter extends CustomPainter {
  _TagPainter({required this.christmas});
  final bool christmas;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cut = w * 0.16;
    final shape = Path()
      ..moveTo(cut, 0)
      ..lineTo(w - cut, 0)
      ..lineTo(w, cut)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..lineTo(0, cut)
      ..close();
    // Mærket hænger ned fra hullet øverst i midten.
    canvas.save();
    canvas.translate(-w / 2, 0);
    canvas.drawPath(
      shape.shift(const Offset(2, 3)),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    canvas.drawPath(shape, Paint()..color = const Color(0xFFFBF6EC));
    final ink = Paint()
      ..color = Kort.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.03
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(shape, ink);
    final hole = Offset(w / 2, w * 0.13);
    canvas.drawCircle(
      hole,
      w * 0.045,
      Paint()
        ..color = christmas ? const Color(0xFFD2412F) : const Color(0xFF9CC9DD),
    );
    canvas.drawCircle(hole, w * 0.045, ink..strokeWidth = w * 0.02);
    // Snoren op til båndet.
    canvas.drawLine(
      hole,
      Offset(w / 2, -w * 0.02),
      Paint()
        ..color = christmas ? const Color(0xFFE8B53A) : Kort.pin
        ..strokeWidth = w * 0.035
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TagPainter old) => old.christmas != christmas;
}

/// Let snefald til forsiden i december.
class Snowfall extends StatefulWidget {
  const Snowfall({super.key, this.color = Colors.white, this.count = 90});
  final Color color;
  final int count;

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return const SizedBox();
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _t,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _SnowPainter(
              _t.value,
              color: widget.color,
              count: widget.count,
            ),
          ),
        ),
      ),
    );
  }
}

/// Gaven: kasse med bånd og et låg med sløjfe, der flyver af.
class _BoxPainter extends CustomPainter {
  _BoxPainter({required this.lid, required this.christmas});
  final double lid;
  final bool christmas;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final boxColor = christmas
        ? const Color(0xFFD2412F)
        : const Color(0xFF9CC9DD);
    final ribbon = christmas ? const Color(0xFFE8B53A) : Kort.pin;
    final ink = Paint()
      ..color = Kort.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.022
      ..strokeJoin = StrokeJoin.round;
    Paint fill(Color c) => Paint()..color = c;

    // Kassen
    final body = Rect.fromLTWH(w * 0.06, h - w * 0.72, w * 0.88, w * 0.72);
    final bodyR = RRect.fromRectAndRadius(body, Radius.circular(w * 0.04));
    canvas.drawRRect(bodyR, fill(boxColor));
    // Lidt mørkere inderside øverst, så det ligner en åben kasse.
    if (lid > 0) {
      canvas.drawRect(
        Rect.fromLTWH(body.left, body.top, body.width, w * 0.06),
        fill(Color.lerp(boxColor, Colors.black, 0.35)!),
      );
    }
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(w / 2, body.center.dy),
        width: w * 0.14,
        height: body.height,
      ),
      fill(ribbon),
    );
    canvas.drawRRect(bodyR, ink);

    // Låget med sløjfe – løfter sig, drejer og flyver ud til siden.
    canvas.save();
    final lidH = w * 0.2;
    final lidCenter = Offset(w / 2, body.top - lidH / 2 + 2);
    canvas.translate(
      lidCenter.dx + lid * w * 0.9,
      lidCenter.dy - math.sin(lid * math.pi) * h * 0.35 - lid * h * 0.1,
    );
    canvas.rotate(lid * 1.4);
    canvas.scale(1 - lid * 0.25);
    final lidRect = Rect.fromCenter(
      center: Offset.zero,
      width: w,
      height: lidH,
    );
    final lidR = RRect.fromRectAndRadius(lidRect, Radius.circular(w * 0.04));
    canvas.drawRRect(lidR, fill(Color.lerp(boxColor, Colors.white, 0.12)!));
    canvas.drawRect(
      Rect.fromCenter(center: Offset.zero, width: w * 0.14, height: lidH),
      fill(ribbon),
    );
    canvas.drawRRect(lidR, ink);
    // Sløjfe
    for (final side in [-1.0, 1.0]) {
      final loop = Path()
        ..moveTo(0, -lidH / 2)
        ..cubicTo(
          side * w * 0.12,
          -lidH / 2 - w * 0.22,
          side * w * 0.34,
          -lidH / 2 - w * 0.12,
          side * w * 0.06,
          -lidH / 2 - w * 0.01,
        )
        ..close();
      canvas.drawPath(loop, fill(ribbon));
      canvas.drawPath(loop, ink);
    }
    canvas.drawCircle(Offset(0, -lidH / 2 - w * 0.02), w * 0.045, fill(ribbon));
    canvas.drawCircle(Offset(0, -lidH / 2 - w * 0.02), w * 0.045, ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoxPainter old) =>
      old.lid != lid || old.christmas != christmas;
}

/// Sne, der falder roligt.
class _SnowPainter extends CustomPainter {
  _SnowPainter(this.t, {this.color = Colors.white, this.count = 90});
  final double t;
  final Color color;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final p = Paint()..color = color.withValues(alpha: color.a * 0.85);
    for (var i = 0; i < count; i++) {
      final x0 = r.nextDouble() * size.width;
      final speed = 0.3 + r.nextDouble() * 0.7;
      final rad = 1.5 + r.nextDouble() * 3;
      final phase = r.nextDouble();
      final y = ((phase + t * speed) % 1) * (size.height + 20) - 10;
      final x = x0 + math.sin((t + phase) * math.pi * 2) * 12;
      canvas.drawCircle(Offset(x, y), rad, p);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter old) => old.t != t;
}
