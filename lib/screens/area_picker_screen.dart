import '../l10n.dart';

import 'package:material_ui/material_ui.dart';

import '../areas.dart';
import '../theme.dart';

/// Vælg en eller flere kommuner og/eller postnumre at spille i.
class AreaPickerScreen extends StatefulWidget {
  const AreaPickerScreen({super.key, required this.initial});

  final List<Area> initial;

  @override
  State<AreaPickerScreen> createState() => _AreaPickerScreenState();
}

enum _Filter { all, kommuner, postnumre }

class _AreaPickerScreenState extends State<AreaPickerScreen> {
  late final List<Area> _selected = [...widget.initial];
  final _search = TextEditingController();
  List<Area>? _all;
  String? _error;
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    _load();
    _search.addListener(() => setState(() {}));
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final all = await AreaCatalog.load();
      if (mounted) {
        setState(() => _all = all);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = tr('Kunne ikke hente kommuner og postnumre.'));
      }
    }
  }

  List<Area> get _visible {
    final q = _search.text.trim().toLowerCase();
    return (_all ?? []).where((a) {
      if (_filter == _Filter.kommuner && !a.isKommune) return false;
      if (_filter == _Filter.postnumre && a.isKommune) return false;
      if (q.isEmpty) return true;
      return a.name.toLowerCase().contains(q);
    }).toList();
  }

  void _done() {
    FocusScope.of(context).unfocus();
    Navigator.pop(context, _selected);
  }

  void _toggle(Area a) {
    setState(() {
      if (_selected.contains(a)) {
        _selected.remove(a);
      } else if (_selected.length < maxAreas) {
        _selected.add(a);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Du kan højst vælge {n} områder.', {'n': maxAreas}),
            ),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final visible = _visible;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Vælg område')),
        actions: [
          if (_selected.isNotEmpty)
            TextButton(
              onPressed: () => setState(_selected.clear),
              child: Text(tr('Ryd')),
            ),
          TextButton(
            onPressed: _selected.isEmpty ? null : _done,
            child: Text(
              tr('Færdig'),
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    controller: _search,
                    autofocus: widget.initial.isEmpty,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      hintText: tr('Søg kommune, postnummer eller by'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _search.clear,
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<_Filter>(
                    segments: [
                      ButtonSegment(
                        value: _Filter.all,
                        label: Text(tr('Alle')),
                      ),
                      ButtonSegment(
                        value: _Filter.kommuner,
                        label: Text(tr('Kommuner')),
                      ),
                      ButtonSegment(
                        value: _Filter.postnumre,
                        label: Text(tr('Postnumre')),
                      ),
                    ],
                    selected: {_filter},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) =>
                        setState(() => _filter = s.first),
                  ),
                ),
                if (_selected.isNotEmpty)
                  SizedBox(
                    height: 56,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      children: [
                        for (final a in _selected)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: InputChip(
                              label: Text(a.name),
                              onDeleted: () => _toggle(a),
                              backgroundColor: Kort.ink,
                              labelStyle: const TextStyle(
                                color: Kort.paper,
                                fontWeight: FontWeight.w600,
                              ),
                              deleteIconColor: Kort.paper,
                              side: BorderSide.none,
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Expanded(
                  child: _all == null
                      ? Center(
                          child: _error == null
                              ? const CircularProgressIndicator()
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(_error!),
                                    const SizedBox(height: 12),
                                    FilledButton(
                                      onPressed: _load,
                                      child: Text(tr('Prøv igen')),
                                    ),
                                  ],
                                ),
                        )
                      : ListView.builder(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: visible.length,
                          itemBuilder: (context, i) {
                            final a = visible[i];
                            final on = _selected.contains(a);
                            return ListTile(
                              leading: Icon(
                                a.isKommune
                                    ? Icons.account_balance_rounded
                                    : Icons.markunread_mailbox_rounded,
                                color: on ? accent : Kort.inkSoft,
                              ),
                              title: Text(a.name),
                              trailing: Icon(
                                on
                                    ? Icons.check_circle_rounded
                                    : Icons.add_circle_outline_rounded,
                                color: on
                                    ? accent
                                    : Kort.ink.withValues(alpha: 0.35),
                              ),
                              onTap: () => _toggle(a),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _selected.isEmpty ? null : _done,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              _selected.isEmpty
                  ? tr('Vælg mindst ét område')
                  : _selected.length == 1
                  ? tr('Brug {name}', {'name': _selected.first.name})
                  : tr('Brug {n} områder', {'n': _selected.length}),
            ),
          ),
        ),
      ),
    );
  }
}
