part of 'home_screen.dart';

/// Hvem man spiller med, når man starter et nyt spil.
enum NewGameMode { solo, friends, random }

/// Det, man har valgt på "Nyt spil".
class NewGameChoice {
  const NewGameChoice(
    this.mode,
    this.settings, {
    this.friends = const [],
    this.shareLink = false,
  });
  final NewGameMode mode;
  final GameSettings settings;

  /// Venner, der skal med i et spil på skift (kan være tom – så sendes et link).
  final List<String> friends;

  /// Åbn del-menuen med et link, når spillet er oprettet.
  final bool shareLink;

  bool get turnBased => mode == NewGameMode.friends && settings.turnBased;
}

/// "Nyt spil": hvem, hvor og hvor længe – og så Start.
class NewGameScreen extends StatefulWidget {
  const NewGameScreen({
    super.key,
    required this.settings,
    this.name = '',
    this.friendId,
  });
  final GameSettings settings;
  final String name;

  /// Åbnes skærmen fra en ven, er vennen valgt på forhånd (spil på skift).
  final String? friendId;

  @override
  State<NewGameScreen> createState() => _NewGameScreenState();
}

class _NewGameScreenState extends State<NewGameScreen> {
  late GameSettings _s = widget.friendId == null
      ? widget.settings
      : widget.settings.copyWith(who: 'friends', turnBased: true);
  late final Set<String> _picked = {?widget.friendId};

  /// "+ Ny (send link)" under Hvem skal med?
  bool _shareLink = false;
  List<Friend>? _friends;
  bool _friendsFailed = false;
  bool _movedToDk = false;

  NewGameMode get _mode => switch (_s.who) {
    'friends' => NewGameMode.friends,
    'random' => NewGameMode.random,
    _ => NewGameMode.solo,
  };
  bool get _random => _mode == NewGameMode.random;
  bool get _turn => _mode == NewGameMode.friends && _s.turnBased;

  @override
  void initState() {
    super.initState();
    _loadFriends();
  }

