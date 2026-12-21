import 'dart:async';
import 'dart:math' as math;

import '../insets.dart';
import '../invite.dart';
import '../quips.dart';
import '../version.dart';
import '../l10n.dart';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../areas.dart';
import '../config.dart';
import '../game_client.dart';
import '../mascot.dart';
import '../theme.dart';
import '../turns.dart';
import '../friends.dart';
import '../gift.dart';
import 'friends_screen.dart';
import 'area_picker_screen.dart';
import 'game_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  /// Spil på skift, man er med i – med seneste kendte status.
  List<(TurnRef, TurnState?)> _turns = [];
  final _name = TextEditingController();
  String _region = 'dk';
  List<Area> _areas = [];
  int _rounds = 5;
  int _seconds = 90; // 0 = ingen tidsgrænse

  @override
  void dispose() {
    _links?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadTurns();
  }

  /// Easter egg: spørg efter navnet, hvis det mangler, og åbn så gaven.
  Future<void> _surprise() async {
    if (_name.text.trim().isEmpty) {
      await _editName();
      if (_name.text.trim().isEmpty || !mounted) return;
    }
    await showGiftSurprise(context, name: _name.text.trim());
  }

  Future<void> _openFriends() async {
    if (_name.text.trim().isEmpty) {
      await _editName();
      if (_name.text.trim().isEmpty || !mounted) return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => FriendsScreen(name: _name.text.trim())),
    );
    // En gendannet profil kan have et andet navn.
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('name');
    if (mounted && saved != null && saved != _name.text) {
      setState(() => _name.text = saved);
    }
    _loadTurns();
  }

  Future<void> _loadTurns() async {
    // Spil, som venner har startet med en, hentes ind på listen.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') != null) {
      try {
        await FriendsApi.syncGames(await FriendsApi.profile(_name.text.trim()));
      } catch (_) {}
    }
    final refs = await TurnStore.all();
    final states = await Future.wait(
      refs.map((r) async {
        try {
          return await TurnApi.view(r);
        } on TurnException catch (e) {
          // Spillet er udløbet på serveren – så fjerner vi det fra listen.
          if (e.message == tr('Spillet findes ikke længere.')) {
            await TurnStore.remove(r.code);
          }
          return null;
        } catch (_) {
          return null;
        }
      }),
    );
    final list = <(TurnRef, TurnState?)>[];
    final all = await TurnStore.all();
    for (var i = 0; i < refs.length; i++) {
      if (all.any((r) => r.code == refs[i].code)) {
        list.add((refs[i], states[i]));
      }
    }
    // Din tur øverst, færdige spil nederst.
    int rank((TurnRef, TurnState?) t) {
      final s = t.$2;
      if (s == null) return 2;
      if (s.myTurn) return 0;
      return s.finished ? 3 : 1;
    }

    list.sort((a, b) => rank(a).compareTo(rank(b)));
    if (mounted) setState(() => _turns = list);
  }

  Future<void> _openTurn(TurnRef ref) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => TurnScreen(ref: ref)));
    _loadTurns();
  }

  /// Opret et spil på skift og åbn det.
  Future<void> _createTurn() async {
    final c = await _client();
    if (c == null || !mounted) return;
    c.dispose();

    // Har man venner, vælger man dem her. Ellers bliver det et spil med kode.
    var friends = <String>[];
    Map<String, String>? user;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') != null) {
      try {
        final p = await FriendsApi.profile(_name.text.trim());
        if (p.friends.isNotEmpty && mounted) {
          final picked = await showModalBottomSheet<List<String>>(
            context: context,
            backgroundColor: Kort.paper,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (_) => _FriendPicker(friends: p.friends),
          );
          if (picked == null) return;
          friends = picked;
        }
      } catch (_) {}
    }
    try {
      user = await FriendsApi.credentials(_name.text.trim());
    } catch (_) {}
    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BouncingMascot(size: 90),
            SizedBox(height: 12),
            LoadingQuips(),
          ],
        ),
      ),
    );
    try {
      final ref = await TurnApi.create(
        name: _name.text.trim(),
        region: _region,
        areas: _areas.map((a) => a.id).toList(),
        rounds: _rounds,
        user: user,
        friends: friends,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await _openTurn(ref);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Vælg mellem at spille samtidig og på skift.
  Future<void> _invite() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Kort.paper,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Hvordan vil I spille?'),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Kort.ink,
                ),
              ),
              const SizedBox(height: 14),
              _ChoiceCard(
                icon: Icons.swap_horiz_rounded,
                title: tr('På skift'),
                text: tr(
                  tr(
                    'Du gætter først, så er det din vens tur på samme sted. I spiller, når det passer jer.',
                  ),
                ),
                onTap: () => Navigator.pop(ctx, 'turn'),
              ),
              const SizedBox(height: 10),
              _ChoiceCard(
                icon: Icons.bolt_rounded,
                title: tr('Samtidig'),
                text: tr(
                  'I spiller lige nu, alle på én gang – med ur på. Når alle har gættet, ser I, hvem der kom tættest.',
                ),
                onTap: () => Navigator.pop(ctx, 'live'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == 'turn') await _createTurn();
    if (choice == 'live') await _friends();
  }

  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTurns();
    // Invitationslinks (plonkadonk.netdot.dk/k/KODE) åbner spillet direkte.
    _links = AppLinks().uriLinkStream.listen((uri) {
      final code = Invite.codeFromUri(uri);
      if (code == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _join(preset: code);
      });
    }, onError: (_) {});
    AreaSelection.read().then((a) {
      if (mounted) setState(() => _areas = a);
    });
    SharedPreferences.getInstance().then((prefs) {
      setState(() {
        _name.text = prefs.getString('name') ?? '';
        _region = prefs.getString('region') ?? 'dk';
        _rounds = prefs.getInt('rounds') ?? 5;
        _seconds = prefs.getInt('seconds') ?? 90;
      });
      // Første gang appen åbnes: spørg efter fornavnet (kun én gang).
      if (_name.text.isEmpty && prefs.getBool('asked_name') != true) {
        prefs.setBool('asked_name', true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _editName(welcome: true);
        });
      }
    });
  }

  Future<GameClient?> _client() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      await _editName();
      if (_name.text.trim().isEmpty) return null;
      return _client();
    }
    if (_region == 'custom' && _areas.isEmpty) {
      await _pickAreas();
      if (_areas.isEmpty) return null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name);
    await prefs.setString('region', _region);
    await prefs.setInt('rounds', _rounds);
    await prefs.setInt('seconds', _seconds);
    final client = GameClient(
      name: name,
      regionId: _region,
      areaIds: _areas.map((a) => a.id).toList(),
      rounds: _rounds,
      seconds: _seconds,
    );
    // Spiller man med kode, bliver man venner med de andre.
    try {
      client.user = await FriendsApi.credentials(name);
    } catch (_) {}
    return client;
  }

  void _open(GameClient client) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => GameScreen(client: client)));
  }

  Future<void> _solo() async {
    final c = await _client();
    if (c == null) return;
    _open(c);
    c.playSolo();
  }

  Future<void> _friends() async {
    final c = await _client();
    if (c == null) return;
    _open(c);
    c.createAndJoin();
  }

  Future<void> _editName({bool welcome = false}) async {
    final ctrl = TextEditingController(text: _name.text);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Kort.paper,
        icon: welcome ? const Mascot(size: 96) : null,
        title: Text(
          welcome
              ? tr('Hej! Hvad er dit fornavn?')
              : tr('Hvad er dit fornavn?'),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
          decoration: InputDecoration(hintText: tr('Fornavn')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(welcome ? tr('Senere') : tr('Annullér')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Gem')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name.trim());
    setState(() => _name.text = name.trim());
    // Vennerne skal se det nye navn.
    if (prefs.getString('user_id') != null) {
      FriendsApi.profile(name.trim(), updateName: true).ignore();
    }
  }

  Future<void> _pickAreas() async {
    final picked = await Navigator.of(context).push<List<Area>>(
      MaterialPageRoute(builder: (_) => AreaPickerScreen(initial: _areas)),
    );
    if (picked == null) return;
    await AreaSelection.write(picked);
    setState(() {
      _areas = picked;
      if (picked.isNotEmpty) _region = 'custom';
    });
  }

  Future<void> _random() async {
    if (_region == 'custom') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              tr(
                'Tilfældige modspillere findes kun i Danmark, Storbyer, Europa og Verden. Opret et spil med venner for at spille i dine egne områder.',
              ),
            ),
          ),
        ),
      );
      return;
    }
    final c = await _client();
    if (c == null) return;
    _open(c);
    c.findOpponents();
  }

  /// Deltag med en kode. [preset] er en kode fra et invitationslink.
  Future<void> _join({String? preset}) async {
    final c = await _client();
    if (c == null || !mounted) return;
    final code =
        preset ??
        await showDialog<String>(
          context: context,
          builder: (ctx) => const CodeDialog(),
        );
    if (code == null || code.trim().length < 4) {
      c.dispose();
      return;
    }
    // Én slags kode: serveren ved, om det er et spil på skift eller et
    // samtidigt spil. (Ældre samtidige spil havde fem tegn.)
    var kind = 'room';
    if (code.trim().length == 6) {
      final known = (await TurnStore.all()).any(
        (r) => r.code == code.trim().toUpperCase(),
      );
      try {
        kind = known ? 'turn' : await TurnApi.kindOf(code.trim());
      } catch (e) {
        c.dispose();
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
        return;
      }
    }
    if (kind == 'turn') {
      c.dispose();
      final existing = (await TurnStore.all())
          .where((r) => r.code == code.trim().toUpperCase())
          .firstOrNull;
      try {
        final ref =
            existing ??
            await TurnApi.join(code.trim(), _name.text.trim(), user: c.user);
        if (mounted) await _openTurn(ref);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    _open(c);
    c.joinRoom(code);
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return Scaffold(
      body: Stack(
        children: [
          // Højdekurverne øverst – sidens ene markante element.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 360,
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.transparent],
                stops: [0.55, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: CustomPaint(painter: ContourPainter()),
            ),
          ),
          if (Mascot.isChristmas)
            const Positioned.fill(
              child: Snowfall(color: Color(0x5590A4B8), count: 40),
            ),
          // Højre kant styres selv: toplinjen og Plonk holder afstand til
          // ur-pillen, resten må fylde hele bredden.
          SafeArea(
            right: PillInset.of(context) == 0,
            child: LayoutBuilder(
              builder: (context, box) {
                final topRow = Padding(
                  padding: EdgeInsets.only(right: PillInset.of(context)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: _NameChip(name: name, onTap: _editName),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: _openFriends,
                        icon: const Icon(Icons.people_alt_rounded),
                        label: Text(tr('Venner')),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                      ),
                    ],
                  ),
                );
                final customCard = _RegionCard(
                  title: _areas.isEmpty
                      ? tr('Egne områder')
                      : AreaSelection.summary(_areas),
                  subtitle: _areas.isEmpty
                      ? tr('Vælg kommuner eller postnumre')
                      : _areas.length == 1
                      ? tr('Tryk igen for at ændre')
                      : _areas.map((a) => a.name).join(', '),
                  selected: _region == 'custom',
                  trailing: const PinIcon(size: 30),
                  onTap: () {
                    if (_region == 'custom' || _areas.isEmpty) {
                      _pickAreas();
                    } else {
                      setState(() => _region = 'custom');
                    }
                  },
                );
                final roundsPicker = _Segmented<int>(
                  values: const [3, 5, 10],
                  selected: _rounds,
                  label: (v) => '$v',
                  onSelected: (v) => setState(() => _rounds = v),
                );
                final timePicker = _Segmented<int>(
                  values: const [0, 30, 60, 90, 120],
                  selected: _seconds,
                  label: (v) => v == 0 ? tr('Fri') : '$v s',
                  onSelected: (v) => setState(() => _seconds = v),
                );
                final soloButton = FilledButton.icon(
                  onPressed: _solo,
                  icon: const Icon(Icons.play_arrow_rounded, size: 28),
                  label: Text(tr('Spil alene')),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                  ),
                );
                final modeRow = Row(
                  children: [
                    Expanded(
                      child: _ModeTile(
                        icon: Icons.group_add_rounded,
                        label: tr('Spil med venner'),
                        onTap: _invite,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ModeTile(
                        icon: Icons.pin_rounded,
                        label: tr('Har en kode'),
                        onTap: _join,
                      ),
                    ),
                  ],
                );
                final randomButton = TextButton.icon(
                  onPressed: _random,
                  icon: const Icon(Icons.public_rounded),
                  label: Text(tr('Find tilfældige modspillere')),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                );
                final left = <Widget>[
                  const SizedBox(height: 4),
                  Padding(
                    padding: EdgeInsets.only(right: PillInset.of(context)),
                    child: const _Wordmark(),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Hvor i verden står du?'),
                    style: TextStyle(
                      fontSize: 19,
                      color: Kort.inkSoft,
                      height: 1.3,
                    ),
                  ),
                  if (_turns.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _Heading(tr('Dine spil på skift')),
                    const SizedBox(height: 10),
                    for (final (ref, st) in _turns)
                      _TurnTile(
                        code: ref.code,
                        state: st,
                        onTap: () => _openTurn(ref),
                      ),
                  ],
                  const SizedBox(height: 28),
                  _Heading(tr('Hvor vil du hen?')),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, c) {
                      final w = (c.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final r in regions)
                            SizedBox(
                              width: w,
                              child: _RegionCard(
                                title: r.label,
                                selected: r.id == _region,
                                onTap: () => setState(() => _region = r.id),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  customCard,
                ];
                final right = <Widget>[
                  _Heading(tr('Runder')),
                  const SizedBox(height: 10),
                  roundsPicker,
                  const SizedBox(height: 18),
                  _Heading(tr('Tid pr. runde')),
                  const SizedBox(height: 10),
                  timePicker,
                  const SizedBox(height: 28),
                  soloButton,
                  const SizedBox(height: 12),
                  modeRow,
                  const SizedBox(height: 8),
                  randomButton,
                  Text(
                    tr('Tilfældige spil kører altid 5 runder med 90 sekunder.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Kort.inkSoft),
                  ),
                  const SizedBox(height: 40),
                  Center(child: _Credit(onSecret: _surprise)),
                ];
                // Bred skærm (fx iPhone Duo udfoldet): Plonk og navnet til venstre,
                // alle valg samlet på et "kortbord" til højre.
                if (box.maxWidth >= 720 && box.maxHeight >= 520) {
                  return _WideHome(
                    credit: _Credit(onSecret: _surprise),
                    topRow: topRow,
                    hero: [
                      const _Wordmark(fontSize: 104, mascot: 190),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr('Hvor i verden står du?'),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 24,
                            color: Kort.inkSoft,
                            height: 1.3,
                          ),
                        ),
                      ),
                      if (_turns.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        _Heading(tr('Dine spil på skift')),
                        const SizedBox(height: 10),
                        for (final (ref, st) in _turns.take(3))
                          _TurnTile(
                            code: ref.code,
                            state: st,
                            onTap: () => _openTurn(ref),
                          ),
                      ],
                    ],
                    panel: [
                      _Heading(tr('Hvor vil du hen?')),
                      const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (k, r) in regions.take(3).indexed) ...[
                              if (k > 0) const SizedBox(width: 10),
                              Expanded(
                                child: _RegionCard(
                                  title: r.label,
                                  selected: r.id == _region,
                                  onTap: () => setState(() => _region = r.id),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final r in regions.skip(3)) ...[
                              Expanded(
                                child: _RegionCard(
                                  title: r.label,
                                  selected: r.id == _region,
                                  onTap: () => setState(() => _region = r.id),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(flex: 2, child: customCard),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Heading(tr('Runder')),
                                const SizedBox(height: 10),
                                roundsPicker,
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Heading(tr('Tid pr. runde')),
                                const SizedBox(height: 10),
                                timePicker,
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      soloButton,
                      const SizedBox(height: 12),
                      modeRow,
                      const SizedBox(height: 4),
                      randomButton,
                    ],
                  );
                }
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      children: [
                        topRow,
                        ...left,
                        const SizedBox(height: 24),
                        ...right,
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark({this.fontSize = 68, this.mascot = 118});
  final double fontSize;
  final double mascot;

  @override
  Widget build(BuildContext context) {
    // Plonk står og hopper oven på det sidste "k" – også når navnet skaleres ned.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(right: fontSize * 0.05),
                child: Transform.translate(
                  offset: Offset(0, mascot * 0.12),
                  child: Mascot(size: mascot),
                ),
              ),
            ),
            Text(
              'Plonkadonk',
              style: TextStyle(
                fontSize: fontSize,
                height: 0.95,
                fontWeight: FontWeight.w800,
                letterSpacing: -fontSize * 0.037,
                color: Kort.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opstillingen til brede skærme.
class _WideHome extends StatelessWidget {
  const _WideHome({
    required this.topRow,
    required this.hero,
    required this.panel,
    required this.credit,
  });
  final Widget credit;
  final Widget topRow;
  final List<Widget> hero;
  final List<Widget> panel;

  @override
  Widget build(BuildContext context) {
    final pill = PillInset.of(context);
    // Alt skal kunne ses uden at scrolle: bliver indholdet for højt (fx med
    // stor skrift), skaleres det ned, så det passer.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 12, 32, 8),
          child: Column(
            children: [
              topRow,
              const SizedBox(height: 8),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: pill),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, c) => Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: SizedBox(
                                      width: c.maxWidth - 32,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: hero,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            credit,
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 6,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: LayoutBuilder(
                            builder: (context, c) => Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  // Panelet tegnes mindst 560 bredt og skaleres
                                  // ned som helhed, så tekster aldrig klippes.
                                  width: math.max(c.maxWidth - 8, 560),
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      24,
                                      20,
                                      24,
                                      10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.72,
                                      ),
                                      borderRadius: BorderRadius.circular(26),
                                      border: Border.all(
                                        color: Kort.ink,
                                        width: 2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Kort.ink.withValues(
                                            alpha: 0.10,
                                          ),
                                          offset: const Offset(6, 8),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: panel,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Kort.ink,
      ),
    );
  }
}

class _NameChip extends StatelessWidget {
  const _NameChip({required this.name, required this.onTap});
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final empty = name.isEmpty;
    return Material(
      color: empty ? Kort.pin : Colors.white.withValues(alpha: 0.75),
      shape: StadiumBorder(
        side: BorderSide(color: Kort.ink.withValues(alpha: empty ? 0 : 0.15)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: empty ? Colors.white : Kort.ink,
                child: empty
                    ? const Icon(
                        Icons.person_rounded,
                        size: 18,
                        color: Kort.pin,
                      )
                    : Text(
                        name.characters.first.toUpperCase(),
                        style: const TextStyle(
                          color: Kort.paper,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  empty
                      ? tr('Skriv dit navn')
                      : tr('Hej, {name}', {'name': name}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: empty ? Colors.white : Kort.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RegionCard extends StatelessWidget {
  const _RegionCard({
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Kort.paper : Kort.ink;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: selected ? Kort.ink : Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? Kort.ink : Kort.ink.withValues(alpha: 0.15),
          width: 1.5,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              subtitle == null ? 20 : 14,
              14,
              subtitle == null ? 20 : 14,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: selected ? Kort.land : Kort.inkSoft,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Segmenteret valg med blæk-udfyldt markering (antal runder, tid pr. runde).
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Kort.ink.withValues(alpha: 0.15), width: 1.5),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelected(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: v == selected ? Kort.ink : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label(v),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: v == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: v == selected ? Kort.paper : Kort.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ikon over tekst, så etiketterne aldrig bliver skåret af – heller ikke med stor tekst.
class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Kort.ink, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, color: Kort.ink, size: 26),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Kort.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Lavet med ❤️ i Dyssegård" – diskret i bunden. Tryk 7 gange for en overraskelse.
class _Credit extends StatefulWidget {
  const _Credit({required this.onSecret});

  /// Kaldes efter 7 tryk.
  final VoidCallback onSecret;

  @override
  State<_Credit> createState() => _CreditState();
}

class _CreditState extends State<_Credit> {
  int _taps = 0;
  DateTime _last = DateTime(2000);

  void _tap() {
    final now = DateTime.now();
    // Trykkene skal komme nogenlunde i træk.
    _taps = now.difference(_last) < const Duration(milliseconds: 900)
        ? _taps + 1
        : 1;
    _last = now;
    if (_taps >= 4 && _taps < 7) HapticFeedback.selectionClick();
    if (_taps >= 7) {
      _taps = 0;
      widget.onSecret();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  color: Kort.inkSoft.withValues(alpha: 0.55),
                ),
                text: tr('Lavet med ❤️ i Dyssegård'),
              ),
            ),
            Text(
              tr('Version {v}', {'v': appVersion}),
              style: TextStyle(
                fontSize: 10,
                color: Kort.inkSoft.withValues(alpha: 0.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Kort.ink, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: Kort.pin, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Kort.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(text, style: const TextStyle(color: Kort.inkSoft)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TurnTile extends StatelessWidget {
  const _TurnTile({
    required this.code,
    required this.state,
    required this.onTap,
  });
  final String code;
  final TurnState? state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final mine = s?.myTurn ?? false;
    final others = s == null
        ? ''
        : s.players.where((p) => p.id != s.me).map((p) => p.name).join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: mine ? Kort.ink : Colors.white.withValues(alpha: 0.75),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Kort.ink, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  mine
                      ? Icons.play_circle_fill_rounded
                      : Icons.hourglass_top_rounded,
                  color: mine ? Kort.pin : Kort.inkSoft,
                  size: 30,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s == null
                            ? tr('Spil {code}', {'code': code})
                            : others.isEmpty
                            ? '${s.regionName} · $code'
                            : tr('Mod {names} · {region}', {
                                'names': others,
                                'region': s.regionName,
                              }),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: mine ? Kort.paper : Kort.ink,
                        ),
                      ),
                      Text(
                        s?.status ?? tr('Kunne ikke hente status'),
                        style: TextStyle(
                          color: mine ? Kort.paper : Kort.inkSoft,
                        ),
                      ),
                      if (s?.daysLeft case final d?)
                        Text(
                          d <= 1
                              ? tr('Slettes i morgen, hvis ingen spiller')
                              : tr('Slettes om {n} dage, hvis ingen spiller', {
                                  'n': d,
                                }),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: mine ? Kort.paper : Kort.pin,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: mine ? Kort.paper : Kort.inkSoft,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vælg hvilke venner, der skal med i et spil på skift.
class _FriendPicker extends StatefulWidget {
  const _FriendPicker({required this.friends});
  final List<Friend> friends;

  @override
  State<_FriendPicker> createState() => _FriendPickerState();
}

class _FriendPickerState extends State<_FriendPicker> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Hvem skal med?'),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Kort.ink,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in widget.friends)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _picked.contains(f.id),
                        onChanged: (v) => setState(
                          () => v == true
                              ? _picked.add(f.id)
                              : _picked.remove(f.id),
                        ),
                        title: Text(
                          f.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Kort.ink,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _picked.isEmpty
                    ? null
                    : () => Navigator.pop(context, _picked.toList()),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                child: Text(
                  _picked.isEmpty
                      ? tr('Vælg mindst én ven')
                      : _picked.length == 1
                      ? tr('Start spil med {name}', {
                          'name': widget.friends
                              .firstWhere((f) => _picked.contains(f.id))
                              .name,
                        })
                      : tr('Start spil med {n} venner', {'n': _picked.length}),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, <String>[]),
                child: Text(tr('Start med en kode i stedet')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kodefeltet: seks felter, ét tegn i hver. Sender koden, når den er tastet.
class CodeDialog extends StatefulWidget {
  const CodeDialog({super.key});

  @override
  State<CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<CodeDialog> {
  static const _len = 6;
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  bool _prefilled = false;

  @override
  void initState() {
    super.initState();
    _fromClipboard();
    _ctrl.addListener(() {
      setState(() {});
      if (_prefilled) {
        _prefilled = false;
        return;
      }
      if (_ctrl.text.length == _len) {
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted) Navigator.pop(context, _ctrl.text);
        });
      }
    });
  }

  /// Har man kopieret en invitation (fx fra hjemmesiden), står koden klar.
  Future<void> _fromClipboard() async {
    try {
      if (!await Clipboard.hasStrings()) return;
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final code = Invite.codeFromText(data?.text);
      if (code == null || !mounted || _ctrl.text.isNotEmpty) return;
      _prefilled = true;
      _ctrl.value = TextEditingValue(
        text: code,
        selection: TextSelection.collapsed(offset: code.length),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _ctrl.text.toUpperCase();
    return AlertDialog(
      title: Text(tr('Deltag med kode')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tr('Skriv koden, du har fået af den, der startede spillet.'),
            style: TextStyle(color: Kort.inkSoft),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => _focus.requestFocus(),
            child: Stack(
              children: [
                // Det rigtige tekstfelt er usynligt – felterne nedenfor viser koden.
                Opacity(
                  opacity: 0,
                  child: SizedBox(
                    height: 56,
                    child: TextField(
                      controller: _ctrl,
                      focusNode: _focus,
                      autofocus: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textCapitalization: TextCapitalization.characters,
                      showCursor: false,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[A-Za-z0-9]'),
                        ),
                        LengthLimitingTextInputFormatter(_len),
                      ],
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _len; i++)
                      Container(
                        width: 38,
                        height: 52,
                        margin: EdgeInsets.only(right: i == _len - 1 ? 0 : 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: i == text.length && _focus.hasFocus
                                ? Kort.pin
                                : Kort.ink,
                            width: i == text.length && _focus.hasFocus
                                ? 2.5
                                : 1.5,
                          ),
                        ),
                        child: Text(
                          i < text.length ? text[i] : '',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Kort.ink,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Annullér')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _ctrl.text.length >= 5
                    ? () => Navigator.pop(context, _ctrl.text)
                    : null,
                child: Text(tr('Deltag')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
