part of 'game_screen.dart';

// ---------------------------------------------------------------- spil på skift

/// Oversigten over ét spil på skift: hvis tur det er, stillingen og runderne.
class TurnScreen extends StatefulWidget {
  const TurnScreen({super.key, required this.ref, this.shareOnOpen = false});
  final TurnRef ref;

  /// Åbn del-menuen med invitationen, så snart spillet er vist.
  final bool shareOnOpen;

  @override
  State<TurnScreen> createState() => _TurnScreenState();
}

class _TurnScreenState extends State<TurnScreen> with WidgetsBindingObserver {
  TurnState? _state;
  String? _error;
  bool _busy = false;
  Timer? _poll;

  /// Den nyeste reaktion, vi har vist (null: ikke hentet endnu).
  int? _seenReaction;

  /// Chatten med vennerne: hvor langt man har læst, ens egen vennekode, og om
  /// chatten er åben (så får man ingen besked nederst om nye beskeder).
  int _chatRead = 0;
  int? _seenChat;
  bool _chatOpen = false;
  String? _myUid;
  Set<String> _blocked = {};
  bool _chatReadLoaded = false;

  String? _chatKeyOf(TurnState s) {
    final w = s.chatWith;
    if (w == null || w.isEmpty || _myUid == null) return null;
    return chatKey([...w, _myUid!]);
  }

  String _chatTitle(TurnState s) => trJoin(
    s.players
        .where((p) => p.uid != null && p.uid != _myUid)
        .map((p) => p.name)
        .toList(),
  );

