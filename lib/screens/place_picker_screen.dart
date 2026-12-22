part of 'home_screen.dart';

/// "Vælg et sted": søg efter et sted i hele verden og vælg, hvor stort et
/// område omkring det, der skal spilles i. Returnerer det valgte [Place].
class PlacePickerScreen extends StatefulWidget {
  const PlacePickerScreen({super.key, this.initial});
  final Place? initial;

  /// Kortet er en platform-visning; i tests slås det fra.
  static bool showMap = true;

  @override
  State<PlacePickerScreen> createState() => _PlacePickerScreenState();
}

class _PlacePickerScreenState extends State<PlacePickerScreen> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  late Place? _place = widget.initial;
  List<Place> _results = [];
  bool _searching = false;
  String? _error;
  Timer? _debounce;
  int _seq = 0;
  GoogleMapController? _map;
  bool _checking = false;

  static String _sizeName(int km) => switch (km) {
    1 => tr('Et kvarter'),
    3 => tr('En bydel eller lille by'),
    10 => tr('En by'),
    30 => tr('Byen og egnen omkring'),
    100 => tr('En landsdel'),
    _ => tr('Et helt land eller mere'),
  };

  /// Fundne Street View-steder pr. sted og radius (højst 3). null = ukendt.
  final Map<String, int?> _coverage = {};
  final Map<String, Future<int?>> _pending = {};
  final Set<String> _failed = {};
  List<Place> _recent = [];

  static String _key(Place p) => '${p.lat},${p.lng},${p.km}';

  /// Tjekker dækningen i baggrunden (kun én gang pr. sted og radius).
  Future<int?> _check(Place p) {
    final k = _key(p);
    if (_coverage.containsKey(k)) return Future.value(_coverage[k]);
    return _pending[k] ??= PlaceSearch.coverage(p).then((n) {
      _pending.remove(k);
      // Et mislykket tjek (offline) gemmes ikke, så man kan prøve igen.
      if (mounted) {
        setState(() {
          if (n == null) {
            _failed.add(k);
          } else {
            _failed.remove(k);
            _coverage[k] = n;
          }
        });
      }
      return n;
    });
  }

  /// Sat, når Plonk selv har gjort området større, fordi der var for få billeder.
  String? _autoNote;

  /// Ved et nyt sted: start ved den foreslåede radius, og gå op, indtil der
  /// er vejbilleder nok.
  Future<void> _autoRadius(Place start) async {
    var p = start;
    while (true) {
      final n = await _check(p);
      if (!mounted ||
          _place == null ||
          _place!.name != start.name ||
          _place!.lat != start.lat) {
        return;
      }
      if (n == null || n >= 3) break;
      final next = _bigger(p);
      if (next == null) break;
      p = next;
      setState(() {
        _place = p;
        _autoNote = tr('Plonk valgte {km} km – her er nok vejbilleder.', {
          'km': p.km,
        });
      });
      _moveMap();
    }
  }

  Place? _bigger(Place p) {
    final k = Place.radiusChoices.where((k) => k > p.km).firstOrNull;
    return k == null ? null : p.withKm(k);
  }

  static Future<List<Place>> _readRecent() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return (jsonDecode(prefs.getString('recent_places') ?? '[]') as List)
          .cast<Map<String, dynamic>>()
          .map(Place.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _remember(Place p) async {
    final list = [
      p,
      ..._recent.where((r) => r.name != p.name || r.detail != p.detail),
    ].take(5).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'recent_places',
      jsonEncode(list.map((r) => r.toJson()).toList()),
    );
  }

  /// "Vælg stedet": tjek, at der er vejbilleder nok, og gå tilbage.
  Future<void> _confirm() async {
    setState(() => _checking = true);
    var p = _place!;
    var found = await _check(p);
    // Har man skiftet størrelse imens, er det den nye, der gælder.
    while (mounted && _place != null && _key(_place!) != _key(p)) {
      p = _place!;
      found = await _check(p);
    }
    if (!mounted) return;
    setState(() => _checking = false);
    if (found == null || found >= 3) {
      await _remember(p);
      if (mounted) Navigator.pop(context, p);
      return;
    }
    final bigger = _bigger(p);
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Center(
          child: SizedBox.square(dimension: 84, child: Mascot(size: 84)),
        ),
        title: Text(tr('Her er for få vejbilleder')),
        content: Text(
          bigger == null
              ? tr(
                  'Plonk har traltet rundt omkring {name} og fandt næsten ingen vejbilleder. Prøv et andet sted.',
                  {'name': p.name},
                )
              : tr(
                  'Plonk har traltet rundt omkring {name} og fandt kun få vejbilleder inden for {km} km. Prøv et større område.',
                  {'name': p.name, 'km': p.km},
                ),
        ),
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bigger != null) ...[
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  child: Text(tr('Prøv {km} km', {'km': bigger.km})),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                child: Text(tr('Vælg et andet sted')),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == true && bigger != null) {
      _setKm(bigger.km);
      await _confirm();
    } else if (choice == false) {
      setState(() => _place = null);
      _focus.requestFocus();
    }
  }

  /// Status under størrelsesvalget: kigger, masser af billeder, eller for få.
  Widget _coverageStatus(Place p) {
    final k = _key(p);
    final known = _coverage.containsKey(k);
    final n = _coverage[k];
    final bigger = _bigger(p);
    Widget line(IconData icon, Color color, String text, {Widget? action}) =>
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(color: Kort.ink, fontSize: 15),
                    ),
                  ),
                ],
              ),
              // Knappen (fx "Prøv 30 km") under teksten – i fuld bredde.
              if (action != null) ...[const SizedBox(height: 8), action],
            ],
          ),
        );
    if (_failed.contains(k) && !_pending.containsKey(k)) {
      return line(
        Icons.cloud_off_rounded,
        Kort.inkSoft,
        tr('Plonk kunne ikke tjekke vejbillederne.'),
        action: OutlinedButton(
          onPressed: () {
            setState(() => _failed.remove(k));
            _check(p);
          },
          child: Text(tr('Prøv igen')),
        ),
      );
    }
    if (!known) {
      return line(
        Icons.travel_explore_rounded,
        Kort.inkSoft,
        tr('Plonk kigger efter vejbilleder …'),
      );
    }
    if (n == null || n >= 3) {
      return line(
        Icons.check_circle_rounded,
        const Color(0xFF2E7D4F),
        _autoNote ?? tr('Plonk fandt masser af vejbilleder her.'),
      );
    }
    return line(
      Icons.warning_amber_rounded,
      const Color(0xFFB5321F),
      tr('Her er for få vejbilleder inden for {km} km.', {'km': p.km}),
      action: bigger == null
          ? null
          : OutlinedButton(
              onPressed: () => _setKm(bigger.km),
              child: Text(tr('Prøv {km} km', {'km': bigger.km})),
            ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_place == null) _focus.requestFocus();
    if (_place != null) _check(_place!);
    _readRecent().then((r) {
      if (mounted) setState(() => _recent = r);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    setState(() {});
    if (q.trim().length < 2) {
      setState(() {
        _results = [];
        _error = null;
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() => _searching = true);
    try {
      final res = await PlaceSearch.search(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = res;
        _error = res.isEmpty
            ? tr('Ingen steder fundet. Prøv et andet navn.')
            : null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = [];
        _error = friendlyError(e);
      });
    } finally {
      if (mounted && seq == _seq) setState(() => _searching = false);
    }
  }

  void _choose(Place p) {
    _focus.unfocus();
    _query.clear();
    setState(() {
      _place = p;
      _results = [];
      _error = null;
    });
    _autoNote = null;
    _moveMap();
    _autoRadius(p);
  }

  void _setKm(int km) {
    setState(() {
      _place = _place!.withKm(km);
      _autoNote = null;
    });
    _moveMap();
    _check(_place!);
  }

  /// Zoom, så hele cirklen kan ses på kortet (ca. 200 px i diameter).
  static double _zoomFor(Place p) {
    final cos = math.cos(p.lat * math.pi / 180).abs().clamp(0.05, 1.0);
    final metersPerPx = p.km * 2 * 1000 * 1.25 / 200;
    return (math.log(156543 * cos / metersPerPx) / math.ln2).clamp(1.0, 16.0);
  }

  void _moveMap() {
    final p = _place;
    if (p == null) return;
    _map?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: LatLng(p.lat, p.lng), zoom: _zoomFor(p)),
      ),
    );
  }

  Widget _searchField() => TextField(
    controller: _query,
    focusNode: _focus,
    onChanged: _onChanged,
    onSubmitted: (q) {
      _debounce?.cancel();
      if (q.trim().length >= 2) _search(q);
    },
    textInputAction: TextInputAction.search,
    textCapitalization: TextCapitalization.words,
    decoration: InputDecoration(
      hintText: tr('Søg efter en by eller et sted'),
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: _searching
          ? const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
            )
          : _query.text.isEmpty
          ? null
          : IconButton(
              tooltip: tr('Ryd'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _query.clear();
                _onChanged('');
              },
            ),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.85),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Kort.ink, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Kort.ink.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
    ),
  );

  Widget _placeTile(Place p, {required VoidCallback onTap}) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          const Icon(Icons.place_outlined, color: Kort.pin),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Kort.ink,
                  ),
                ),
                if (p.detail.isNotEmpty)
                  Text(
                    p.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _resultList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_error != null)
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(_error!, style: TextStyle(color: Kort.inkSoft)),
          ),
        ),
      for (final p in _results) _placeTile(p, onTap: () => _choose(p)),
    ],
  );

  Widget _chosen(Place p) {
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Kort.ink, width: 1.5),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.white.withValues(alpha: 0.8),
          shape: cardShape,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 220,
                child: PlacePickerScreen.showMap
                    ? GoogleMap(
                        initialCameraPosition: CameraPosition(
                          target: LatLng(p.lat, p.lng),
                          zoom: _zoomFor(p),
                        ),
                        onMapCreated: (c) => _map = c,
                        circles: {
                          Circle(
                            circleId: const CircleId('omraade'),
                            center: LatLng(p.lat, p.lng),
                            radius: p.km * 1000.0,
                            strokeColor: Kort.pin,
                            strokeWidth: 2,
                            fillColor: Kort.pin.withValues(alpha: 0.12),
                          ),
                        },
                        zoomControlsEnabled: false,
                        myLocationButtonEnabled: false,
                        mapToolbarEnabled: false,
                        rotateGesturesEnabled: false,
                        tiltGesturesEnabled: false,
                      )
                    : Container(
                        color: Kort.water.withValues(alpha: 0.5),
                        alignment: Alignment.center,
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Kort.pin.withValues(alpha: 0.12),
                            border: Border.all(color: Kort.pin, width: 2),
                          ),
                          child: const Center(child: PinIcon(size: 34)),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Kort.ink,
                      ),
                    ),
                    if (p.detail.isNotEmpty)
                      Text(
                        p.detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          tr('Hvor stort et område?'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Kort.ink,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 16) / 3;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in Place.radiusChoices)
                  SizedBox(
                    width: w,
                    child: _KmButton(
                      km: k,
                      selected: k == p.km,
                      onTap: () => _setKm(k),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Text(
          tr(
            '{size} – billederne findes inden for {km} km fra {name}. Jo mindre område, jo sværere.',
            {'size': _sizeName(p.km), 'km': p.km, 'name': p.name},
          ),
          style: TextStyle(color: Kort.inkSoft, fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(
          tr('Pointene tilpasses området, så det er fair.'),
          style: TextStyle(color: Kort.inkSoft, fontSize: 15),
        ),
        const SizedBox(height: 12),
        _coverageStatus(p),
      ],
    );
  }

  void _try(String q) {
    _query.text = q;
    _query.selection = TextSelection.collapsed(offset: q.length);
    _onChanged(q);
    _debounce?.cancel();
    _search(q);
  }

  Widget _empty() => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_recent.isNotEmpty) ...[
          _Heading(tr('Senest')),
          const SizedBox(height: 6),
          for (final p in _recent) _placeTile(p, onTap: () => _choose(p)),
          const SizedBox(height: 20),
        ],
        const Center(child: Mascot(size: 100)),
        const SizedBox(height: 10),
        Text(
          tr('Skriv en by eller et sted – eller prøv et af disse:'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Kort.inkSoft, fontSize: 16),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in const ['Waterloo', 'Kyoto', 'Skagen', 'Rom'])
              ActionChip(
                label: Text(q),
                onPressed: () => _try(q),
                labelStyle: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Kort.ink,
                ),
                backgroundColor: Colors.white.withValues(alpha: 0.8),
                side: BorderSide(color: Kort.ink.withValues(alpha: 0.3)),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = _place;
    final searching = _query.text.trim().length >= 2;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Vælg et sted'))),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: _searchField(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (searching)
                        _resultList()
                      else if (p != null)
                        _chosen(p)
                      else
                        _empty(),
                    ],
                  ),
                ),
                if (p != null && !searching)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: FilledButton.icon(
                      onPressed: _checking ? null : _confirm,
                      icon: _checking
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.6,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 26),
                      label: Text(
                        _checking
                            ? tr('Leder efter billeder …')
                            : tr('Vælg stedet'),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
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

class _KmButton extends StatelessWidget {
  const _KmButton({
    required this.km,
    required this.selected,
    required this.onTap,
  });
  final int km;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? Kort.ink : Colors.white.withValues(alpha: 0.7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? Kort.ink : Kort.ink.withValues(alpha: 0.2),
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                '$km km',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? Kort.paper : Kort.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
