import '../l10n.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../chat.dart';
import '../config.dart';
import '../dialogs.dart';
import '../game_client.dart';
import '../invite.dart';
import '../mascot.dart';
import '../quips.dart';
import '../scroll_hint.dart';
import '../street_view.dart';
import '../theme.dart';
import '../reactions.dart';
import '../turn_live.dart';
import '../turns.dart';
import '../friends.dart';
import 'chat_screen.dart';
import 'friends_board.dart';

part 'turn_screen.dart';

/// Ét spil fra lobby til slutstilling. Skærmen skifter efter serverens fase.
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.client});

  final GameClient client;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  GameClient get c => widget.client;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) c.appResumed();
  }

  // Indlæsningen vises mindst så længe, at man kan nå at se Plonk hoppe –
  // ellers blinker den bare forbi, når serveren er hurtig.
  static const _minLoading = Duration(milliseconds: 2600);
  DateTime? _loadingSince;
  Timer? _hold;

  Phase _shownPhase() {
    final p = c.phase;
    final loadingLike = p == Phase.connecting || p == Phase.loading;
    if (loadingLike) {
      _loadingSince ??= DateTime.now();
      return Phase.loading;
    }
    final since = _loadingSince;
    if (since != null && p == Phase.round) {
      final left = _minLoading - DateTime.now().difference(since);
      if (left > Duration.zero) {
        _hold ??= Timer(left, () {
          _hold = null;
          _loadingSince = null;
          if (mounted) setState(() {});
        });
        return Phase.loading;
      }
    }
    _loadingSince = null;
    return p;
  }

  @override
  void dispose() {
    _hold?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    c.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (c.phase == Phase.finished || c.phase == Phase.error) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Afbryd spillet?')),
        content: Text(
          c.solo
              ? tr('Dine point i dette spil går tabt.')
              : tr('Du kan ikke komme tilbage i samme spil.'),
        ),
        actions: confirmActions(ctx, keep: tr('Bliv'), destroy: tr('Afbryd')),
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (await _confirmLeave() && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: switch (_shownPhase()) {
            Phase.connecting => _Waiting(text: tr('Forbinder …')),
            Phase.matchmaking => _Matchmaking(client: c),
            Phase.lobby => _Lobby(client: c),
            Phase.loading => _Waiting(
              text: tr('Plonk hopper rundt og finder steder …'),
              mascot: true,
            ),
            Phase.round => _Round(client: c),
            Phase.result => _Result(client: c),
            Phase.finished => _Final(client: c),
            Phase.error => _Error(
              message: c.errorMessage ?? tr('Der skete en fejl.'),
            ),
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------- små skærme

class _Waiting extends StatelessWidget {
  const _Waiting({required this.text, this.mascot = false});
  final String text;
  final bool mascot;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              mascot
                  ? const BouncingMascot(size: 110)
                  : const CircularProgressIndicator(),
              const SizedBox(height: 16),
              // Mens Plonk finder steder, skifter teksten hele tiden.
              mascot
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: LoadingQuips(),
                    )
                  : Text(text, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Mascot(size: 90, squash: 1),
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Til forsiden')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Matchmaking extends StatefulWidget {
  const _Matchmaking({required this.client});
  final GameClient client;

  @override
  State<_Matchmaking> createState() => _MatchmakingState();
}

class _MatchmakingState extends State<_Matchmaking> {
  /// Så længe venter man, før Plonk foreslår at spille alene.
  static const patience = Duration(seconds: 45);
  Timer? _timer;
  bool _nobody = false;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  void _wait() {
    _timer?.cancel();
    _timer = Timer(patience, () {
      if (mounted && widget.client.waiting <= 1) {
        setState(() => _nobody = true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    final others = math.max(0, client.waiting - 1);
    final region = client.regionName.isEmpty
        ? regionById(client.regionId).label
        : client.regionName;
    // Dukker der nogen op, mens man læser beskeden, går det bare i gang.
    final nobody = _nobody && others == 0;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Find modspillere'))),
      body: SafeArea(
        top: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: nobody
                        ? const Mascot(size: 110)
                        : const BouncingMascot(size: 110),
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      nobody
                          ? tr('Der er ingen andre lige nu')
                          : others == 0
                          ? tr('Venter på en modspiller …')
                          : tr('Fandt {n} – starter om lidt …', {'n': others}),
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    nobody
                        ? tr(
                            'Plonk har kigget sig om i {name}, men ingen andre leder efter et spil. Du kan spille alene, eller blive og vente lidt endnu.',
                            {'name': region},
                          )
                        : tr('Region: {name}', {'name': region}),
                    textAlign: TextAlign.center,
                  ),
                  if (nobody) ...[
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () => client.switchToSolo(),
                      icon: const Icon(Icons.person_rounded),
                      label: Text(tr('Spil alene i stedet')),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _nobody = false);
                        _wait();
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: Text(tr('Bliv ved med at vente')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Lobby extends StatelessWidget {
  const _Lobby({required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(client.regionName)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (!client.quick) ...[
              Text(
                tr('Spilkode'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: client.code ?? ''));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr('Koden er kopieret'))),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    client.code ?? '',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      letterSpacing: 8,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Builder(
                  builder: (btn) => FilledButton.icon(
                    onPressed: () => Invite.share(
                      btn,
                      client.code ?? '',
                      region: client.regionName,
                      rounds: client.rounds,
                    ),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(tr('Send invitation')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Eller tryk på koden for at kopiere den.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
            ],
            // Hvad er det for et spil – så man ved, hvad man inviterer til.
            Text(
              client.regionName,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: Kort.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              client.seconds == 0
                  ? tr('{n} runder · ingen tidsgrænse', {'n': client.rounds})
                  : tr('{n} runder · {s} sek. pr. runde', {
                      'n': client.rounds,
                      's': client.seconds,
                    }),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Spillere ({n})', {'n': client.players.length}),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final p in client.players)
              ListTile(
                leading: CircleAvatar(
                  child: Text(p.name.characters.first.toUpperCase()),
                ),
                title: Text(
                  p.id == client.playerId
                      ? tr('{name} (dig)', {'name': p.name})
                      : p.name,
                ),
                trailing: p.id == client.hostId ? Text(tr('Vært')) : null,
              ),
            const SizedBox(height: 24),
            if (client.isHost)
              FilledButton.icon(
                onPressed: client.start,
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  tr('Start spillet ({n} runder)', {'n': client.rounds}),
                ),
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
                ),
              )
            else
              Text(
                tr('Venter på at værten starter …'),
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- runde

class _Round extends StatefulWidget {
  const _Round({required this.client});
  final GameClient client;

  @override
  State<_Round> createState() => _RoundState();
}

class _RoundState extends State<_Round> {
  GameClient get client => widget.client;
  // Panoramaet nøgles også på panoId, så en ny runde altid starter forfra.
  final _reset = ValueNotifier<int>(0);

  @override
  void dispose() {
    _reset.dispose();
    super.dispose();
  }

  Future<void> _openGuess(BuildContext context) async {
    final pos = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => GuessMap(
          region: regionById(client.regionId),
          bbox: client.bbox,
          deadline: client.deadline,
          listenable: client,
          keepOpen: () => client.phase == Phase.round,
        ),
        fullscreenDialog: true,
      ),
    );
    if (pos != null) client.guess(pos.latitude, pos.longitude);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connected = client.players.where((p) => p.connected).length;
    return Scaffold(
      // SizedBox.expand: Stack'en skal fylde hele skærmen, ellers bliver den
      // kun så høj som toplinjen, og panoramaet klemmes sammen øverst.
      body: SizedBox.expand(
        child: Stack(
          children: [
            Positioned.fill(
              child: StreetViewWithReset(panoId: client.panoId!, reset: _reset),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  // Hold timeren fri af ur-pillen på iPhone Duo.
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: tr('Afbryd spillet'),
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _Chip(
                        text: tr('Runde {n}/{m}', {
                          'n': client.roundIndex + 1,
                          'm': client.roundTotal,
                        }),
                      ),
                      const SizedBox(width: 8),
                      BackToStartButton(reset: _reset),
                      const Spacer(),
                      if (connected > 1)
                        _Chip(
                          text: tr('{n}/{m} har gættet', {
                            'n': client.guessedCount,
                            'm': connected,
                          }),
                        ),
                      if (client.deadline != null) ...[
                        const SizedBox(width: 8),
                        _Countdown(deadline: client.deadline!),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 32,
              child: SafeArea(
                top: false,
                child: client.hasGuessed
                    ? Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            client.reconnecting
                                ? tr('Forbinder igen …')
                                : client.players
                                          .where((p) => p.connected)
                                          .length >
                                      1
                                ? tr('Gæt sendt – venter på de andre …')
                                : tr('Gæt sendt …'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: () => _openGuess(context),
                        icon: const Icon(Icons.map),
                        label: Text(tr('Gæt på kortet')),
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll(
                            Size.fromHeight(56),
                          ),
                          textStyle: WidgetStatePropertyAll(
                            theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kortet, hvor man sætter sin nål. Bruges både i samtidige spil og i spil på skift.
class GuessMap extends StatefulWidget {
  const GuessMap({
    super.key,
    required this.region,
    this.bbox,
    this.deadline,
    this.listenable,
    this.keepOpen,
  });
  final RegionInfo region;
  final List<double>? bbox;
  final DateTime? deadline;

  /// Lytter på spillet og lukker kortet, når [keepOpen] ikke længere er sand
  /// (fx når tiden løber ud).
  final Listenable? listenable;
  final bool Function()? keepOpen;

  @override
  State<GuessMap> createState() => _GuessMapState();
}

class _GuessMapState extends State<GuessMap>
    with SingleTickerProviderStateMixin {
  LatLng? _pin;

  // Plonk hopper hen og planter nålen, der hvor man trykker.
  static const _plonkSize = 72.0;
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  Offset? _plonkAt; // hvor Plonk står nu (øverste venstre hjørne), null = ikke på kortet
  Offset _hopFrom = Offset.zero;
  Offset _hopTo = Offset.zero;
  LatLng? _pending; // nålen, der er på vej
  Offset? _downAt;
  Offset? _tapAt; // skærmpunktet for seneste tryk
  Size _mapSize = Size.zero;
  Timer? _autoSend;

  /// Sat, så snart kortet er på vej til at lukke. Forhindrer at det lukkes to gange,
  /// hvilket ellers også lukkede spilskærmen bag ved (det var nedbruddet).
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    // Løber tiden ud, mens nålen står der, sendes den – så man ikke mister gættet.
    final d = widget.deadline;
    if (d != null) {
      final left =
          d.difference(DateTime.now()) - const Duration(milliseconds: 900);
      _autoSend = Timer(left.isNegative ? Duration.zero : left, () {
        final p = _pending ?? _pin;
        if (mounted && p != null) _close(p);
      });
    }
    widget.listenable?.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.listenable?.removeListener(_onChange);
    _autoSend?.cancel();
    _hop.dispose();
    super.dispose();
  }

  void _plant(LatLng p) {
    final tap = _tapAt;
    if (tap == null || MediaQuery.of(context).disableAnimations) {
      setState(() => _pin = p);
      return;
    }
    const w = _plonkSize * 100 / 120;
    // Plonk lander, så poten med nålen rammer trykpunktet.
    final to = tap - const Offset(w * 0.72, _plonkSize * 0.86);
    final from = _plonkAt ?? Offset(12, _mapSize.height - _plonkSize - 110);
    setState(() {
      _hopFrom = from;
      _hopTo = to;
      _pending = p;
      _plonkAt = to;
    });
    _hop.forward(from: 0).whenComplete(() {
      if (!mounted || _pending != p) return;
      setState(() {
        _pin = p;
        _pending = null;
      });
    });
  }

  // Lukker kortet, hvis tiden løber ud, mens man sidder og overvejer.
  void _onChange() {
    if (_closing || !mounted) return;
    if (widget.keepOpen?.call() ?? true) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _close(null);
  }

  void _close(LatLng? result) {
    if (_closing) return;
    _closing = true;
    widget.listenable?.removeListener(_onChange);
    Navigator.of(context).pop(result);
  }

  CameraPosition _initialCamera(RegionInfo region) {
    final b = widget.bbox;
    if (b != null && b.length == 4) {
      return CameraPosition(
        target: LatLng((b[1] + b[3]) / 2, (b[0] + b[2]) / 2),
        zoom: 10,
      );
    }
    return CameraPosition(
      target: LatLng(region.lat, region.lng),
      zoom: region.zoom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final region = widget.region;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Hvor er du?')),
        actions: [
          if (widget.deadline != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _Countdown(deadline: widget.deadline!),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _mapSize = constraints.biggest;
          return Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) => _downAt = e.localPosition,
                onPointerUp: (e) {
                  if (_downAt != null &&
                      (e.localPosition - _downAt!).distance < 12) {
                    _tapAt = e.localPosition;
                  }
                },
                child: GoogleMap(
                  initialCameraPosition: _initialCamera(region),
                  onMapCreated: (ctrl) async {
                    final b = widget.bbox;
                    if (b == null || b.length != 4) return;
                    await Future<void>.delayed(
                      const Duration(milliseconds: 300),
                    );
                    await ctrl.animateCamera(
                      CameraUpdate.newLatLngBounds(
                        LatLngBounds(
                          southwest: LatLng(b[1], b[0]),
                          northeast: LatLng(b[3], b[2]),
                        ),
                        40,
                      ),
                    );
                  },
                  onTap: _plant,
                  onCameraMoveStarted: () {
                    // Plonk står fast på skærmen – han hopper af, når kortet flyttes.
                    if (_pending == null && _plonkAt != null) {
                      setState(() => _plonkAt = null);
                    }
                  },
                  markers: {
                    if (_pin != null)
                      Marker(markerId: const MarkerId('pin'), position: _pin!),
                  },
                  myLocationButtonEnabled: false,
                  mapToolbarEnabled: false,
                  // Android viser ellers +/– oven i knappen. Man zoomer med fingrene.
                  zoomControlsEnabled: false,
                  rotateGesturesEnabled: false,
                  tiltGesturesEnabled: false,
                ),
              ),
              if (_plonkAt != null)
                AnimatedBuilder(
                  animation: _hop,
                  builder: (context, _) {
                    final t = _pending == null
                        ? 1.0
                        : Curves.easeInOut.transform(_hop.value);
                    final pos = Offset.lerp(_hopFrom, _hopTo, t)!;
                    final arc = _pending == null
                        ? 0.0
                        : math.sin(_hop.value * math.pi) * 90;
                    final land = _hop.value > 0.85 && _pending != null
                        ? math.sin((_hop.value - 0.85) / 0.15 * math.pi)
                        : 0.0;
                    return Positioned(
                      left: pos.dx,
                      top: pos.dy,
                      child: IgnorePointer(
                        child: Mascot(
                          size: _plonkSize,
                          lift: arc,
                          squash: land,
                          holdingPin: _pending != null,
                        ),
                      ),
                    );
                  },
                ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 32,
                child: SafeArea(
                  child: FilledButton(
                    onPressed: _pin == null ? null : () => _close(_pin),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      // Uigennemsigtig, så bynavne på kortet ikke skinner igennem.
                      disabledBackgroundColor: Kort.paper,
                      disabledForegroundColor: Kort.inkSoft,
                      side: const BorderSide(color: Kort.ink, width: 1.5),
                    ),
                    child: Text(
                      _pin == null
                          ? tr('Tryk på kortet for at sætte en nål')
                          : tr('Bekræft gæt'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- resultat

/// Roligt kort til resultatet: ingen butikker, kirker og busstoppesteder.
const _resultMapStyle =
    '[{"featureType":"poi","stylers":[{"visibility":"off"}]},'
    '{"featureType":"transit","stylers":[{"visibility":"off"}]},'
    '{"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},'
    '{"featureType":"landscape","stylers":[{"color":"#eef0e6"}]},'
    '{"featureType":"water","stylers":[{"color":"#9cc9dd"}]}]';

/// Plonks replik efter, hvor godt runden gik.
(String, bool) _reaction(int points, bool guessed) {
  if (!guessed) return (tr('Tiden løb ud …'), false);
  if (points >= 4800) return (tr('PLONK! Lige i plet!'), true);
  if (points >= 4000) return (tr('Wow, tæt på!'), true);
  if (points >= 2500) return (tr('Ikke dårligt!'), true);
  if (points >= 1000) return (tr('Varmt … men ikke helt'), false);
  if (points >= 200) return (tr('Hov, det var langt væk'), false);
  return (tr('Øv! Helt ude i skoven'), false);
}

class _Result extends StatefulWidget {
  const _Result({required this.client});
  final GameClient client;

  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> with SingleTickerProviderStateMixin {
  late final AnimationController _count = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  GameClient get client => widget.client;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final truth = LatLng(client.truthLat!, client.truthLng!);
    final mine = client.results
        .where((g) => g.playerId == client.playerId)
        .firstOrNull;
    final myPoints = mine?.points ?? 0;
    final guessed = mine?.km != null;
    final (line, happy) = _reaction(myPoints, guessed);
    final multi = client.results.length > 1;

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('truth'),
        position: truth,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(title: tr('Her var det')),
      ),
    };
    final lines = <Polyline>{};
    final points = <LatLng>[truth];
    for (final g in client.results) {
      if (g.lat == null || g.lng == null) continue;
      final pos = LatLng(g.lat!, g.lng!);
      points.add(pos);
      final me = g.playerId == client.playerId;
      markers.add(
        Marker(
          markerId: MarkerId('g${g.playerId}'),
          position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(
            me ? BitmapDescriptor.hueRed : BitmapDescriptor.hueAzure,
          ),
          infoWindow: InfoWindow(title: g.name),
        ),
      );
      lines.add(
        Polyline(
          polylineId: PolylineId('l${g.playerId}'),
          points: [pos, truth],
          width: 4,
          color: me ? Kort.pin : Kort.ink.withValues(alpha: 0.6),
          patterns: _dashes(pos, truth),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 20, 12),
                      child: Row(
                        children: [
                          // Lav knap, så overskriften ikke bliver højere (liggende telefon).
                          IconButton(
                            tooltip: tr('Afbryd spillet'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 30,
                            ),
                            icon: const Icon(Icons.close, color: Kort.ink),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr('Runde {n} af {m}', {
                              'n': client.roundIndex + 1,
                              'm': client.roundTotal,
                            }),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Kort.ink,
                            ),
                          ),
                          const Spacer(),
                          _RoundDots(
                            done: client.roundIndex + 1,
                            total: client.roundTotal,
                          ),
                        ],
                      ),
                    ),
                    // Kortet i en ramme.
                    Expanded(
                      flex: 5,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Kort.ink, width: 2),
                            ),
                            child: GoogleMap(
                              initialCameraPosition: CameraPosition(
                                target: truth,
                                zoom: 4,
                              ),
                              style: _resultMapStyle,
                              markers: markers,
                              polylines: lines,
                              mapToolbarEnabled: false,
                              myLocationButtonEnabled: false,
                              zoomControlsEnabled: false,
                              onMapCreated: (ctrl) =>
                                  _showBoth(ctrl, points, truth),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Resultatet med Plonks reaktion.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          SizedBox(
                            width: 92,
                            child: ReactingMascot(happy: happy, size: 84),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ScaleTransition(
                                  alignment: Alignment.bottomLeft,
                                  scale: CurvedAnimation(
                                    parent: _count,
                                    curve: const Interval(
                                      0.1,
                                      0.55,
                                      curve: Curves.elasticOut,
                                    ),
                                  ),
                                  child: _SpeechBubble(text: line),
                                ),
                                const SizedBox(height: 6),
                                AnimatedBuilder(
                                  animation: _count,
                                  builder: (context, _) {
                                    final t = Curves.easeOutCubic.transform(
                                      _count.value,
                                    );
                                    return Text(
                                      '+${(myPoints * t).round()}',
                                      style: const TextStyle(
                                        fontSize: 52,
                                        height: 1,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1.5,
                                        color: Kort.pin,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  guessed
                                      ? _formatKm(mine!.km!, fromSpot: true)
                                      : tr('Intet gæt'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: Kort.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: AnimatedBuilder(
                        animation: _count,
                        builder: (context, _) => _ScoreBar(
                          value:
                              myPoints /
                              5000 *
                              Curves.easeOutCubic.transform(_count.value),
                        ),
                      ),
                    ),
                    if (multi)
                      Expanded(
                        flex: 3,
                        child: ScrollHint(
                          builder: (sc) => ListView(
                            controller: sc,
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            children: [
                              for (var i = 0; i < client.results.length; i++)
                                _StandingRow(
                                  rank: i + 1,
                                  name: client.results[i].name,
                                  detail: client.results[i].km == null
                                      ? tr('Nåede ikke at gætte')
                                      : _formatKm(client.results[i].km!),
                                  points: '+${client.results[i].points}',
                                  total: client.results[i].total,
                                  me:
                                      client.results[i].playerId ==
                                      client.playerId,
                                ),
                            ],
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                        child: Text(
                          tr('{n} point i alt', {'n': mine?.total ?? 0}),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Kort.ink,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (client.manualNext)
                      _ReadyButton(client: client)
                    else if (client.nextAt != null)
                      _NextBar(until: client.nextAt!, last: client.lastRound),
                  ],
                ),
              ),
            ),
          ),
          if (myPoints >= 3000) const Positioned.fill(child: ConfettiBurst()),
        ],
      ),
    );
  }
}

class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(14),
          topRight: Radius.circular(14),
          bottomRight: Radius.circular(14),
          bottomLeft: Radius.circular(3),
        ),
        border: Border.all(color: Kort.ink, width: 1.5),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Kort.ink,
        ),
      ),
    );
  }
}

class _ScoreBar extends StatelessWidget {
  const _ScoreBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 14,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: Kort.ink, width: 1.5),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(
              decoration: BoxDecoration(
                color: Kort.pin,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('0', style: TextStyle(fontSize: 12, color: Kort.inkSoft)),
            Text('5000', style: TextStyle(fontSize: 12, color: Kort.inkSoft)),
          ],
        ),
      ],
    );
  }
}

class _RoundDots extends StatelessWidget {
  const _RoundDots({required this.done, required this.total});
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(left: 5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < done ? Kort.ink : Colors.transparent,
              border: Border.all(color: Kort.ink, width: 1.5),
            ),
          ),
      ],
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.name,
    required this.detail,
    required this.points,
    required this.total,
    required this.me,
  });

  final int rank;
  final String name;
  final String detail;
  final String points;
  final int total;
  final bool me;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: me ? Kort.ink : Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: me ? Kort.ink : Kort.ink.withValues(alpha: 0.15),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '$rank',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: me ? Kort.paper : Kort.ink,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  me ? tr('{name} (dig)', {'name': name}) : name,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: me ? Kort.paper : Kort.ink,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 13,
                    color: me ? Kort.land : Kort.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                points,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: me ? Kort.paper : Kort.pin,
                ),
              ),
              Text(
                tr('{n} i alt', {'n': total}),
                style: TextStyle(
                  fontSize: 12,
                  color: me ? Kort.land : Kort.inkSoft,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Næste runde" – man går selv videre, når man er færdig med at kigge.
class _ReadyButton extends StatelessWidget {
  const _ReadyButton({required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final waiting = client.iAmReady && client.readyTotal > 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: client.iAmReady ? null : client.ready,
            icon: Icon(
              client.lastRound
                  ? Icons.emoji_events_rounded
                  : Icons.arrow_forward_rounded,
            ),
            label: Text(
              waiting
                  ? tr('Venter på de andre ({n}/{m})', {
                      'n': client.readyCount,
                      'm': client.readyTotal,
                    })
                  : client.lastRound
                  ? tr('Se slutstillingen')
                  : tr('Næste runde'),
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
          if (client.nextAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _Ticker(
                until: client.nextAt!,
                builder: (left) => Text(
                  tr('Går videre af sig selv om {n} s', {'n': left}),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Kort.inkSoft, fontSize: 13),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bygger igen hvert sekund med antal sekunder tilbage.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.until, required this.builder});
  final DateTime until;
  final Widget Function(int left) builder;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> {
  late final Timer _t = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _t;
    final left = math.max(0, widget.until.difference(DateTime.now()).inSeconds);
    return widget.builder(left);
  }
}

/// Tynd bjælke i bunden, der løber ud, indtil næste runde starter.
class _NextBar extends StatefulWidget {
  const _NextBar({required this.until, required this.last});
  final DateTime until;
  final bool last;

  @override
  State<_NextBar> createState() => _NextBarState();
}

class _NextBarState extends State<_NextBar>
    with SingleTickerProviderStateMixin {
  late final Duration _total = widget.until.difference(DateTime.now());
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _total.isNegative ? Duration.zero : _total,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final left = (_total.inMilliseconds * (1 - _c.value) / 1000).ceil();
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.last
                    ? tr('Slutstilling om {n} s', {'n': left})
                    : tr('Næste runde om {n} s', {'n': left}),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Kort.inkSoft,
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: 1 - _c.value,
                  minHeight: 5,
                  backgroundColor: Kort.ink.withValues(alpha: 0.1),
                  color: Kort.ink,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Zoomer resultatkortet, så både gættet og facit kan ses. Ligger de på hver
/// sin side af jorden, vises hele verden i stedet – det er sikrere end at
/// presse et kæmpe område ind. Fejler det, bliver kortet bare stående.
Future<void> _showBoth(
  GoogleMapController ctrl,
  List<LatLng> pts,
  LatLng truth,
) async {
  await Future<void>.delayed(const Duration(milliseconds: 400));
  try {
    if (pts.length < 2) {
      await ctrl.animateCamera(CameraUpdate.newLatLngZoom(truth, 8));
      return;
    }
    final b = _bounds(pts);
    final lngSpan = b.northeast.longitude - b.southwest.longitude;
    final latSpan = b.northeast.latitude - b.southwest.latitude;
    if (lngSpan > 150 || latSpan > 100) {
      await ctrl.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(
            (b.northeast.latitude + b.southwest.latitude) / 2,
            (b.northeast.longitude + b.southwest.longitude) / 2,
          ),
          0.5,
        ),
      );
    } else {
      await ctrl.animateCamera(CameraUpdate.newLatLngBounds(b, 60));
    }
  } catch (_) {
    // Kortet er måske allerede lukket – så er der intet at zoome.
  }
}

/// Stiplet linje mellem gæt og facit.
/// På Android måles stregerne i pixels, men på iPhone i *meter*. En linje
/// tværs over jorden blev derfor til over en halv million streger, og så
/// lukkede iPhonen appen. På iPhone deles linjen i stedet i ca. 40 streger,
/// uanset hvor lang den er.
List<PatternItem> _dashes(LatLng a, LatLng b) {
  if (defaultTargetPlatform != TargetPlatform.iOS) {
    return [PatternItem.dash(14), PatternItem.gap(8)];
  }
  final meters = _distanceKm(a, b) * 1000;
  final dash = math.max(20.0, meters / 64);
  return [PatternItem.dash(dash), PatternItem.gap(dash * 0.6)];
}

double _distanceKm(LatLng a, LatLng b) {
  const r = 6371.0;
  final p = math.pi / 180;
  final dLat = (b.latitude - a.latitude) * p;
  final dLng = (b.longitude - a.longitude) * p;
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(a.latitude * p) *
          math.cos(b.latitude * p) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
}

LatLngBounds _bounds(List<LatLng> pts) {
  var s = pts.first.latitude, n = s, w = pts.first.longitude, e = w;
  for (final p in pts) {
    s = math.min(s, p.latitude);
    n = math.max(n, p.latitude);
    w = math.min(w, p.longitude);
    e = math.max(e, p.longitude);
  }
  return LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e));
}

String _formatKm(double km, {bool fromSpot = false}) {
  final String n;
  final String unit;
  if (km < 1) {
    n = '${(km * 1000).round()}';
    unit = 'm';
  } else if (km < 100) {
    final v = km.toStringAsFixed(1);
    n = isDanish ? v.replaceAll('.', ',') : v;
    unit = 'km';
  } else {
    n = '${km.round()}';
    unit = 'km';
  }
  return tr(fromSpot ? '{n} $unit fra stedet' : '{n} $unit væk', {'n': n});
}

// ---------------------------------------------------------------- slut

class _Final extends StatelessWidget {
  const _Final({required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const medals = ['🥇', '🥈', '🥉'];
    final max = client.rounds * 5000;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(tr('Slutstilling')),
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Center(child: BouncingMascot(size: 100)),
                const SizedBox(height: 16),
                for (var i = 0; i < client.standings.length; i++)
                  Card(
                    color: client.standings[i].playerId == client.playerId
                        ? theme.colorScheme.primaryContainer
                        : null,
                    child: ListTile(
                      leading: Text(
                        i < 3 ? medals[i] : '${i + 1}.',
                        style: const TextStyle(fontSize: 28),
                      ),
                      title: Text(
                        client.standings[i].name,
                        style: theme.textTheme.titleMedium,
                      ),
                      trailing: Text(
                        '${client.standings[i].total} / $max',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                // Spil med venner (ikke mod fremmede) tæller på scoretavlen.
                if (!client.quick && client.standings.length > 1)
                  const AfterGameBoard(),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
                  ),
                  child: Text(tr('Til forsiden')),
                ),
              ],
            ),
            const Positioned.fill(child: IgnorePointer(child: ConfettiBurst())),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- byggeklodser

class _Chip extends StatelessWidget {
  const _Chip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown({required this.deadline});
  final DateTime deadline;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = math.max(
      0,
      widget.deadline.difference(DateTime.now()).inSeconds,
    );
    return _Chip(text: '⏱ $left s');
  }
}