  Future<void> _openChat() async {
    final s = _state;
    final w = s?.chatWith;
    if (s == null || w == null || w.isEmpty) return;
    _chatOpen = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          withUids: w,
          title: _chatTitle(s),
          game: widget.ref,
          initial: s.chat,
        ),
      ),
    );
    _chatOpen = false;
    await _refreshChatRead();
    _load();
  }

  Future<void> _refreshChatRead() async {
    final s = _state;
    if (s != null && _myUid != null) _chatReadLoaded = true;
    final key = s == null ? null : _chatKeyOf(s);
    final read = key == null ? 0 : await ChatRead.lastRead(key);
    final blocked = await FriendsApi.blocked();
    if (mounted) {
      setState(() {
        _chatRead = read;
        _blocked = blocked;
      });
    }
  }

  /// Nye chatbeskeder fra de andre vises kort nederst (når chatten er lukket).
  void _showNewChat(TurnState s) {
    final seen = _seenChat;
    _seenChat = s.chat.isEmpty ? 0 : s.chat.last.id;
    if (seen == null || _chatOpen) return;
    final fresh = s.chat
        .where((m) => m.id > seen && m.from != _myUid)
        .where((m) => !_blocked.contains(m.from));
    if (fresh.isEmpty) return;
    final m = fresh.last;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(
          '${m.name}: ${m.image != null ? tr('📷 Billede') : m.text}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17),
        ),
        action: SnackBarAction(label: tr('Svar'), onPressed: _openChat),
      ),
    );
  }

  /// Chat-kortet: seneste besked og knappen til chatten med vennerne.
  List<Widget> _chat(TurnState s) {
    if (s.chatWith == null || s.chatWith!.isEmpty) return const [];
    final visible = s.chat.where((m) => !_blocked.contains(m.from)).toList();
    final unread = ChatRead.unread(s.chat, _chatRead, _myUid, _blocked);
    final last = visible.isEmpty ? null : visible.last;
    return [
      const SizedBox(height: 24),
      Text(
        tr('Chat'),
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Kort.ink,
        ),
      ),
      const SizedBox(height: 8),
      if (last != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${last.from == _myUid ? tr('Dig') : last.name}: ${last.image != null ? tr('📷 Billede') : last.text}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 16, color: Kort.inkSoft),
          ),
        ),
      OutlinedButton.icon(
        onPressed: _openChat,
        icon: const Icon(Icons.chat_bubble_outline_rounded),
        label: Text(
          unread == 0
              ? tr('Åbn chatten')
              : unread == 1
              ? tr('1 ny besked')
              : tr('{n} nye beskeder', {'n': unread}),
        ),
      ),
    ];
  }

  bool _reacting = false;

  /// Nye reaktioner fra de andre vises kort nederst på skærmen.
  void _showNewReactions(TurnState s) {
    final seen = _seenReaction;
    _seenReaction = s.reactions.isEmpty ? 0 : s.reactions.last.id;
    if (seen == null) return; // første hentning: ingen gamle beskeder
    final fresh = s.reactions.where((r) => r.id > seen && r.from != s.me);
    for (final r in fresh) {
      final k = ReactionKind.byId(r.kind);
      if (k == null) continue;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(
            tr('{name}: {emoji} {text}', {
              'name': r.name,
              'emoji': k.emoji,
              'text': k.text,
            }),
            style: const TextStyle(fontSize: 17),
          ),
        ),
      );
    }
  }

  Future<void> _react(ReactionKind k) async {
    if (_reacting) return;
    setState(() => _reacting = true);
    try {
      final s = await TurnApi.react(widget.ref, k.id);
      if (!mounted) return;
      _seenReaction = s.reactions.isEmpty ? 0 : s.reactions.last.id;
      setState(() => _state = s);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _reacting = false);
    }
  }

  /// Hurtige reaktioner: faste emojis, ingen fri tekst.
  List<Widget> _reactions(TurnState s) {
    final recent = s.reactions.reversed.take(4).toList();
    return [
      const SizedBox(height: 24),
      Text(
        tr('Reaktioner'),
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Kort.ink,
        ),
      ),
      const SizedBox(height: 8),
      for (final r in recent)
        if (ReactionKind.byId(r.kind) case final k?)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              tr('{name}: {emoji} {text}', {
                'name': r.from == s.me ? tr('Dig') : r.name,
                'emoji': k.emoji,
                'text': k.text,
              }),
              style: TextStyle(fontSize: 16, color: Kort.inkSoft),
            ),
          ),
      const SizedBox(height: 6),
      Semantics(
        label: tr('Send en reaktion'),
        container: true,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in ReactionKind.all)
              ActionChip(
                onPressed: _reacting ? null : () => _react(k),
                avatar: Text(k.emoji, style: const TextStyle(fontSize: 18)),
                label: Text(k.text),
                labelStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Kort.ink,
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Timer? _soon;
  late final TurnLive _live;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    ChatApi.myId().then((id) {
      if (mounted) setState(() => _myUid = id);
      _refreshChatRead();
    });
    // Live: serveren siger til, så snart nogen gætter, kommer med eller går.
    _live = TurnLive(
      widget.ref,
      onUpdate: () {
        // Flere beskeder lige efter hinanden giver kun én hentning.
        _soon?.cancel();
        _soon = Timer(const Duration(milliseconds: 250), () {
          if (mounted && !_busy) _load();
        });
      },
      onHere: (ids) {
        final s = _state;
        if (mounted && s != null) setState(() => _state = s.withHere(ids));
      },
    )..start();
    // Reserve, hvis live-forbindelsen er nede: kig selv efter ændringer.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      final s = _state;
      if (_live.connected) return;
      if (s != null && !s.myTurn && !s.finished && !_busy) _load();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _soon?.cancel();
    _live.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _live.start();
      _load();
    } else if (state == AppLifecycleState.paused) {
      // I baggrunden lukker telefonen alligevel forbindelsen.
      _live.stop();
    }
  }

  Future<void> _load() async {
    try {
      final s = await TurnApi.view(widget.ref);
      if (!mounted) return;
      _showNewReactions(s);
      _showNewChat(s);
      setState(() {
        _state = s;
        _error = null;
      });
      if (!_chatReadLoaded) _refreshChatRead();
      if (widget.shareOnOpen && !_shared) {
        _shared = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Invite.share(
            _inviteKey.currentContext ?? context,
            widget.ref.code,
            region: s.regionName,
            rounds: s.rounds,
            turnBased: true,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e));
    }
  }

  final _inviteKey = GlobalKey();
  bool _shared = false;

  Future<void> _play() async {
    final s = _state;
    if (s == null || !s.myTurn || s.panoId == null) return;
    final round = s.current;
    final pos = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => _TurnRoundScreen(state: s),
        fullscreenDialog: true,
      ),
    );
    if (pos == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await TurnApi.guess(
        widget.ref,
        round,
        pos.latitude,
        pos.longitude,
      );
      if (!mounted) return;
      setState(() => _state = next);
      final played = next.history.where((h) => h.index == round).firstOrNull;
      if (played != null) await _showRound(next, played);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Gættet blev ikke gemt: {e}', {'e': e}))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showRound(TurnState s, TurnRound r) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _TurnRoundResult(state: s, round: r),
      ),
    );
  }

  void _copyCode() {
    Clipboard.setData(ClipboardData(text: widget.ref.code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('Koden {code} er kopieret', {'code': widget.ref.code}),
        ),
      ),
    );
  }

  Future<void> _remove() async {
    final s = _state;
    // Et færdigt spil fjernes bare fra listen.
    if (s != null && s.finished) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Fjern spillet?')),
          content: Text(tr('Spillet er slut og forsvinder fra din liste.')),
          actions: confirmActions(
            ctx,
            keep: tr('Behold'),
            destroy: tr('Fjern'),
          ),
        ),
      );
      if (ok != true) return;
      await TurnStore.remove(widget.ref.code);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final alone = s == null || s.players.length < 2;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(alone ? tr('Slet spillet?') : tr('Giv op?')),
        content: Text(
          alone
              ? tr('Spillet slettes, og koden holder op med at virke.')
              : tr('Du forlader spillet, og de andre spiller videre uden dig.'),
        ),
        actions: confirmActions(
          ctx,
          keep: tr('Spil videre'),
          destroy: alone ? tr('Slet') : tr('Giv op'),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await TurnApi.leave(widget.ref);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
      return;
    }
    await TurnStore.remove(widget.ref.code);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return Scaffold(
      appBar: AppBar(
        title: Text(s?.regionName ?? tr('Spil med venner')),
        actions: [
          if (s == null || s.finished || s.players.length < 2)
            IconButton(
              tooltip: s != null && s.finished
                  ? tr('Fjern fra listen')
                  : tr('Slet spillet'),
              onPressed: _remove,
              icon: const Icon(Icons.delete_outline),
            )
          else
            TextButton.icon(
              onPressed: _remove,
              icon: const Icon(Icons.flag_outlined),
              label: Text(tr('Giv op')),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: s == null
            ? Center(
                child: _error == null
                    ? const BouncingMascot(size: 100)
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Mascot(size: 100, sad: 1),
                            const SizedBox(height: 16),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: _load,
                              child: Text(tr('Prøv igen')),
                            ),
                          ],
                        ),
                      ),
              )
            : Stack(
                children: [
                  RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: s.finished
                          ? _finishedView(s)
                          : [
                              _hero(s),
                              if (s.waitingForPlayers) ...[
                                const SizedBox(height: 16),
                                _codeCard(),
                              ],
                              const SizedBox(height: 24),
                              Text(
                                tr('Stilling'),
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: Kort.ink,
                                ),
                              ),
                              const SizedBox(height: 10),
                              ..._standings(s),
                              if (s.players.length > 1 &&
                                  !s.waitingForPlayers) ...[
                                ..._chat(s),
                                ..._reactions(s),
                              ],
                              if (s.history.isNotEmpty) ...[
                                const SizedBox(height: 20),
                                Text(
                                  tr('Runder'),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: Kort.ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final r in s.history.reversed)
                                  _roundTile(s, r),
                              ],
                            ],
                    ),
                  ),
                  if (s.finished)
                    const Positioned.fill(
                      child: IgnorePointer(child: ConfettiBurst()),
                    ),
                ],
              ),
      ),
    );
  }

  bool _rematching = false;

  /// Et nyt spil med de samme venner. [random]: tilfældigt sted og antal runder.
  Future<void> _rematch({required bool random}) async {
    final s = _state;
    if (s == null || _rematching) return;
    setState(() => _rematching = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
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
      final myName = s.players.where((p) => p.id == s.me).firstOrNull?.name;
      final user = await FriendsApi.credentials(myName ?? '');
      final next = await TurnApi.rematch(
        widget.ref,
        random: random,
        user: user,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => TurnScreen(ref: next)),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _rematching = false);
    }
  }

  /// Slutsiden: hvem vandt, pointene, udfordr igen og chatten. Runderne er
  /// foldet sammen, så siden er til at overskue.
  List<Widget> _finishedView(TurnState s) {
    final sorted = [...s.players]..sort((a, b) => b.total.compareTo(a.total));
    final won = sorted.first.id == s.me;
    final tie = sorted.length > 1 && sorted[0].total == sorted[1].total;
    final others = s.players
        .where((p) => p.id != s.me && p.uid != null && p.uid != _myUid)
        .map((p) => p.name)
        .toList();
    final canRematch = (s.chatWith?.isNotEmpty ?? false) && others.isNotEmpty;
    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Kort.ink, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ReactingMascot(happy: won, size: 80),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    tie
                        ? tr('Uafgjort!')
                        : won
                        ? tr('Du vandt!')
                        : tr('{name} vandt', {'name': sorted.first.name}),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Kort.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final p in sorted)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.id == s.me ? tr('Dig') : p.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: p.id == sorted.first.id
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: Kort.ink,
                          decoration: p.left
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    Text(
                      tr('{n} point', {'n': p.total}),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: p.id == sorted.first.id
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: Kort.ink,
                      ),
                    ),
                  ],
                ),
              ),
            if (s.players.length > 1)
              AfterGameScore(uids: s.chatWith ?? const []),
          ],
        ),
      ),
      if (canRematch) ...[
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _rematching ? null : () => _rematch(random: true),
          icon: const Icon(Icons.casino_outlined, size: 26),
          label: Text(
            tr('Udfordr {names} igen', {'names': trJoin(others)}),
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            tr('Plonk vælger et tilfældigt sted.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Kort.inkSoft, fontSize: 15),
          ),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: _rematching ? null : () => _rematch(random: false),
          child: Text(
            tr('Eller samme sted igen: {place}', {'place': s.regionName}),
            textAlign: TextAlign.center,
          ),
        ),
      ],
      ..._chat(s),
      if (s.history.isNotEmpty) ...[
        const SizedBox(height: 16),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(
              tr('Se runderne'),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Kort.ink,
              ),
            ),
            children: [for (final r in s.history) _roundTile(s, r)],
          ),
        ),
      ],
    ];
  }

  Widget _hero(TurnState s) {
    String title;
    String text;
    Widget mascot = const BouncingMascot(size: 92);
    if (s.finished) {
      final best = [...s.players]..sort((a, b) => b.total.compareTo(a.total));
      final won = best.first.id == s.me;
      title = won
          ? tr('Du vandt!')
          : tr('{name} vandt', {'name': best.first.name});
      text = tr('Alle {n} runder er spillet.', {'n': s.rounds});
      mascot = ReactingMascot(happy: won, size: 92);
    } else if (s.myTurn) {
      final here = trJoin(s.othersHere.map((p) => p.name).toList());
      title = tr('Din tur!');
      text = s.waitingForPlayers
          ? tr('Spil runde 1 nu. Din ven spiller samme sted bagefter.')
          : here.isNotEmpty
          ? tr('Runde {n} af {m}. {names} er her nu – I spiller den sammen.', {
              'n': s.current + 1,
              'm': s.rounds,
              'names': here,
            })
          : tr('Runde {n} af {m}.', {'n': s.current + 1, 'm': s.rounds});
    } else if (!s.waitingForPlayers &&
        s.waitingFor.isNotEmpty &&
        s.waitingFor.every((p) => p.here)) {
      // De, vi venter på, har spillet åbent: så gætter de lige nu.
      final names = trJoin(s.waitingFor.map((p) => p.name).toList());
      title = tr('{names} gætter nu …', {'names': names});
      text = tr(
        'Du ser resultatet af runde {n}, så snart {names} har gættet.',
        {'n': s.current + 1, 'names': names},
      );
      mascot = const BouncingMascot(size: 92);
    } else if (s.waitingForPlayers) {
      title = tr('Venter på en ven');
      text = tr(
        'Send koden. Når din ven har spillet runde 1, er det din tur igen.',
      );
      mascot = const Mascot(size: 92, look: 0.6);
    } else {
      final names = trJoin(s.waitingFor.map((p) => p.name).toList());
      title = names.isEmpty
          ? tr('Nu er det de andres tur')
          : tr('Nu er det {names}s tur', {'names': names});
      text = tr(
        'Når {names} har gættet runde {n}, er det din tur igen. Siden opdaterer af sig selv.',
        {
          'names': names.isEmpty ? (isDanish ? 'de' : 'they') : names,
          'n': s.current + 1,
        },
      );
      mascot = const Mascot(size: 92, look: 0.6);
    }
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Kort.ink, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              mascot,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: Kort.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      text,
                      style: const TextStyle(fontSize: 15, color: Kort.inkSoft),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (s.myTurn) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _play,
              icon: const Icon(Icons.play_arrow_rounded, size: 28),
              label: Text(
                _busy
                    ? tr('Gemmer …')
                    : tr('Spil runde {n}', {'n': s.current + 1}),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(58),
              ),
            ),
          ],
          if (!s.finished)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _RoundDots(done: s.current, total: s.rounds),
            ),
        ],
      ),
    );
  }

  Widget _codeCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Kort.ink,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            tr('Send en invitation – eller giv din ven koden.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Kort.paper, fontSize: 15),
          ),
          const SizedBox(height: 10),
          SelectableText(
            widget.ref.code,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w800,
              letterSpacing: 8,
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            key: _inviteKey,
            builder: (btn) => FilledButton.icon(
              onPressed: () => Invite.share(
                btn,
                widget.ref.code,
                region: _state?.regionName ?? '',
                rounds: _state?.rounds ?? 0,
                turnBased: true,
              ),
              icon: const Icon(Icons.ios_share_rounded),
              label: Text(tr('Send invitation')),
              style: FilledButton.styleFrom(
                backgroundColor: Kort.pin,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
              ),
            ),
          ),
          TextButton(
            onPressed: _copyCode,
            child: Text(
              tr('Kopiér koden'),
              style: TextStyle(color: Kort.paper),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _standings(TurnState s) {
    final sorted = [...s.players]..sort((a, b) => b.total.compareTo(a.total));
    return [
      for (var i = 0; i < sorted.length; i++)
        _StandingRow(
          rank: i + 1,
          // _StandingRow tilføjer selv "(dig)".
          name: sorted[i].name,
          detail: sorted[i].left
              ? tr('Gav op')
              : s.finished
              ? ''
              : sorted[i].here && !sorted[i].done && sorted[i].id != s.me
              ? tr('Er her – gætter runde {n} nu', {'n': s.current + 1})
              : sorted[i].done
              ? tr('Har gættet runde {n}', {'n': s.current + 1})
              : tr('Mangler runde {n}', {'n': s.current + 1}),
          points: '',
          total: sorted[i].total,
          me: sorted[i].id == s.me,
        ),
    ];
  }

  Widget _roundTile(TurnState s, TurnRound r) {
    final mine = r.guesses.where((g) => g.playerId == s.me).firstOrNull;
    final others = r.guesses.where((g) => g.playerId != s.me).toList();
    final detail = !r.complete
        ? tr('Venter på de andres gæt')
        : others.isEmpty
        ? ''
        : others.map((g) => '${g.name} ${g.points}').join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: () => _showRound(s, r),
      leading: CircleAvatar(
        backgroundColor: Kort.ink,
        foregroundColor: Kort.paper,
        child: Text('${r.index + 1}'),
      ),
      title: Text(
        tr('Du fik {n} point', {'n': mine?.points ?? 0}),
        style: const TextStyle(fontWeight: FontWeight.w700, color: Kort.ink),
      ),
      subtitle: detail.isEmpty ? null : Text(detail),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

/// Street View for runden. Lukkes med et gæt (LatLng) eller uden (null).
class _TurnRoundScreen extends StatefulWidget {
  const _TurnRoundScreen({required this.state});
  final TurnState state;

  @override
  State<_TurnRoundScreen> createState() => _TurnRoundScreenState();
}

class _TurnRoundScreenState extends State<_TurnRoundScreen> {
  TurnState get state => widget.state;
  final _reset = ValueNotifier<int>(0);

  @override
  void dispose() {
    _reset.dispose();
    super.dispose();
  }

  Future<void> _guess(BuildContext context) async {
    final pos = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) =>
            GuessMap(region: regionById(state.regionId), bbox: state.bbox),
        fullscreenDialog: true,
      ),
    );
    if (pos != null && context.mounted) Navigator.of(context).pop(pos);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          children: [
            Positioned.fill(
              child: StreetViewWithReset(panoId: state.panoId!, reset: _reset),
            ),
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
                      Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: tr('Tilbage – du kan spille runden senere'),
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _Chip(
                        text: tr('Runde {n}/{m}', {
                          'n': state.current + 1,
                          'm': state.rounds,
                        }),
                      ),
                      const SizedBox(width: 8),
                      BackToStartButton(reset: _reset),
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
                child: FilledButton.icon(
                  onPressed: () => _guess(context),
                  icon: const Icon(Icons.map),
                  label: Text(tr('Gæt på kortet')),
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size.fromHeight(56)),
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

/// Resultatet af én runde: facit, alles gæt indtil videre og Plonks reaktion.
class _TurnRoundResult extends StatelessWidget {
  const _TurnRoundResult({required this.state, required this.round});
  final TurnState state;
  final TurnRound round;

  @override
  Widget build(BuildContext context) {
    final truth = LatLng(round.truthLat, round.truthLng);
    final mine = round.guesses.where((g) => g.playerId == state.me).firstOrNull;
    final myPoints = mine?.points ?? 0;
    final (line, happy) = _reaction(myPoints, mine != null);
    final missing = state.players
        .where((p) => !round.guesses.any((g) => g.playerId == p.id))
        .map((p) => p.name)
        .toList();

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('truth'),
        position: truth,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(title: tr('Her var det')),
      ),
    };
    final lines = <Polyline>{};
    final pts = <LatLng>[truth];
    for (final g in round.guesses) {
      final pos = LatLng(g.lat, g.lng);
      final me = g.playerId == state.me;
      pts.add(pos);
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
      appBar: AppBar(
        title: Text(
          tr('Runde {n} af {m}', {'n': round.index + 1, 'm': state.rounds}),
        ),
      ),
      body: Stack(
        children: [
          SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 4,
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
                            zoom: 6,
                          ),
                          style: _resultMapStyle,
                          markers: markers,
                          polylines: lines,
                          mapToolbarEnabled: false,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: false,
                          onMapCreated: (ctrl) => _showBoth(ctrl, pts, truth),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: ScrollHint(
                    builder: (sc) => ListView(
                      controller: sc,
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            ReactingMascot(happy: happy, size: 76),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _SpeechBubble(text: line),
                                  const SizedBox(height: 6),
                                  Text(
                                    tr('{n} point', {'n': myPoints}),
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      color: Kort.ink,
                                    ),
                                  ),
                                  if (mine != null)
                                    Text(
                                      _kmText(mine.km),
                                      style: const TextStyle(
                                        color: Kort.inkSoft,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _ScoreBar(value: myPoints / 5000),
                        const SizedBox(height: 16),
                        for (var i = 0; i < round.guesses.length; i++)
                          _StandingRow(
                            rank: i + 1,
                            name: round.guesses[i].name,
                            detail: _kmText(round.guesses[i].km),
                            points: '+${round.guesses[i].points}',
                            total: state.players
                                .firstWhere(
                                  (p) => p.id == round.guesses[i].playerId,
                                )
                                .total,
                            me: round.guesses[i].playerId == state.me,
                          ),
                        if (missing.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              tr(
                                'Nu er det {names}s tur på samme sted. Du ser gættet, når det er sendt.',
                                {'names': trJoin(missing)},
                              ),
                              style: const TextStyle(color: Kort.inkSoft),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // "Videre" står altid fast nederst – man skal ikke scrolle efter den.
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: const ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(Size.fromHeight(54)),
                    ),
                    child: Text(tr('Videre')),
                  ),
                ),
              ],
            ),
          ),
          if (myPoints >= 3000)
            const Positioned.fill(child: IgnorePointer(child: ConfettiBurst())),
        ],
      ),
    );
  }
}

String _kmText(double km) => _formatKm(km, fromSpot: true);
