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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          children: [
            Icon(
              Icons.travel_explore,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 8),
            Text(
              'GeoGæt',
              textAlign: TextAlign.center,
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Hvor i verden er du?',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: 20,
              decoration: const InputDecoration(
                labelText: 'Dit navn',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 8),
            Text('Hvor skal vi spille?', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                for (final r in regions)
                  ButtonSegment(value: r.id, label: Text(r.label)),
              ],
              selected: {_region},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _region = s.first),
            ),
            const SizedBox(height: 32),
            _BigButton(
              icon: Icons.person_outline,
              label: 'Spil alene',
              onPressed: _solo,
            ),
            _BigButton(
              icon: Icons.group_add,
              label: 'Opret spil med venner',
              onPressed: _friends,
            ),
            _BigButton(
              icon: Icons.login,
              label: 'Deltag med kode',
              onPressed: _join,
              tonal: true,
            ),
            _BigButton(
              icon: Icons.public,
              label: 'Find tilfældige modspillere',
              onPressed: _random,
              tonal: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.tonal = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.titleMedium,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: tonal
          ? FilledButton.tonalIcon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
              style: style,
            )
          : FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
              style: style,
            ),
    );
  }
}
