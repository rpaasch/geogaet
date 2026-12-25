import '../l10n.dart';

import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../mascot.dart';
import '../theme.dart';
import 'chat_screen.dart';
import 'friends_board.dart';

/// Hvad man valgte på vennelisten.
sealed class FriendsAction {
  const FriendsAction();
}

/// Spil på skift mod en bestemt ven.
class PlayFriend extends FriendsAction {
  const PlayFriend(this.friend);
  final Friend friend;
}

/// Invitér en ny – åbner "Nyt spil" med Med venner valgt.
class InviteNew extends FriendsAction {
  const InviteNew();
}

/// Vennelisten – en genvej til spil med venner. Tryk på en ven for at spille
/// på skift mod dem, eller invitér en ny med et link.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.name});
  final String name;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  Profile? _p;
  String? _error;
  bool _editing = false;

  /// Venner med ulæste beskeder i chatten.
  Set<String> _unread = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await FriendsApi.profile(widget.name, updateName: true);
      if (mounted) setState(() => _p = p);
      final blocked = await FriendsApi.blocked();
      final unread = <String>{};
      for (final f in p.friends) {
        final last = f.lastChatId;
        if (last == null || f.lastChatFrom == p.id) continue;
        if (blocked.contains(f.lastChatFrom)) continue;
        if (last > await ChatRead.lastRead(chatKey([p.id, f.id]))) {
          unread.add(f.id);
        }
      }
      if (mounted) setState(() => _unread = unread);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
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
      if (mounted) {
        setState(() {
          _p = p;
          if (p.friends.isEmpty) _editing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  Future<void> _chat(Friend f) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(withUids: [f.id], title: f.name),
      ),
    );
    if (mounted) setState(() => _unread = {..._unread}..remove(f.id));
  }

  Widget _friendTile(Friend f) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white.withValues(alpha: 0.75),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Kort.ink, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _editing
              ? () => _remove(f)
              : () => Navigator.pop(context, PlayFriend(f)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Kort.land,
                  foregroundColor: Kort.ink,
                  child: Text(f.name.characters.first.toUpperCase()),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Kort.ink,
                        ),
                      ),
                      Text(
                        headToHeadText(f),
                        style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                      ),
                      if (f.lastPlayed != null)
                        Text(
                          lastPlayedText(f.lastPlayed),
                          style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                        ),
                    ],
                  ),
                ),
                if (_editing)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.person_remove_outlined,
                        color: Color(0xFFB5321F),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        tr('Fjern'),
                        style: const TextStyle(
                          color: Color(0xFFB5321F),
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                    ],
                  )
                else ...[
                  IconButton(
                    tooltip: _unread.contains(f.id)
                        ? tr('Chat med {name} – nye beskeder', {'name': f.name})
                        : tr('Chat med {name}', {'name': f.name}),
                    onPressed: () => _chat(f),
                    icon: Badge(
                      isLabelVisible: _unread.contains(f.id),
                      backgroundColor: Kort.pin,
                      child: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: Kort.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: Kort.ink, width: 1.5),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      tr('Spil'),
                      style: const TextStyle(
                        color: Kort.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final hasFriends = p != null && p.friends.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Venner')),
        actions: [
          if (hasFriends)
            TextButton(
              onPressed: () => setState(() => _editing = !_editing),
              child: Text(_editing ? tr('Færdig') : tr('Redigér')),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: p == null
                ? Center(
                    child: _error == null
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Mascot(size: 90),
                                const SizedBox(height: 12),
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 16),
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
                    children: [
                      if (!_editing) ...[
                        FilledButton.icon(
                          onPressed: () =>
                              Navigator.pop(context, const InviteNew()),
                          icon: const Icon(Icons.ios_share_rounded),
                          label: Text(tr('Invitér en ny')),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(54),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr(
                            'Når I har spillet sammen, kommer I på hinandens venneliste.',
                          ),
                          style: TextStyle(color: Kort.inkSoft, fontSize: 15),
                        ),
                        const SizedBox(height: 16),
                        if (hasFriends) ...[
                          FriendsBoard(
                            profile: p,
                            onChallenge: (f) =>
                                Navigator.pop(context, PlayFriend(f)),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ] else ...[
                        Text(
                          tr('Tryk på en ven for at fjerne dem.'),
                          style: TextStyle(color: Kort.inkSoft, fontSize: 15),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (hasFriends)
                        for (final f in p.friends) _friendTile(f)
                      else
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
        ),
      ),
    );
  }
}