  Future<void> _loadFriends() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') == null) {
      if (mounted) setState(() => _friends = []);
      return;
    }
    try {
      final p = await FriendsApi.profile(widget.name);
      if (!mounted) return;
      setState(() {
        _friends = p.friends;
        // En ven, der ikke (længere) er på listen, kan ikke vælges.
        _picked.removeWhere((id) => !p.friends.any((f) => f.id == id));
      });
    } catch (_) {
      // Uden venneliste: ingen usynlige valg – så sendes et link i stedet.
      if (mounted) {
        setState(() {
          _friendsFailed = true;
          _picked.clear();
        });
      }
    }
  }

  void _setMode(NewGameMode m) {
    setState(() {
      var s = _s.copyWith(
        who: switch (m) {
          NewGameMode.solo => 'solo',
          NewGameMode.friends => 'friends',
          NewGameMode.random => 'random',
        },
      );
      // Tilfældige modspillere findes kun i de faste områder.
      _movedToDk = false;
      if (m == NewGameMode.random && (s.custom || s.point)) {
        s = s.copyWith(region: 'dk');
        _movedToDk = true;
      }
      _s = s;
    });
  }

  void _start() {
    if (!_s.ready) return;
    Navigator.pop(
      context,
      NewGameChoice(
        _mode,
        _s,
        friends: _turn ? _picked.toList() : const [],
        shareLink: _turn && (_shareLink || _picked.isEmpty),
      ),
    );
  }

  /// Kort opsummering over Start-knappen, så man ved hvad man siger ja til.
  String get _summary {
    final s = _s;
    final where = s.point && s.place != null
        ? tr('{km} km omkring {name}', {
            'km': s.place!.km,
            'name': s.place!.name,
          })
        : s.custom && s.areas.isNotEmpty
        ? AreaSelection.summary(s.areas)
        : regionById(s.region).label;
    final names = [
      for (final f in _friends ?? const <Friend>[])
        if (_picked.contains(f.id)) f.name,
    ];
    final parts = <String>[
      switch (_mode) {
        NewGameMode.solo => tr('Alene'),
        NewGameMode.random => tr('Mod andre spillere'),
        NewGameMode.friends when !_s.turnBased => tr('Samtidig'),
        _ when names.isEmpty => tr('På skift'),
        _ => tr('På skift med {names}', {'names': names.join(', ')}),
      },
      where,
      if (_random)
        tr('5 runder à 90 s')
      else ...[
        tr('{n} runder', {'n': s.rounds}),
        if (!_turn)
          s.seconds == 0
              ? tr('uden ur')
              : tr('{n} s pr. runde', {'n': s.seconds}),
      ],
    ];
    return parts.join('\u00a0· ');
  }

  String get _startLabel => switch (_mode) {
    NewGameMode.solo => tr('Start'),
    NewGameMode.random => tr('Find modspillere'),
    NewGameMode.friends when !_s.turnBased => tr('Start og invitér'),
    _ when _picked.isEmpty || _shareLink => tr('Start og invitér'),
    _ => tr('Start spil på skift'),
  };

  Widget _how() => _Section(
    title: tr('Hvordan?'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OptionCard(
          title: tr('På skift'),
          subtitle: tr(
            'Du spiller nu, de andre når de har tid – inden for 7 dage.',
          ),
          selected: _s.turnBased,
          onTap: () => setState(() => _s = _s.copyWith(turnBased: true)),
        ),
        const SizedBox(height: 8),
        _OptionCard(
          title: tr('Samtidig'),
          subtitle: tr(
            'I spiller nu, på samme tid – fx når I sidder sammen eller ringer. Du sender et link.',
          ),
          selected: !_s.turnBased,
          onTap: () => setState(() => _s = _s.copyWith(turnBased: false)),
        ),
      ],
    ),
  );

  Widget _whoJoins() {
    final friends = _friends;
    final note = TextStyle(color: Kort.inkSoft, fontSize: 15);
    return _Section(
      title: tr('Hvem skal med?'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (friends == null && !_friendsFailed)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (friends == null || friends.isEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                _friendsFailed
                    ? tr(
                        'Vennelisten kunne ikke hentes. Du kan stadig starte og sende et link.',
                      )
                    : tr(
                        'Du får et link, du kan sende til dem. Når I har spillet sammen, står de her.',
                      ),
                style: note,
              ),
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  avatar: Icon(
                    _shareLink ? Icons.check_rounded : Icons.add_rounded,
                    size: 20,
                    color: _shareLink ? Kort.paper : Kort.ink,
                  ),
                  showCheckmark: false,
                  label: Text(tr('Invitér en ny')),
                  selected: _shareLink,
                  onSelected: (on) => setState(() => _shareLink = on),
                  labelStyle: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: _shareLink ? Kort.paper : Kort.ink,
                  ),
                  selectedColor: Kort.ink,
                  backgroundColor: Colors.white.withValues(alpha: 0.7),
                  side: BorderSide(color: Kort.ink.withValues(alpha: 0.3)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                ),
                for (final f in friends)
                  FilterChip(
                    label: Text(f.name),
                    selected: _picked.contains(f.id),
                    onSelected: (on) => setState(
                      () => on ? _picked.add(f.id) : _picked.remove(f.id),
                    ),
                    labelStyle: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: _picked.contains(f.id) ? Kort.paper : Kort.ink,
                    ),
                    selectedColor: Kort.ink,
                    checkmarkColor: Kort.paper,
                    backgroundColor: Colors.white.withValues(alpha: 0.7),
                    side: BorderSide(color: Kort.ink.withValues(alpha: 0.3)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(
                _picked.isEmpty && !_shareLink
                    ? tr(
                        'Vælg én eller flere. Uden valg får du et link, du kan sende.',
                      )
                    : [
                        if (_picked.isNotEmpty)
                          tr('Spillet dukker op på jeres liste i appen.'),
                        if (_shareLink)
                          _picked.isEmpty
                              ? tr('Du får et link, du kan sende til nye.')
                              : tr(
                                  'Du får også et link til nye – I spiller alle i samme spil.',
                                ),
                      ].join(' '),
                style: note,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final who = _Section(
      title: tr('Hvem?'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              String label(NewGameMode m) => switch (m) {
                NewGameMode.solo => tr('Alene'),
                NewGameMode.friends => tr('Med venner'),
                NewGameMode.random => tr('Andre spillere'),
              };
              Widget card(NewGameMode m, {required bool row}) => _WhoCard(
                icon: switch (m) {
                  NewGameMode.solo => Icons.person_rounded,
                  NewGameMode.friends => Icons.groups_rounded,
                  NewGameMode.random => Icons.public_rounded,
                },
                label: label(m),
                row: row,
                selected: _mode == m,
                onTap: () => _setMode(m),
              );
              // Tre kort ved siden af hinanden, så længe hvert ord kan stå
              // helt. Med stor tekst bliver de til en liste under hinanden.
              final side = wordsFit(
                context,
                NewGameMode.values.map(label),
                _WhoCard.textStyle,
                (box.maxWidth - 16) / 3 - 16,
              );
              if (!side) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, m) in NewGameMode.values.indexed) ...[
                      if (i > 0) const SizedBox(height: 8),
                      card(m, row: true),
                    ],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, m) in NewGameMode.values.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: card(m, row: false)),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Semantics(
            child: Text(switch (_mode) {
              NewGameMode.solo => tr('Spil i dit eget tempo.'),
              NewGameMode.friends => tr(
                'Med familie og venner – på skift eller samtidig.',
              ),
              NewGameMode.random => tr(
                'Mod nogen, du ikke kender, der spiller lige nu – 5 runder à 90 sekunder.',
              ),
            }, style: TextStyle(color: Kort.inkSoft, fontSize: 15)),
          ),
        ],
      ),
    );
    final how = _mode == NewGameMode.friends ? _how() : null;
    final joins = _turn ? _whoJoins() : null;
    final where = _Section(
      title: tr('Hvor?'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_random)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  [
                    if (_movedToDk)
                      tr(
                        'Mod andre spillere kan man kun bruge de faste områder, så Danmark er valgt.',
                      ),
                    tr(
                      'Venter der allerede nogen, spiller I i det område, de valgte.',
                    ),
                  ].join(' '),
                  style: TextStyle(color: Kort.inkSoft, fontSize: 15),
                ),
              ),
            ),
          RegionChooser(
            settings: _s,
            allowCustom: !_random,
            onChanged: (s) => setState(() => _s = s),
          ),
        ],
      ),
    );
    final howLong = _random
        ? null
        : _Section(
            title: tr('Hvor længe?'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Segmented<int>(
                  values: const [3, 5, 10],
                  selected: _s.rounds,
                  label: (v) => tr('{n} runder', {'n': v}),
                  onSelected: (v) =>
                      setState(() => _s = _s.copyWith(rounds: v)),
                ),
                if (!_turn) ...[
                  const SizedBox(height: 12),
                  Text(
                    tr('Tid pr. runde'),
                    style: TextStyle(color: Kort.inkSoft, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  _Segmented<int>(
                    values: const [0, 30, 60, 90, 120],
                    selected: _s.seconds,
                    label: (v) => v == 0 ? tr('Uden ur') : '$v s',
                    onSelected: (v) =>
                        setState(() => _s = _s.copyWith(seconds: v)),
                  ),
                ],
              ],
            ),
          );
    final startButton = FilledButton.icon(
      onPressed: _start,
      icon: Icon(
        _mode == NewGameMode.friends
            ? Icons.ios_share_rounded
            : Icons.play_arrow_rounded,
        size: 26,
      ),
      label: Text(_startLabel),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
    );
    final start = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            _summary,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Kort.ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 8),
        startButton,
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Nyt spil'))),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 720;
            Widget scroll(List<Widget> children) => ScrollHint(
              builder: (sc) => ListView(
                controller: sc,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 72),
                children: children,
              ),
            );
            if (wide) {
              // Bred skærm: hvem og hvordan til venstre; hvem der skal med,
              // hvor og hvor længe til højre – med hver sin scroll.
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: scroll(
                          how == null ? [who, ?howLong] : [who, how],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: scroll(
                                how == null
                                    ? [where]
                                    : [?joins, where, ?howLong],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                              child: start,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  children: [
                    Expanded(
                      child: scroll([who, ?how, ?joins, where, ?howLong]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: start,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Et stort valg med titel og forklaring (fx Samtidig / På skift).
class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? Kort.ink : Colors.white.withValues(alpha: 0.7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? Kort.ink : Kort.ink.withValues(alpha: 0.2),
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? Kort.pin : Kort.inkSoft,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: selected ? Kort.paper : Kort.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 15,
                          color: selected ? Kort.land : Kort.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Valg af område: de faste områder og egne kommuner/postnumre.
class RegionChooser extends StatelessWidget {
  const RegionChooser({
    super.key,
    required this.settings,
    required this.onChanged,
    this.allowCustom = true,
  });
  final GameSettings settings;
  final ValueChanged<GameSettings> onChanged;
  final bool allowCustom;

  Future<void> _pickPlace(BuildContext context) async {
    final picked = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => PlacePickerScreen(initial: settings.place),
      ),
    );
    if (picked == null) return;
    onChanged(settings.copyWith(place: picked, region: 'point'));
  }

  Future<void> _pickAreas(BuildContext context) async {
    final picked = await Navigator.of(context).push<List<Area>>(
      MaterialPageRoute(
        builder: (_) => AreaPickerScreen(initial: settings.areas),
      ),
    );
    if (picked == null) return;
    onChanged(
      settings.copyWith(
        areas: picked,
        region: picked.isNotEmpty ? 'custom' : settings.region,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final areas = s.areas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            // To kolonner, så længe navnene kan stå helt – ellers én.
            final half = (c.maxWidth - 8) / 2;
            final w =
                wordsFit(
                  context,
                  regions.map((r) => r.label),
                  _RegionCard.titleStyle,
                  half - 34,
                  whole: true,
                )
                ? half
                : c.maxWidth;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in regions)
                  SizedBox(
                    width: w,
                    child: _RegionCard(
                      title: r.label,
                      selected: r.id == s.region,
                      onTap: () => onChanged(s.copyWith(region: r.id)),
                    ),
                  ),
              ],
            );
          },
        ),
        if (allowCustom) ...[
          const SizedBox(height: 8),
          _RegionCard(
            title: areas.isEmpty
                ? tr('Egne områder')
                : AreaSelection.summary(areas),
            subtitle: areas.isEmpty
                ? tr('Vælg kommuner eller postnumre')
                : areas.map((a) => a.name).join(', '),
            selected: s.custom,
            hint: s.custom ? tr('Tryk for at ændre') : null,
            trailing: s.custom ? const _ChangeLabel() : const PinIcon(size: 30),
            onTap: () {
              if (s.custom || areas.isEmpty) {
                _pickAreas(context);
              } else {
                onChanged(s.copyWith(region: 'custom'));
              }
            },
          ),
          const SizedBox(height: 8),
          _RegionCard(
            title: s.place?.name ?? tr('Vælg et sted'),
            subtitle: s.place == null
                ? tr('Søg en by eller et sted i verden')
                : [
                    tr('Inden for {km} km', {'km': s.place!.km}),
                    if (s.place!.country.isNotEmpty) s.place!.country,
                  ].join(' – '),
            selected: s.point,
            hint: s.point ? tr('Tryk for at ændre') : null,
            trailing: s.point
                ? const _ChangeLabel()
                : const Icon(
                    Icons.travel_explore_rounded,
                    size: 30,
                    color: Kort.pin,
                  ),
            onTap: () {
              if (s.point || s.place == null) {
                _pickPlace(context);
              } else {
                onChanged(s.copyWith(region: 'point'));
              }
            },
          ),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_Heading(title), const SizedBox(height: 10), child],
      ),
    );
  }
}

class _WhoCard extends StatelessWidget {
  const _WhoCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.row = false,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Ikon og tekst på én linje (stor tekst), i stedet for ikon over tekst.
  final bool row;

  static const textStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Kort.paper : Kort.ink;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? Kort.ink : Colors.white.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Kort.ink : Kort.ink.withValues(alpha: 0.15),
            width: 1.5,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: row
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 16,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          color: selected ? Kort.pin : Kort.ink,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: textStyle.copyWith(color: fg),
                          ),
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          color: selected ? Kort.pin : Kort.ink,
                          size: 28,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: textStyle.copyWith(color: fg),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// "Skift" på et valgt område-kort, så man kan se, at et tryk ændrer det.
class _ChangeLabel extends StatelessWidget {
  const _ChangeLabel();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: Kort.paper, width: 1.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        tr('Skift'),
        style: const TextStyle(
          color: Kort.paper,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    );
  }
}
