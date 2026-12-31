import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../mascot.dart';
import '../me_live.dart';
import '../theme.dart';
import 'chat_screen.dart';

/// Alle samtaler samlet ét sted: med hver ven og med grupper fra spil.
/// Nyeste øverst, ulæste med rødt.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.name});

  /// Ens eget navn (til profilen, når vennelisten hentes).
  final String name;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  List<ChatThread>? _threads;
  Map<String, int> _read = {};
  String? _me;
  String? _error;

  StreamSubscription<Map<String, dynamic>>? _live;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    _load();
    // En ny besked: listen opdateres med det samme.
    _live = MeLive.instance.events.listen((e) {
      if (e['type'] != 'chat' && e['type'] != 'ready') return;
      _soon?.cancel();
      _soon = Timer(const Duration(milliseconds: 60), _load);
    });
    MeLive.instance.start();
  }

  @override
  void dispose() {
    _live?.cancel();
    _soon?.cancel();
    MeLive.instance.stop();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final me = await ChatApi.myId();
      final list = await ChatApi.threads();
      final read = <String, int>{
        for (final t in list) t.key: await ChatRead.lastRead(t.key),
      };
      if (!mounted) return;
      setState(() {
        _me = me;
        _threads = list;
        _read = read;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  bool _unread(ChatThread t) {
    final l = t.last;
    return l != null && l.from != _me && l.id > (_read[t.key] ?? 0);
  }

  String _title(ChatThread t) => trJoin([for (final u in t.withUsers) u.name]);

  Future<void> _open(List<String> withUids, String title) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(withUids: withUids, title: title),
      ),
    );
    _load();
  }

  /// Ny samtale: vælg en ven.
  Future<void> _new() async {
    Profile p;
    try {
      p = await FriendsApi.profile(widget.name);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      return;
    }
    if (!mounted) return;
    final f = await showModalBottomSheet<Friend>(
      context: context,
      showDragHandle: true,
      backgroundColor: Kort.paper,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: p.friends.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                  child: Text(
                    tr(
                      'Du har ingen venner endnu. Spil med nogen, eller tilføj dem under Venner.',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, color: Kort.inkSoft),
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(
                        tr('Skriv til'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Kort.ink,
                        ),
                      ),
                    ),
                    for (final f in p.friends)
                      ListTile(
                        leading: ChatAvatar(name: f.name, size: 40),
                        title: Text(
                          f.name,
                          style: const TextStyle(fontSize: 18),
                        ),
                        onTap: () => Navigator.of(context).pop(f),
                      ),
                  ],
                ),
        ),
      ),
    );
    if (f != null && mounted) await _open([f.id], f.name);
  }

  String _when(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(DateTime(l.year, l.month, l.day)).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    if (days == 0) return '${two(l.hour)}.${two(l.minute)}';
    if (days == 1) return tr('I går');
    if (days < 7) return weekdayName(l.weekday);
    return '${l.day}/${l.month}';
  }

  @override
  Widget build(BuildContext context) {
    final list = _threads;
    return Scaffold(
      backgroundColor: Kort.paper,
      appBar: AppBar(
        backgroundColor: Kort.paper,
        surfaceTintColor: Colors.transparent,
        title: Text(tr('Samtaler')),
        actions: [
          IconButton(
            tooltip: tr('Ny samtale'),
            onPressed: _new,
            icon: const Icon(Icons.edit_square),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: list == null
            ? Center(
                child: _error == null
                    ? const BouncingMascot(size: 90)
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 17),
                        ),
                      ),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: list.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(32),
                        children: [
                          const SizedBox(height: 40),
                          const Center(child: Mascot(size: 110)),
                          const SizedBox(height: 16),
                          Text(
                            tr('Ingen samtaler endnu'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Kort.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tr(
                              'Skriv til en ven – samtalen følger med i jeres spil.',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              color: Kort.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Center(
                            child: FilledButton.icon(
                              onPressed: _new,
                              icon: const Icon(Icons.edit_square),
                              label: Text(tr('Ny samtale')),
                            ),
                          ),
                        ],
                      )
                    : Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: list.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              indent: 84,
                              color: Kort.ink.withValues(alpha: 0.08),
                            ),
                            itemBuilder: (context, i) => _row(list[i]),
                          ),
                        ),
                      ),
              ),
      ),
    );
  }

  Widget _row(ChatThread t) {
    final title = _title(t);
    final last = t.last;
    final unread = _unread(t);
    final preview = last == null
        ? tr('Ingen beskeder endnu')
        : '${last.from == _me
                  ? '${tr('Dig')}: '
                  : t.withUsers.length > 1
                  ? '${last.name}: '
                  : ''}'
              '${last.image != null ? tr('📷 Billede') : last.text}';
    return Semantics(
      button: true,
      label: [title, if (unread) tr('ny besked'), preview].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(t.withUids, title),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
          child: Row(
            children: [
              ChatAvatar(name: t.withUsers.first.name, size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: unread
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: Kort.ink,
                            ),
                          ),
                        ),
                        if (last != null)
                          Text(
                            _when(last.at),
                            style: TextStyle(
                              fontSize: 13,
                              color: unread ? Kort.pin : Kort.inkSoft,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.3,
                              color: unread ? Kort.ink : Kort.inkSoft,
                            ),
                          ),
                        ),
                        if (unread)
                          Container(
                            margin: const EdgeInsets.only(left: 10),
                            width: 12,
                            height: 12,
                            decoration: const BoxDecoration(
                              color: Kort.pin,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
