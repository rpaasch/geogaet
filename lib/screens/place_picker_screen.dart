part of 'home_screen.dart';

/// "Hvor som helst": søg efter et sted i hele verden og vælg, hvor stort et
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

  @override
  void initState() {
    super.initState();
    if (_place == null) _focus.requestFocus();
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
        _error = '$e'.replaceFirst('Exception: ', '');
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
    _moveMap();
  }

  void _setKm(int km) {
    setState(() => _place = _place!.withKm(km));
    _moveMap();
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

  Widget _resultList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(_error!, style: TextStyle(color: Kort.inkSoft)),
        ),
      for (final p in _results)
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _choose(p),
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
        ),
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
          tr('Hvor mange km fra {name}?', {'name': p.name}),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Kort.ink,
          ),
        ),
        const SizedBox(height: 8),
        _Segmented<int>(
          values: Place.radiusChoices,
          selected: p.km,
          label: (v) => '$v',
          onSelected: _setKm,
        ),
        const SizedBox(height: 10),
        Text(
          tr(
            'Street View findes ikke alle steder. Bliver der for få billeder, så vælg et større område.',
          ),
          style: TextStyle(color: Kort.inkSoft, fontSize: 14),
        ),
      ],
    );
  }

  Widget _empty() => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Column(
      children: [
        const Mascot(size: 110),
        const SizedBox(height: 12),
        Text(
          tr('Skriv fx Waterloo, Kyoto eller Skagen.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: Kort.inkSoft, fontSize: 16),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = _place;
    final searching = _query.text.trim().length >= 2;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Hvor som helst'))),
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
                      onPressed: () => Navigator.pop(context, p),
                      icon: const Icon(Icons.check_rounded, size: 26),
                      label: Text(tr('Spil her')),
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
