import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import '../insets.dart';
import '../invite.dart';
import '../quips.dart';
import '../version.dart';
import '../l10n.dart';

import 'package:app_links/app_links.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../areas.dart';
import '../auth.dart';
import '../badges.dart';
import '../chat.dart';
import '../config.dart';
import '../game_client.dart';
import '../mascot.dart';
import '../theme.dart';
import '../push.dart';
import '../me_live.dart';
import '../turns.dart';
import '../update_check.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../game_settings.dart';
import '../places.dart';
import '../scroll_hint.dart';
import '../gift.dart';
import 'chat_screen.dart';
import 'chats_screen.dart';
import 'email_login.dart';
import 'friends_board.dart';
import 'friends_screen.dart';
import 'profile_screen.dart';
import 'area_picker_screen.dart';
import 'game_screen.dart';

part 'new_game_screen.dart';
part 'place_picker_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  /// Spil på skift, man er med i – med seneste kendte status.
  List<(TurnRef, TurnState?)> _turns = [];
  final _name = TextEditingController();
  GameSettings _settings = GameSettings();
  bool _allGames = false;

  /// Profilen med venner og scoretavle (når man har en).
  Profile? _profile;

  /// Det, der venter: din tur og ulæste beskeder (de røde markeringer).
  Attention _attention = const Attention();
  StreamSubscription<Uri>? _links;

  /// En nyere version, der kan hentes (vises som en lille linje).
  UpdateInfo? _update;
  StreamSubscription<String>? _pushTaps;
  StreamSubscription<Map<String, dynamic>>? _pushes;
  StreamSubscription<Map<String, dynamic>>? _liveSub;
  Timer? _liveSoon;
  final Set<String> _liveCodes = {};
  var _liveAll = false;

  /// Åbn spillet med [code] (fra en notifikation). Står det ikke på listen
  /// endnu (en ny invitation), hentes listen først.
  Future<void> _openCode(String code) async {
    if (code.startsWith('chat:')) {
      final [key, name] = code
          .substring(5)
          .split('|')
          .followedBy([''])
          .take(2)
          .toList();
      final me = await ChatApi.myId();
      final others = key
          .split('-')
          .where((u) => u.isNotEmpty && u != me)
          .toList();
      if (others.isEmpty || !mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatScreen(
            withUids: others,
            title: name.isEmpty ? tr('Chat') : name,
          ),
        ),
      );
      return;
    }
    TurnRef? find() =>
        _turns.where((t) => t.$1.code == code.toUpperCase()).firstOrNull?.$1;
    var ref = find();
    if (ref == null) {
      await _loadTurns();
      ref = find();
    }
    if (ref != null && mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      await _openTurn(ref);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTurns().then((_) {
      // Blev appen åbnet fra en notifikation, går vi direkte til spillet.
      final code = Push.takeInitialCode();
      if (code != null) _openCode(code);
    });
    _checkUpdate();
    _pushTaps = Push.opened.listen(_openCode);
    _pushes = Push.received.listen((_) => _loadTurns());
    // Live: spil og beskeder opdateres med det samme, ikke først ved en notifikation.
    _liveSub = MeLive.instance.events.listen(_onLive);
    MeLive.instance.start();
    // Invitationslinks (plonkadonk.netdot.dk/k/KODE) åbner spillet direkte.
    _links = AppLinks().uriLinkStream.listen((uri) {
      // Login-linket fra mailen.
      final login = AuthApi.linkFromUri(uri);
      if (login != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _loginLink(login));
        return;
      }
      // QR-koden fra "Flyt til ny telefon", scannet med telefonens kamera.
      if (uri.scheme == 'plonkadonk' && uri.host == 'gendan') {
        final restore = ProfileScreen.codeFromScan(uri.toString());
        if (restore == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ProfileScreen(restoreCode: restore),
            ),
          );
          await _reloadName();
          _loadTurns();
        });
        return;
      }
      final code = Invite.codeFromUri(uri);
      if (code == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _join(preset: code);
      });
    }, onError: (_) {});
    GameSettings.load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
    SharedPreferences.getInstance().then((prefs) {
      setState(() => _name.text = prefs.getString('name') ?? '');
      // Første gang appen åbnes: spørg efter fornavnet (kun én gang).
      if (_name.text.isEmpty && prefs.getBool('asked_name') != true) {
        prefs.setBool('asked_name', true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _editName(welcome: true);
        });
      }
    });
  }

  @override
  void dispose() {
    _links?.cancel();
    _pushTaps?.cancel();
    _pushes?.cancel();
    _liveSub?.cancel();
    _liveSoon?.cancel();
    MeLive.instance.stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      MeLive.instance.wake();
      _loadTurns();
      _checkUpdate();
    } else if (state == AppLifecycleState.paused) {
      MeLive.instance.sleep();
    }
  }

  Future<void> _checkUpdate() async {
    final u = await UpdateCheck.check();
    if (mounted && u?.key != _update?.key) setState(() => _update = u);
  }

  Future<void> _getUpdate() async {
    final u = _update;
    if (u == null) return;
    await launchUrl(u.url, mode: LaunchMode.externalApplication);
  }

  Future<void> _dismissUpdate() async {
    final u = _update;
    if (u == null) return;
    setState(() => _update = null);
    await UpdateCheck.dismiss(u);
  }

  /// Åbnet fra login-mailen: log ind og gå tilbage til forsiden.
  Future<void> _loginLink((String, String) link) async {
    if (!mounted) return;
    try {
      final r = await AuthApi.verifyLink(link.$1, link.$2);
      if (!mounted) return;
      if (await finishLogin(context, r) && mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        await _reloadName();
        _loadTurns();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  /// "Har du spillet før?" fra velkomsten: log ind med e-mail.
  Future<void> _welcomeLogin() async {
    final r = await Navigator.of(context).push<LoginResult>(
      MaterialPageRoute(builder: (_) => const EmailLoginScreen()),
    );
    if (r == null || !mounted) return;
    await _reloadName();
    _loadTurns();
  }

  /// Easter egg: spørg efter navnet, hvis det mangler, og åbn så gaven.
  Future<void> _surprise() async {
    if (!await _ensureName()) return;
    if (mounted) await showGiftSurprise(context, name: _name.text.trim());
  }

  Future<bool> _ensureName() async {
    if (_name.text.trim().isEmpty) await _editName();
    return _name.text.trim().isNotEmpty && mounted;
  }

  Future<void> _reloadName() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('name');
    if (mounted && saved != null && saved != _name.text) {
      setState(() => _name.text = saved);
    }
  }

  Future<void> _openProfile() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
    await _reloadName();
    _loadTurns();
  }

  /// Vennelisten – en genvej til spil med venner.
  /// Alle samtaler samlet ét sted: et ikon med et rødt tal for ulæste.
  Widget _chatsButton() {
    final n = _attention.chats.length;
    return IconButton(
      tooltip: n == 0 ? tr('Samtaler') : tr('Samtaler – {n} ulæste', {'n': n}),
      onPressed: _openChats,
      icon: Badge(
        isLabelVisible: n > 0,
        backgroundColor: Kort.pin,
        label: Text('$n'),
        child: const Icon(Icons.chat_bubble_outline_rounded, color: Kort.ink),
      ),
    );
  }

  Future<void> _openChats() async {
    if (!await _ensureName() || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatsScreen(name: _name.text.trim()),
      ),
    );
    _loadTurns();
  }

  Future<void> _openFriends() async {
    if (!await _ensureName() || !mounted) return;
    final action = await Navigator.of(context).push<FriendsAction>(
      MaterialPageRoute(builder: (_) => FriendsScreen(name: _name.text.trim())),
    );
    await _reloadName();
    switch (action) {
      case PlayFriend(:final friend):
        await _newGame(friendId: friend.id);
      case InviteNew():
        await _newGame(settings: _settings.copyWith(who: 'friends'));
      case null:
        _loadTurns();
    }
  }

  Future<void> _useSettings(GameSettings s) async {
    setState(() => _settings = s);
    await s.save();
  }

  /// "Nyt spil": vælg hvem, hvor og hvor længe. [friendId] vælger en ven på
  /// forhånd (spil på skift).
  Future<void> _newGame({String? friendId, GameSettings? settings}) async {
    if (!await _ensureName() || !mounted) return;
    final res = await Navigator.of(context).push<NewGameChoice>(
      MaterialPageRoute(
        builder: (_) => NewGameScreen(
          settings: settings ?? _settings,
          name: _name.text.trim(),
          friendId: friendId,
        ),
      ),
    );
    if (res == null) return;
    await _useSettings(res.settings);
    if (res.turnBased) {
      await _createTurn(friends: res.friends, shareLink: res.shareLink);
      return;
    }
    final c = await _client();
    if (c == null || !mounted) return;
    _open(c);
    switch (res.mode) {
      case NewGameMode.solo:
        c.playSolo();
      case NewGameMode.friends:
        c.createAndJoin();
      case NewGameMode.random:
        c.findOpponents();
    }
  }

  Future<void> _loadTurns() async {
    // Spil, som venner har startet med en, hentes ind på listen.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') != null) {
      try {
        final p = await FriendsApi.profile(_name.text.trim());
        if (mounted) setState(() => _profile = p);
        await FriendsApi.syncGames(p);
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
    await _refreshAttention();
  }

  /// En hændelse fra live-forbindelsen. Flere tæt efter hinanden samles.
  void _onLive(Map<String, dynamic> e) {
    final type = e['type'];
    final code = e['code'];
    if (type == 'ready') {
      // Forbindelsen er (igen) oppe: noget kan være sket imens.
      _liveAll = true;
    } else if (type == 'turn' && code is String) {
      _liveCodes.add(code);
    } else if (type != 'chat' && type != 'badge') {
      return;
    }
    _liveSoon?.cancel();
    _liveSoon = Timer(const Duration(milliseconds: 60), _applyLive);
  }

  Future<void> _applyLive() async {
    if (!mounted) return;
    final all = _liveAll;
    final codes = {..._liveCodes};
    _liveAll = false;
    _liveCodes.clear();
    // Nye spil (fx en invitation) kræver hele listen.
    if (all || codes.any((c) => !_turns.any((t) => t.$1.code == c))) {
      await _loadTurns();
      return;
    }
    if (codes.isNotEmpty) {
      final updated = await Future.wait(
        _turns.where((t) => codes.contains(t.$1.code)).map((t) async {
          try {
            return (t.$1, await TurnApi.view(t.$1));
          } catch (_) {
            return t;
          }
        }),
      );
      if (!mounted) return;
      final list = [
        for (final t in _turns)
          updated.firstWhere((u) => u.$1.code == t.$1.code, orElse: () => t),
      ];
      int rank((TurnRef, TurnState?) t) {
        final s = t.$2;
        if (s == null) return 2;
        if (s.myTurn) return 0;
        return s.finished ? 3 : 1;
      }

      list.sort((a, b) => rank(a).compareTo(rank(b)));
      setState(() => _turns = list);
    }
    await _refreshAttention();
  }

  /// Røde markeringer og tallet på app-ikonet.
  Future<void> _refreshAttention() async {
    var threads = const <ChatThread>[];
    try {
      threads = await ChatApi.threads();
    } catch (_) {}
    final a = await Attention.of(_turns, _profile, threads);
    if (!mounted) return;
    setState(() => _attention = a);
    Attention.showOnIcon(a.count);
  }

  Future<void> _openTurn(TurnRef ref, {bool share = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TurnScreen(ref: ref, shareOnOpen: share),
      ),
    );
    _loadTurns();
  }

  /// Opret et spil på skift – med [friends] fra vennelisten, eller uden
  /// (så sender man en invitation fra spillet).
  Future<void> _createTurn({
    List<String> friends = const [],
    bool shareLink = false,
  }) async {
    if (!await _ensureName()) return;
    Map<String, String>? user;
    try {
      user = await FriendsApi.credentials(_name.text.trim());
    } catch (_) {}
    if (!mounted) return;
    // Venner kan kun inviteres med en profil. Uden forbindelse stopper vi her
    // i stedet for at få en uforståelig fejl fra serveren.
    if (user == null && friends.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Plonk kan ikke få fat i serveren. Tjek internettet og prøv igen.',
            ),
          ),
        ),
      );
      return;
    }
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
        region: _settings.region,
        areas: _settings.areas.map((a) => a.id).toList(),
        place: _settings.place?.toRequest(),
        rounds: _settings.rounds,
        user: user,
        friends: friends,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      // Nu giver det mening at spørge om notifikationer: "din tur" osv.
      await Push.askOnce();
      if (!mounted) return;
      // Skal der også inviteres nye, åbner spillet del-menuen, når det vises.
      await _openTurn(ref, share: shareLink);
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Future<GameClient?> _client() async {
    if (!await _ensureName()) return null;
    final name = _name.text.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name);
    final s = _settings;
    final client = GameClient(
      name: name,
      regionId: s.region,
      areaIds: s.areas.map((a) => a.id).toList(),
      place: s.place?.toRequest(),
      rounds: s.rounds,
      seconds: s.seconds,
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

  /// Svar fra navnedialogen, når man vil logge ind i stedet.
  static const _loginChoice = '\u0000login';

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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [LengthLimitingTextInputFormatter(20)],
              decoration: InputDecoration(hintText: tr('Fornavn')),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            // Ny telefon? Så kan man hente sin gamle profil med det samme.
            if (welcome) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => Navigator.pop(ctx, _loginChoice),
                icon: const Icon(Icons.login_rounded),
                label: Text(tr('Har du spillet før? Log ind med e-mail')),
              ),
            ],
          ],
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
    if (name == _loginChoice) {
      await _welcomeLogin();
      return;
    }
    if (name == null || name.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name.trim());
    setState(() => _name.text = name.trim());
    // Vennerne skal se det nye navn.
    if (prefs.getString('user_id') != null) {
      FriendsApi.profile(name.trim(), updateName: true).ignore();
    }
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
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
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
        await Push.askOnce();
        if (mounted) await _openTurn(ref);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
      return;
    }
    _open(c);
    c.joinRoom(code);
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    final newGame = FilledButton.icon(
      onPressed: () => _newGame(),
      icon: const Icon(Icons.add_rounded, size: 28),
      label: Text(tr('Nyt spil')),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
    );
    final haveCode = OutlinedButton.icon(
      onPressed: _join,
      icon: const Icon(Icons.pin_rounded),
      label: Text(tr('Jeg er inviteret')),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final empty = Text(
      tr(
        'Du ser et billede fra et sted i verden og gætter, hvor det er. Tryk Nyt spil for at spille alene eller med familien.',
      ),
      style: TextStyle(color: Kort.inkSoft, fontSize: 17, height: 1.35),
    );
    List<Widget> games(int max) {
      final shown = _allGames ? _turns.length : max;
      return [
        if (_update != null) ...[
          _UpdateNote(
            version: _update!.label,
            onGet: _getUpdate,
            onDismiss: _dismissUpdate,
          ),
          const SizedBox(height: 14),
        ],
        if (_turns.isNotEmpty) ...[
          _Heading(tr('Dine spil')),
          const SizedBox(height: 10),
          for (final (ref, st) in _turns.take(shown))
            _TurnTile(code: ref.code, state: st, onTap: () => _openTurn(ref)),
          if (_turns.length > shown)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _allGames = true),
                icon: const Icon(Icons.expand_more_rounded),
                label: Text(tr('Vis alle spil ({n})', {'n': _turns.length})),
              ),
            ),
          const SizedBox(height: 16),
        ] else ...[
          empty,
          const SizedBox(height: 22),
        ],
      ];
    }

    // Lille scoretavle, når man har venner.
    final board = _profile == null || _profile!.friends.isEmpty
        ? null
        : FriendsBoard(profile: _profile!, compact: true, onOpen: _openFriends);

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
                        child: _NameChip(
                          name: name,
                          onTap: name.isEmpty ? _editName : _openProfile,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _chatsButton(),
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
                    ],
                  ),
                );
                // Liggende telefon: lav skærm. Logoet til venstre, knapperne
                // øverst til højre (altid synlige) og spillene under dem.
                if (box.maxWidth >= 600 && box.maxHeight < 520) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _NameChip(
                                name: name,
                                onTap: name.isEmpty ? _editName : _openProfile,
                              ),
                              const Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _Wordmark(fontSize: 56, mascot: 96),
                                ),
                              ),
                              _Credit(onSecret: _surprise),
                              const SizedBox(height: 4),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: PillInset.of(context),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    _chatsButton(),
                                    TextButton.icon(
                                      onPressed: _openFriends,
                                      icon: const Icon(
                                        Icons.people_alt_rounded,
                                      ),
                                      label: Text(tr('Venner')),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                      ),
                                    ),
                                  ],
                                ),
                                newGame,
                                const SizedBox(height: 8),
                                haveCode,
                                const SizedBox(height: 12),
                                Expanded(
                                  child: ScrollHint(
                                    builder: (sc) => ListView(
                                      controller: sc,
                                      padding: const EdgeInsets.only(
                                        bottom: 48,
                                      ),
                                      children: [...games(20), ?board],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                // Bred skærm (fx iPhone Duo udfoldet): Plonk og navnet til
                // venstre, spil og knapper på "kortbordet" til højre.
                if (box.maxWidth >= 720 && box.maxHeight >= 520) {
                  return _WideHome(
                    credit: _Credit(onSecret: _surprise),
                    topRow: topRow,
                    hero: [
                      const _Wordmark(fontSize: 92, mascot: 160),
                      const SizedBox(height: 8),
                      Text(
                        tr('Hvor i verden står du?'),
                        style: TextStyle(
                          fontSize: 22,
                          color: Kort.inkSoft,
                          height: 1.3,
                        ),
                      ),
                    ],
                    actions: [newGame, const SizedBox(height: 10), haveCode],
                    panel: [
                      ...games(8),
                      if (board != null) ...[const SizedBox(height: 8), board],
                    ],
                  );
                }
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      children: [
                        topRow,
                        const SizedBox(height: 4),
                        Padding(
                          padding: EdgeInsets.only(
                            right: PillInset.of(context),
                          ),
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
                        const SizedBox(height: 28),
                        ...games(5),
                        newGame,
                        const SizedBox(height: 10),
                        haveCode,
                        if (board != null) ...[
                          const SizedBox(height: 24),
                          board,
                        ],
                        const SizedBox(height: 36),
                        Center(child: _Credit(onSecret: _surprise)),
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

/// Opstillingen til brede skærme (fx iPhone Duo udfoldet): Plonk og de to
/// knapper til venstre, dine spil og scoretavlen til højre. Intet skaleres
/// ned – er der meget, scroller højre side.
class _WideHome extends StatelessWidget {
  const _WideHome({
    required this.topRow,
    required this.hero,
    required this.actions,
    required this.panel,
    required this.credit,
  });
  final Widget credit;
  final Widget topRow;
  final List<Widget> hero;
  final List<Widget> actions;
  final List<Widget> panel;

  @override
  Widget build(BuildContext context) {
    final pill = PillInset.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 12, 0, 0),
          child: Column(
            children: [
              Padding(padding: const EdgeInsets.only(right: 32), child: topRow),
              const SizedBox(height: 4),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Venstre: navnet og det, man oftest trykker på.
                    SizedBox(
                      width: 330,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: 330,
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
                          ...actions,
                          const SizedBox(height: 18),
                          Align(alignment: Alignment.centerLeft, child: credit),
                          const SizedBox(height: 10),
                        ],
                      ),
                    ),
                    const SizedBox(width: 36),
                    // Højre: spillene og scoretavlen i fuld størrelse.
                    Expanded(
                      child: Padding(
                        // Ur-pillen: hverken spil eller "Mere" må gemme sig bag den.
                        padding: EdgeInsets.only(right: pill),
                        // Rullebjælken skal ikke også holde afstand til pillen.
                        child: MediaQuery.removePadding(
                          context: context,
                          removeRight: true,
                          child: ScrollHint(
                            builder: (sc) => ListView(
                              controller: sc,
                              padding: const EdgeInsets.fromLTRB(0, 12, 32, 32),
                              children: [
                                Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 620,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: panel,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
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

/// Kan teksterne stå i [width] med telefonens tekststørrelse – uden at et ord
/// deles ([whole]: uden at teksten brydes overhovedet)?
bool wordsFit(
  BuildContext context,
  Iterable<String> texts,
  TextStyle style,
  double width, {
  bool whole = false,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  for (final t in texts) {
    for (final part in whole ? [t] : t.split(' ')) {
      final p = TextPainter(
        text: TextSpan(text: part, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      if (w > width) return false;
    }
  }
  return true;
}

/// Diskret linje om en ny version: tekst, "Hent" og et kryds.
class _UpdateNote extends StatelessWidget {
  const _UpdateNote({
    required this.version,
    required this.onGet,
    required this.onDismiss,
  });
  final String version;
  final VoidCallback onGet;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.only(left: 14),
        decoration: BoxDecoration(
          color: Kort.land.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.system_update_rounded,
              size: 20,
              color: Kort.inkSoft,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('Version {v} er klar.', {'v': version}),
                style: const TextStyle(
                  color: Kort.ink,
                  fontSize: 16,
                  height: 1.3,
                ),
              ),
            ),
            TextButton(
              onPressed: onGet,
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              child: Text(tr('Hent')),
            ),
            IconButton(
              onPressed: onDismiss,
              tooltip: tr('Skjul'),
              icon: const Icon(Icons.close_rounded, size: 20),
              color: Kort.inkSoft,
            ),
          ],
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
                      // På en smal skærm er der kun plads til navnet.
                      : MediaQuery.sizeOf(context).width < 500
                      ? name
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
    this.hint,
  });

  final String title;
  final String? subtitle;

  static const titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 19,
    fontWeight: FontWeight.w700,
  );

  /// Til skærmlæsere: hvad et tryk gør, når det ikke er oplagt.
  final String? hint;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Kort.paper : Kort.ink;
    return Semantics(
      button: true,
      selected: selected,
      hint: hint,
      child: AnimatedContainer(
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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle.copyWith(color: fg),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: selected ? Kort.land : Kort.inkSoft,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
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
    // Stor tekst: valgene får hver sin knap og må bryde over flere linjer,
    // i stedet for at ord bliver delt midt over.
    if (MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in values)
            Semantics(
              button: true,
              selected: v == selected,
              inMutuallyExclusiveGroup: true,
              child: Material(
                color: v == selected
                    ? Kort.ink
                    : Colors.white.withValues(alpha: 0.7),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: Kort.ink.withValues(alpha: 0.2),
                    width: 1.5,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelected(v),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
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
        ],
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Kort.ink.withValues(alpha: 0.15), width: 1.5),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      constraints: const BoxConstraints(minHeight: 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Text(
                        label(v),
                        textAlign: TextAlign.center,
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
          ],
        ),
      ),
    );
  }
}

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
                style: TextStyle(fontSize: 12, color: Kort.inkSoft),
                text: tr('Lavet med ❤️ i Dyssegård'),
              ),
            ),
            Text(
              tr('Version {v}', {'v': appVersionLabel}),
              style: TextStyle(fontSize: 12, color: Kort.inkSoft),
            ),
          ],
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
                // Din tur: en rød prik med lys kant på ikonet, som på app-ikonet.
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      mine
                          ? Icons.play_circle_fill_rounded
                          : Icons.hourglass_top_rounded,
                      color: mine ? Kort.pin : Kort.inkSoft,
                      size: 30,
                    ),
                    if (mine)
                      Positioned(
                        right: -4,
                        top: -4,
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: Kort.pin,
                            shape: BoxShape.circle,
                            border: Border.all(color: Kort.paper, width: 2.5),
                          ),
                        ),
                      ),
                  ],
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
      title: Text(tr('Jeg er inviteret')),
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
