import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../config.dart';
import '../game_client.dart';
import '../mascot.dart';
import '../street_view.dart';

/// Ét spil fra lobby til slutstilling. Skærmen skifter efter serverens fase.
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.client});

  final GameClient client;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameClient get c => widget.client;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (c.phase == Phase.finished || c.phase == Phase.error) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Forlad spillet?'),
        content: const Text('Du kan ikke komme tilbage i samme spil.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bliv'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Forlad'),
          ),
        ],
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
          child: switch (c.phase) {
            Phase.connecting => const _Waiting(text: 'Forbinder …'),
            Phase.matchmaking => _Matchmaking(client: c),
            Phase.lobby => _Lobby(client: c),
            Phase.loading => const _Waiting(
              text: 'Plonk hopper rundt og finder steder …',
              mascot: true,
            ),
            Phase.round => _Round(client: c),
            Phase.result => _Result(client: c),
            Phase.finished => _Final(client: c),
            Phase.error => _Error(
              message: c.errorMessage ?? 'Der skete en fejl.',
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
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            mascot
                ? const BouncingMascot(size: 110)
                : const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(text, style: Theme.of(context).textTheme.titleMedium),
          ],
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
      body: Center(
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
                child: const Text('Til forsiden'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Matchmaking extends StatelessWidget {
  const _Matchmaking({required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final others = math.max(0, client.waiting - 1);
    return Scaffold(
      appBar: AppBar(title: const Text('Find modspillere')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BouncingMascot(size: 110),
              const SizedBox(height: 24),
              Text(
                others == 0
                    ? 'Venter på en modspiller …'
                    : 'Fandt $others – starter om lidt …',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Region: ${client.regionName.isEmpty ? regionById(client.regionId).label : client.regionName}',
                textAlign: TextAlign.center,
              ),
            ],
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
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (!client.quick) ...[
            Text(
              'Spilkode',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Clipboard.setData(ClipboardData(text: client.code ?? ''));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Koden er kopieret')),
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
            Text(
              'Tryk for at kopiere og send den til dine venner.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
          ],
          Text(
            '${client.rounds} runder · '
            '${client.seconds == 0 ? 'ingen tidsgrænse' : '${client.seconds} sek. pr. runde'}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Spillere (${client.players.length})',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final p in client.players)
            ListTile(
              leading: CircleAvatar(
                child: Text(p.name.characters.first.toUpperCase()),
              ),
              title: Text(p.id == client.playerId ? '${p.name} (dig)' : p.name),
              trailing: p.id == client.hostId ? const Text('Vært') : null,
            ),
          const SizedBox(height: 24),
          if (client.isHost)
            FilledButton.icon(
              onPressed: client.start,
              icon: const Icon(Icons.play_arrow),
              label: Text('Start spillet (${client.rounds} runder)'),
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
              ),
            )
          else
            const Text(
              'Venter på at værten starter …',
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- runde

class _Round extends StatelessWidget {
  const _Round({required this.client});
  final GameClient client;

  Future<void> _openGuess(BuildContext context) async {
    final pos = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => _GuessMap(client: client),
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
            Positioned.fill(child: StreetViewPanorama(panoId: client.panoId!)),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      _Chip(
                        text:
                            'Runde ${client.roundIndex + 1}/${client.roundTotal}',
                      ),
                      const Spacer(),
                      if (connected > 1)
                        _Chip(
                          text: '${client.guessedCount}/$connected har gættet',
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
                            'Gæt sendt – venter på de andre …',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: () => _openGuess(context),
                        icon: const Icon(Icons.map),
                        label: const Text('Gæt på kortet'),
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

class _GuessMap extends StatefulWidget {
  const _GuessMap({required this.client});
  final GameClient client;

  @override
  State<_GuessMap> createState() => _GuessMapState();
}

class _GuessMapState extends State<_GuessMap> {
  LatLng? _pin;

  /// Sat, så snart kortet er på vej til at lukke. Forhindrer at det lukkes to gange,
  /// hvilket ellers også lukkede spilskærmen bag ved (det var nedbruddet).
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.client.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.client.removeListener(_onChange);
    super.dispose();
  }

  // Lukker kortet, hvis tiden løber ud, mens man sidder og overvejer.
  void _onChange() {
    if (_closing || !mounted) return;
    if (widget.client.phase == Phase.round) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _close(null);
  }

  void _close(LatLng? result) {
    if (_closing) return;
    _closing = true;
    widget.client.removeListener(_onChange);
    Navigator.of(context).pop(result);
  }

  CameraPosition _initialCamera(RegionInfo region) {
    final b = widget.client.bbox;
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
    final region = regionById(widget.client.regionId);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hvor er du?'),
        actions: [
          if (widget.client.deadline != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _Countdown(deadline: widget.client.deadline!),
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          GoogleMap(
            initialCameraPosition: _initialCamera(region),
            onMapCreated: (ctrl) async {
              final b = widget.client.bbox;
              if (b == null || b.length != 4) return;
              await Future<void>.delayed(const Duration(milliseconds: 300));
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
            onTap: (p) => setState(() => _pin = p),
            markers: {
              if (_pin != null)
                Marker(markerId: const MarkerId('pin'), position: _pin!),
            },
            myLocationButtonEnabled: false,
            mapToolbarEnabled: false,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: SafeArea(
              child: FilledButton(
                onPressed: _pin == null ? null : () => _close(_pin),
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
                ),
                child: Text(
                  _pin == null
                      ? 'Tryk på kortet for at sætte en nål'
                      : 'Bekræft gæt',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- resultat

class _Result extends StatelessWidget {
  const _Result({required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final truth = LatLng(client.truthLat!, client.truthLng!);
    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('truth'),
        position: truth,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: const InfoWindow(title: 'Her var det'),
      ),
    };
    final lines = <Polyline>{};
    final points = <LatLng>[truth];
    for (final g in client.results) {
      if (g.lat == null || g.lng == null) continue;
      final pos = LatLng(g.lat!, g.lng!);
      points.add(pos);
      final mine = g.playerId == client.playerId;
      markers.add(
        Marker(
          markerId: MarkerId('g${g.playerId}'),
          position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(
            mine ? BitmapDescriptor.hueAzure : BitmapDescriptor.hueRed,
          ),
          infoWindow: InfoWindow(title: g.name),
        ),
      );
      lines.add(
        Polyline(
          polylineId: PolylineId('l${g.playerId}'),
          points: [pos, truth],
          width: 3,
          color: mine ? Colors.blue : Colors.redAccent,
          patterns: [PatternItem.dash(12), PatternItem.gap(8)],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text('Runde ${client.roundIndex + 1}/${client.roundTotal}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: _Countdown(
                deadline: client.nextAt!,
                prefix: client.lastRound ? 'Slutstilling om ' : 'Næste om ',
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: truth, zoom: 4),
              markers: markers,
              polylines: lines,
              mapToolbarEnabled: false,
              myLocationButtonEnabled: false,
              onMapCreated: (ctrl) async {
                await Future<void>.delayed(const Duration(milliseconds: 400));
                if (points.length > 1) {
                  await ctrl.animateCamera(
                    CameraUpdate.newLatLngBounds(_bounds(points), 60),
                  );
                } else {
                  await ctrl.animateCamera(
                    CameraUpdate.newLatLngZoom(truth, 8),
                  );
                }
              },
            ),
          ),
          Expanded(
            flex: 2,
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (final g in client.results)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: g.playerId == client.playerId
                          ? theme.colorScheme.primaryContainer
                          : null,
                      child: Text(g.name.characters.first.toUpperCase()),
                    ),
                    title: Text(
                      g.playerId == client.playerId
                          ? '${g.name} (dig)'
                          : g.name,
                    ),
                    subtitle: Text(
                      g.km == null ? 'Nåede ikke at gætte' : _formatKm(g.km!),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '+${g.points}',
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          '${g.total} i alt',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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

String _formatKm(double km) {
  if (km < 1) return '${(km * 1000).round()} m væk';
  if (km < 100) return '${km.toStringAsFixed(1).replaceAll('.', ',')} km væk';
  return '${km.round()} km væk';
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
        title: const Text('Slutstilling'),
      ),
      body: ListView(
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
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
            ),
            child: const Text('Til forsiden'),
          ),
        ],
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
  const _Countdown({required this.deadline, this.prefix = ''});
  final DateTime deadline;
  final String prefix;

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
    if (widget.prefix.isNotEmpty) return Text('${widget.prefix}$left s');
    return _Chip(text: '⏱ $left s');
  }
}
