import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../theme.dart';
import '../turns.dart';

/// Hvor langt man har læst chatten i et spil (til "ulæste").
class ChatRead {
  static String _key(String code) => 'chat_read_$code';

  static Future<int> lastRead(String code) async =>
      (await SharedPreferences.getInstance()).getInt(_key(code)) ?? 0;

  static Future<void> markRead(String code, int id) async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt(_key(code)) ?? 0) < id) {
      await prefs.setInt(_key(code), id);
    }
  }

  /// Ulæste beskeder fra de andre.
  static int unread(TurnState s, int lastRead, Set<String> blocked) => s.chat
      .where((m) => m.id > lastRead && m.from != s.me)
      .where((m) => !blocked.contains(_uidOf(s, m.from)))
      .length;
}

String? _uidOf(TurnState s, String playerId) {
  for (final p in s.players) {
    if (p.id == playerId) return p.uid;
  }
  return null;
}

/// Chatten i ét spil. Kun dem, der er med i spillet, kan læse og skrive.
/// [state] opdateres udefra (live), [onState] får det nye spil efter en besked.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.ref,
    required this.state,
    required this.onState,
  });

  final TurnRef ref;
  final ValueNotifier<TurnState?> state;
  final void Function(TurnState s) onState;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _sending = false;
  Set<String> _blocked = {};

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_changed);
    FriendsApi.blocked().then((b) {
      if (mounted) setState(() => _blocked = b);
    });
    _markRead();
  }

  @override
  void dispose() {
    widget.state.removeListener(_changed);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _markRead();
  }

  void _markRead() {
    final s = widget.state.value;
    if (s != null && s.chat.isNotEmpty) {
      ChatRead.markRead(widget.ref.code, s.chat.last.id);
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final s = await TurnApi.chat(widget.ref, t);
      if (!mounted) return;
      _text.clear();
      widget.onState(s);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _options(TurnState s, TurnChat m) async {
    final uid = _uidOf(s, m.from);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: Text(tr('Anmeld besked')),
              subtitle: Text(tr('Beskeden sendes til Plonkadonk.')),
              onTap: () => Navigator.of(context).pop('report'),
            ),
            if (uid != null)
              ListTile(
                leading: const Icon(Icons.block_rounded),
                title: Text(tr('Bloker {name}', {'name': m.name})),
                subtitle: Text(
                  tr('Du ser ikke flere beskeder fra {name}.', {
                    'name': m.name,
                  }),
                ),
                onTap: () => Navigator.of(context).pop('block'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (choice == 'report') {
        await TurnApi.report(widget.ref, m.id);
        messenger.showSnackBar(
          SnackBar(content: Text(tr('Tak. Beskeden er anmeldt.'))),
        );
      } else if (choice == 'block' && uid != null) {
        // Blokering skal man ikke kunne komme til: spørg først.
        final sure = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('Bloker {name}?', {'name': m.name})),
            content: Text(
              tr(
                'Du ser ikke flere beskeder fra {name} i nogen spil og får ingen notifikationer om dem. Du kan fjerne blokeringen igen under Din profil.',
                {'name': m.name},
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(tr('Annullér')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(tr('Bloker')),
              ),
            ],
          ),
        );
        if (sure != true || !mounted) return;
        final b = await FriendsApi.block(uid, name: m.name);
        if (!mounted) return;
        setState(() => _blocked = b);
        messenger.showSnackBar(
          SnackBar(
            content: Text(tr('{name} er blokeret.', {'name': m.name})),
            action: SnackBarAction(
              label: tr('Fortryd'),
              onPressed: () async {
                final b = await FriendsApi.block(uid, block: false);
                if (mounted) setState(() => _blocked = b);
              },
            ),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  String _time(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.hour)}.${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state.value;
    final messages = s == null
        ? const <TurnChat>[]
        : s.chat.where((m) => !_blocked.contains(_uidOf(s, m.from))).toList();
    final canWrite = s != null && !s.players.any((p) => p.id == s.me && p.left);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Chat'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                children: [
                  for (final m in messages.reversed)
                    _Bubble(
                      message: m,
                      mine: m.from == s!.me,
                      time: _time(m.at),
                      onLongPress: m.from == s.me ? null : () => _options(s, m),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      messages.isEmpty
                          ? tr(
                              'Skriv til de andre i spillet. Kun dem, der er med, kan se chatten. Hold en god tone – tryk længe på en besked for at anmelde den eller blokere afsenderen.',
                            )
                          : tr(
                              'Kun dem i spillet kan se chatten. Tryk længe på en besked for at anmelde den eller blokere afsenderen.',
                            ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Kort.inkSoft,
                        fontSize: 15,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (canWrite)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        maxLength: 280,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: tr('Skriv en besked'),
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filled(
                      tooltip: tr('Send'),
                      onPressed: _sending ? null : _send,
                      icon: const Icon(Icons.send_rounded),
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

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.mine,
    required this.time,
    this.onLongPress,
  });
  final TurnChat message;
  final bool mine;
  final String time;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final bg = mine ? Kort.ink : Colors.white;
    final fg = mine ? Colors.white : Kort.ink;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            label: mine
                ? tr('Dig, {time}: {text}', {
                    'time': time,
                    'text': message.text,
                  })
                : tr('{name}, {time}: {text}', {
                    'name': message.name,
                    'time': time,
                    'text': message.text,
                  }),
            excludeSemantics: true,
            onLongPressHint: onLongPress == null
                ? null
                : tr('Anmeld eller bloker'),
            child: GestureDetector(
              onLongPress: onLongPress,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(mine ? 16 : 4),
                    bottomRight: Radius.circular(mine ? 4 : 16),
                  ),
                  border: mine
                      ? null
                      : Border.all(color: Kort.land, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!mine)
                      Text(
                        message.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: Kort.inkSoft,
                        ),
                      ),
                    Text(
                      message.text,
                      style: TextStyle(color: fg, fontSize: 17, height: 1.35),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      time,
                      style: TextStyle(
                        color: mine ? Colors.white70 : Kort.inkSoft,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
