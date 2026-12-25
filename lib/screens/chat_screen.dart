import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../theme.dart';
import '../turns.dart';

/// Chatten med en eller flere venner. Den er den samme i alle jeres spil og
/// på vennelisten. [game] er spillet, man kom fra (så de andre i spillet ser
/// beskeden med det samme).
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.withUids,
    required this.title,
    this.game,
    this.onSent,
    this.initial = const [],
  });

  final List<String> withUids;
  final String title;
  final TurnRef? game;
  final VoidCallback? onSent;
  final List<ChatMessage> initial;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _sending = false;
  Set<String> _blocked = {};
  String? _me;
  late List<ChatMessage> _messages = widget.initial;
  Timer? _poll;
  String? _error;

  String get _key => chatKey([...widget.withUids, ?_me]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FriendsApi.blocked().then((b) {
      if (mounted) setState(() => _blocked = b);
    });
    ChatApi.myId().then((id) {
      if (!mounted) return;
      setState(() => _me = id);
      _load();
    });
    // Mens chatten er åben, kigger vi efter nye beskeder.
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (_me == null) return;
    try {
      final list = await ChatApi.read(widget.withUids);
      if (!mounted) return;
      setState(() {
        _messages = list;
        _error = null;
      });
      if (list.isNotEmpty) ChatRead.markRead(_key, list.last.id);
    } catch (e) {
      if (mounted && _messages.isEmpty) {
        setState(() => _error = friendlyError(e));
      }
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final game = widget.game;
      if (game != null) {
        await TurnApi.chat(game, t);
      } else {
        await ChatApi.send(widget.withUids, t);
      }
      if (!mounted) return;
      _text.clear();
      widget.onSent?.call();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _options(ChatMessage m) async {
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
            ListTile(
              leading: const Icon(Icons.block_rounded),
              title: Text(tr('Bloker {name}', {'name': m.name})),
              subtitle: Text(
                tr('Du ser ikke flere beskeder fra {name}.', {'name': m.name}),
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
        await ChatApi.report(widget.withUids, m.id);
        messenger.showSnackBar(
          SnackBar(content: Text(tr('Tak. Beskeden er anmeldt.'))),
        );
      } else if (choice == 'block') {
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
        final b = await FriendsApi.block(m.from, name: m.name);
        if (!mounted) return;
        setState(() => _blocked = b);
        messenger.showSnackBar(
          SnackBar(
            content: Text(tr('{name} er blokeret.', {'name': m.name})),
            action: SnackBarAction(
              label: tr('Fortryd'),
              onPressed: () async {
                final b = await FriendsApi.block(m.from, block: false);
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
    final now = DateTime.now();
    final clock = '${two(l.hour)}.${two(l.minute)}';
    if (l.year == now.year && l.month == now.month && l.day == now.day) {
      return clock;
    }
    return '${l.day}/${l.month} $clock';
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages
        .where((m) => !_blocked.contains(m.from))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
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
                      mine: m.from == _me,
                      time: _time(m.at),
                      onLongPress: m.from == _me ? null : () => _options(m),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _error ??
                          (messages.isEmpty
                              ? tr(
                                  'Skriv til din ven. Chatten følger med fra spil til spil, og kun I kan se den. Hold en god tone – tryk længe på en besked for at anmelde den eller blokere afsenderen.',
                                )
                              : tr(
                                  'Kun I kan se chatten. Tryk længe på en besked for at anmelde den eller blokere afsenderen.',
                                )),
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
  final ChatMessage message;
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
