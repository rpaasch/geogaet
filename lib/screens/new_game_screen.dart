part of 'home_screen.dart';

/// Hvem man spiller med, når man starter et nyt spil.
enum NewGameMode { solo, friends, random }

/// "Nyt spil": hvem, hvor og hvor længe – og så Start.
class NewGameScreen extends StatefulWidget {
  const NewGameScreen({super.key, required this.settings, this.mode});
  final GameSettings settings;
  final NewGameMode? mode;

  @override
  State<NewGameScreen> createState() => _NewGameScreenState();
}

class _NewGameScreenState extends State<NewGameScreen> {
  late GameSettings _s = widget.settings;
  late NewGameMode _mode = widget.mode ?? NewGameMode.solo;

  bool get _random => _mode == NewGameMode.random;

  void _start() {
    if (!_s.ready) return;
    if (_random && (_s.custom || _s.point)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Tilfældige modspillere findes kun i Danmark, Storbyer, Europa og Verden.',
            ),
          ),
        ),
      );
      return;
    }
    Navigator.pop(context, (_mode, _s));
  }

  @override
  Widget build(BuildContext context) {
    final who = _Section(
      title: tr('Hvem?'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, m) in NewGameMode.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _WhoCard(
                      icon: switch (m) {
                        NewGameMode.solo => Icons.person_rounded,
                        NewGameMode.friends => Icons.groups_rounded,
                        NewGameMode.random => Icons.public_rounded,
                      },
                      label: switch (m) {
                        NewGameMode.solo => tr('Alene'),
                        NewGameMode.friends => tr('Med venner'),
                        NewGameMode.random => tr('Tilfældige'),
                      },
                      selected: _mode == m,
                      onTap: () => setState(() => _mode = m),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(switch (_mode) {
            NewGameMode.solo => tr('Spil i dit eget tempo.'),
            NewGameMode.friends => tr(
              'I spiller samtidig. Du får et link, du kan sende til dem.',
            ),
            NewGameMode.random => tr(
              'Mod andre, der spiller lige nu. Altid 5 runder med 90 sekunder.',
            ),
          }, style: TextStyle(color: Kort.inkSoft, fontSize: 15)),
        ],
      ),
    );
    final where = _Section(
      title: tr('Hvor?'),
      child: RegionChooser(
        settings: _s,
        allowCustom: !_random,
        onChanged: (s) => setState(() => _s = s),
      ),
    );
    final howLong = _random
        ? null
        : _Section(
            title: tr('Hvor længe?'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Segmented<int>(
                  values: const [3, 5, 10],
                  selected: _s.rounds,
                  label: (v) => tr('{n} runder', {'n': v}),
                  onSelected: (v) =>
                      setState(() => _s = _s.copyWith(rounds: v)),
                ),
                const SizedBox(height: 10),
                _Segmented<int>(
                  values: const [0, 30, 60, 90, 120],
                  selected: _s.seconds,
                  label: (v) => v == 0 ? tr('Fri tid') : '$v s',
                  onSelected: (v) =>
                      setState(() => _s = _s.copyWith(seconds: v)),
                ),
              ],
            ),
          );
    final start = FilledButton.icon(
      onPressed: _start,
      icon: Icon(
        _mode == NewGameMode.friends
            ? Icons.ios_share_rounded
            : Icons.play_arrow_rounded,
        size: 26,
      ),
      label: Text(switch (_mode) {
        NewGameMode.solo => tr('Start'),
        NewGameMode.friends => tr('Start og invitér'),
        NewGameMode.random => tr('Find modspillere'),
      }),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Nyt spil'))),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 720;
            final content = wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [who, ?howLong],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(child: where),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [who, where, ?howLong],
                  );
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1000 : 560),
                child: Column(
                  children: [
                    Expanded(
                      child: ScrollHint(
                        builder: (sc) => ListView(
                          controller: sc,
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                          children: [content],
                        ),
                      ),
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
            final w = (c.maxWidth - 8) / 2;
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
                : areas.length == 1
                ? tr('Tryk igen for at ændre')
                : areas.map((a) => a.name).join(', '),
            selected: s.custom,
            trailing: const PinIcon(size: 30),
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
            title: s.place?.name ?? tr('Hvor som helst'),
            subtitle: s.place == null
                ? tr('Søg efter en by eller et sted i hele verden')
                : [
                    tr('Inden for {km} km', {'km': s.place!.km}),
                    if (s.place!.country.isNotEmpty) s.place!.country,
                  ].join(' – '),
            selected: s.point,
            trailing: const Icon(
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

/// Ark, når man starter et spil på skift fra vennelisten.
/// Returnerer indstillingerne, eller null hvis man fortryder.
Future<GameSettings?> pickTurnSettings(
  BuildContext context,
  GameSettings initial, {
  required String title,
  required String button,
}) {
  return showModalBottomSheet<GameSettings>(
    context: context,
    backgroundColor: Kort.paper,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) =>
        _TurnSettingsSheet(initial: initial, title: title, button: button),
  );
}

class _TurnSettingsSheet extends StatefulWidget {
  const _TurnSettingsSheet({
    required this.initial,
    required this.title,
    required this.button,
  });
  final GameSettings initial;
  final String title;
  final String button;

  @override
  State<_TurnSettingsSheet> createState() => _TurnSettingsSheetState();
}

class _TurnSettingsSheetState extends State<_TurnSettingsSheet> {
  late GameSettings _s = widget.initial;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Kort.ink,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  _Section(
                    title: tr('Hvor?'),
                    child: RegionChooser(
                      settings: _s,
                      onChanged: (s) => setState(() => _s = s),
                    ),
                  ),
                  _Section(
                    title: tr('Runder'),
                    child: _Segmented<int>(
                      values: const [3, 5, 10],
                      selected: _s.rounds,
                      label: (v) => tr('{n} runder', {'n': v}),
                      onSelected: (v) =>
                          setState(() => _s = _s.copyWith(rounds: v)),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton.icon(
                onPressed: () {
                  if (!_s.ready) return;
                  Navigator.pop(context, _s);
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 26),
                label: Text(widget.button),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
              ),
            ),
          ],
        ),
      ),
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
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Kort.paper : Kort.ink;
    return Semantics(
      selected: selected,
      button: true,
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
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: selected ? Kort.pin : Kort.ink, size: 28),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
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
