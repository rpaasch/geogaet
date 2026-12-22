import '../l10n.dart';

import 'package:material_ui/material_ui.dart';

import '../dialogs.dart';
import '../friends.dart';
import '../game_settings.dart';
import 'home_screen.dart';
import '../mascot.dart';
import '../theme.dart';

/// Vennelisten – her starter man spil på skift. Tryk på en ven for at spille
/// mod dem, eller invitér en ny ven med et link.
/// Returnerer (vennernes id'er, indstillinger), når et spil skal startes.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.name, required this.settings});
  final String name;
  final GameSettings settings;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  Profile? _p;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await FriendsApi.profile(widget.name, updateName: true);
      if (mounted) setState(() => _p = p);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Start et spil på skift – med en ven, eller uden (så får man et link at sende).
  Future<void> _play({Friend? friend}) async {
    final settings = await pickTurnSettings(
      context,
      widget.settings,
      title: friend == null
          ? tr('Invitér en ny ven')
          : tr('Spil mod {name}', {'name': friend.name}),
      button: friend == null ? tr('Start og invitér') : tr('Start spillet'),
    );
    if (settings == null || !mounted) return;
    Navigator.pop(context, (
      friend == null ? <String>[] : [friend.id],
      settings,
    ));
  }

  Future<void> _remove(Friend f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Fjern {name}?', {'name': f.name})),
        content: Text(tr('I forsvinder fra hinandens venneliste.')),
        actions: confirmActions(ctx, keep: tr('Behold'), destroy: tr('Fjern')),
      ),
    );
    if (ok != true) return;
    try {
      final p = await FriendsApi.removeFriend(widget.name, f.id);
      if (mounted) setState(() => _p = p);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Venner'))),
      body: SafeArea(
        top: false,
        child: p == null
            ? Center(
                child: _error == null
                    ? const BouncingMascot(size: 100)
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Mascot(size: 100, sad: 1),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () {
                                setState(() => _error = null);
                                _load();
                              },
                              child: Text(tr('Prøv igen')),
                            ),
                          ],
                        ),
                      ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  FilledButton.icon(
                    onPressed: () => _play(),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(tr('Invitér en ny ven')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'Når I har spillet sammen, står I på hinandens venneliste. Tryk på en ven for at starte et spil på skift.',
                    ),
                    style: TextStyle(color: Kort.inkSoft),
                  ),
                  const SizedBox(height: 20),
                  if (p.friends.isNotEmpty)
                    Text(
                      tr('Dine venner'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Kort.ink,
                      ),
                    ),
                  const SizedBox(height: 8),
                  for (final f in p.friends)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.75),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: Kort.ink, width: 1.5),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _play(friend: f),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: Kort.land,
                                  foregroundColor: Kort.ink,
                                  child: Text(
                                    f.name.characters.first.toUpperCase(),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        f.name,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          color: Kort.ink,
                                        ),
                                      ),
                                      Text(
                                        tr('Tryk for at spille'),
                                        style: TextStyle(
                                          color: Kort.inkSoft,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: tr('Fjern {name}', {'name': f.name}),
                                  icon: const Icon(
                                    Icons.person_remove_outlined,
                                    color: Kort.inkSoft,
                                  ),
                                  onPressed: () => _remove(f),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (p.friends.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Column(
                        children: [
                          const Mascot(size: 110),
                          const SizedBox(height: 10),
                          Text(
                            tr('Ingen venner endnu – send en invitation!'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Kort.inkSoft),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
