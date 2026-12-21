import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';

/// Skøre statuslinjer, mens Plonk finder steder – i Sims-ånden:
/// de skifter hvert sekund og er mere eller mindre umulige.
const _quipsDa = [
  'Retikulerer kortnåle …',
  'Folder Grønland sammen …',
  'Tæller køer i Sønderjylland …',
  'Pudser Plonks hove …',
  'Forhandler med Google-bilen …',
  'Skubber Bornholm lidt tættere på …',
  'Kalibrerer æselører …',
  'Retter højdekurverne ud …',
  'Gemmer vejskilte bag buske …',
  'Spørger en måge om vej …',
  'Glatter rundkørsler ud …',
  'Tegner ækvator op med kridt …',
  'Henter verden ned fra loftet …',
  'Lærer Plonk at læse kort …',
  'Visker stednavne ud …',
  'Venter på grønt lys i Rom …',
  'Ruller Danmark ud …',
  'Tæller rundkørsler i Herning …',
  'Vender kompasset på hovedet …',
  'Fodrer Street View-bilen …',
  'Sorterer skyer efter størrelse …',
  'Strammer meridianerne …',
  'Pakker madpakke til Plonk …',
  'Gætter selv først (for en sikkerheds skyld) …',
  'Flytter Mount Everest 3 cm …',
  'Overtaler en ko til at flytte sig …',
];

const _quipsEn = [
  'Reticulating map pins …',
  'Folding Greenland …',
  'Counting cows in Jutland …',
  "Polishing Plonk's hooves …",
  'Negotiating with the Google car …',
  'Nudging Bornholm a bit closer …',
  'Calibrating donkey ears …',
  'Straightening contour lines …',
  'Hiding road signs behind bushes …',
  'Asking a seagull for directions …',
  'Smoothing out roundabouts …',
  'Drawing the equator in chalk …',
  'Fetching the world from the attic …',
  'Teaching Plonk to read maps …',
  'Erasing place names …',
  'Waiting for a green light in Rome …',
  'Unrolling Denmark …',
  'Counting roundabouts …',
  'Turning the compass upside down …',
  'Feeding the Street View car …',
  'Sorting clouds by size …',
  'Tightening the meridians …',
  'Packing a lunch for Plonk …',
  'Guessing first (just in case) …',
  'Moving Mount Everest 3 cm …',
  'Persuading a cow to move …',
];

class LoadingQuips extends StatefulWidget {
  const LoadingQuips({super.key, this.style});
  final TextStyle? style;

  @override
  State<LoadingQuips> createState() => _LoadingQuipsState();
}

class _LoadingQuipsState extends State<LoadingQuips> {
  late final List<String> _quips = [...(isDanish ? _quipsDa : _quipsEn)]
    ..shuffle(math.Random());
  int _i = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 1300), (_) {
      if (mounted) setState(() => _i = (_i + 1) % _quips.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style =
        widget.style ??
        Theme.of(context).textTheme.titleMedium?.copyWith(color: Kort.ink);
    return SizedBox(
      height: 56,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.4),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: Text(
          _quips[_i],
          key: ValueKey(_i),
          textAlign: TextAlign.center,
          style: style,
        ),
      ),
    );
  }
}
