import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../game_client.dart';
import 'game_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _name = TextEditingController();
  String _region = 'dk';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      setState(() {
        _name.text = prefs.getString('name') ?? '';
        _region = prefs.getString('region') ?? 'dk';
      });
    });
  }

  Future<GameClient?> _client() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Skriv dit navn først.')));
      return null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name);
    await prefs.setString('region', _region);
    return GameClient(name: name, regionId: _region);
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

  Future<void> _random() async {
    final c = await _client();
    if (c == null) return;
    _open(c);
    c.findOpponents();
  }

  Future<void> _join() async {
    final c = await _client();
    if (c == null || !mounted) return;
    final codeCtrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deltag med kode'),
        content: TextField(
          controller: codeCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
            LengthLimitingTextInputFormatter(5),
          ],
          style: const TextStyle(fontSize: 28, letterSpacing: 6),
          textAlign: TextAlign.center,
          decoration: const InputDecoration(hintText: 'ABC12'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annullér'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, codeCtrl.text),
            child: const Text('Deltag'),
          ),
        ],
      ),
    );
    if (code == null || code.trim().length < 4) {
      c.dispose();
      return;
    }
    _open(c);
    c.joinRoom(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B2A33), Color(0xFF0A1418)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              // Holder layoutet samlet på store skærme (iPhone Duo indvendigt, tablets).
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
                children: [
                  const _Hero(),
                  const SizedBox(height: 36),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    inputFormatters: [LengthLimitingTextInputFormatter(20)],
                    style: theme.textTheme.titleMedium,
                    decoration: InputDecoration(
                      hintText: 'Dit navn',
                      prefixIcon: const Icon(Icons.person_rounded),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'HVOR SKAL VI SPILLE?',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 1.6,
                      color: Colors.white60,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 2.6,
                    children: [
                      for (final r in regions)
                        _RegionTile(
                          region: r,
                          selected: r.id == _region,
                          onTap: () => setState(() => _region = r.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _PrimaryButton(
                    icon: Icons.play_arrow_rounded,
                    label: 'Spil alene',
                    onPressed: _solo,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _SecondaryButton(
                          icon: Icons.group_add_rounded,
                          label: 'Med venner',
                          onPressed: _friends,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _SecondaryButton(
                          icon: Icons.tag_rounded,
                          label: 'Har en kode',
                          onPressed: _join,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _SecondaryButton(
                    icon: Icons.public_rounded,
                    label: 'Find tilfældige modspillere',
                    onPressed: _random,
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

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return Column(
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                accent.withValues(alpha: 0.35),
                accent.withValues(alpha: 0.0),
              ],
            ),
          ),
          child: Icon(Icons.travel_explore_rounded, size: 56, color: accent),
        ),
        const SizedBox(height: 12),
        Text(
          'GeoGæt',
          style: theme.textTheme.displayMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Hvor i verden er du?',
          style: theme.textTheme.titleMedium?.copyWith(color: Colors.white70),
        ),
      ],
    );
  }
}

class _RegionTile extends StatelessWidget {
  const _RegionTile({
    required this.region,
    required this.selected,
    required this.onTap,
  });

  final RegionInfo region;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.18)
          : Colors.white.withValues(alpha: 0.05),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? accent : Colors.transparent,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Text(region.flag, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  region.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: Colors.white,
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

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 28),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(60),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        foregroundColor: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: 0.04),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}
