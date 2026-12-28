import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../chat_live.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../mascot.dart';
import '../theme.dart';
import '../turns.dart';

/// Vælger et billede fra kameraet eller fotoalbummet. Kan skiftes i tests.
Future<XFile?> Function(ImageSource source) pickChatImage = (source) =>
    ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 82,
      requestFullMetadata: false,
    );

/// En besked, der er ved at blive sendt (eller ikke kunne sendes).
class _Pending {
  _Pending({this.text, this.bytes, this.width = 0, this.height = 0})
    : at = DateTime.now(),
      key = UniqueKey();
  final String? text;
  final Uint8List? bytes;
  final int width;
  final int height;
  final DateTime at;
  final Key key;
  bool failed = false;
}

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
  Set<String> _blocked = {};
  String? _me;
  Map<String, String> _headers = const {};
  late List<ChatMessage> _messages = widget.initial;
  final List<_Pending> _pending = [];
  Timer? _poll;
  String? _error;
  ChatLive? _live;
  var _ticks = 0;

  /// Dem, der skriver lige nu (navn), og et løbenummer for hvert "skriver".
  final Map<String, ({String name, int seq})> _typing = {};
  var _typingSeq = 0;

  String get _key => chatKey([...widget.withUids, ?_me]);
  bool get _group => widget.withUids.length > 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FriendsApi.blocked().then((b) {
      if (mounted) setState(() => _blocked = b);
    });
    ChatApi.imageHeaders(widget.withUids).then((h) {
      if (mounted) setState(() => _headers = h);
    });
    ChatApi.myId().then((id) {
      if (!mounted) return;
      setState(() => _me = id);
      _load();
    });
    // Live: nye beskeder og "skriver …" med det samme.
    _live = ChatLive(widget.withUids, onMessage: _load, onTyping: _onTyping)
      ..start();
    _text.addListener(_onText);
    // Uden live-forbindelse kigger vi selv efter nye beskeder (ellers sjældnere).
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      _ticks++;
      if (_live?.connected != true || _ticks % 5 == 0) _load();
    });
  }

  void _onText() {
    if (_text.text.trim().isEmpty) {
      _live?.stoppedTyping();
    } else {
      _live?.typing();
    }
  }

  void _onTyping(String from, String name, bool typing) {
    if (!mounted || from == _me) return;
    setState(() {
      if (typing && !_blocked.contains(from)) {
        final seq = ++_typingSeq;
        _typing[from] = (name: name, seq: seq);
        // Hører vi ikke mere inden længe, er vedkommende nok holdt op.
        Timer(const Duration(seconds: 6), () {
          if (mounted && _typing[from]?.seq == seq) {
            setState(() => _typing.remove(from));
          }
        });
      } else {
        _typing.remove(from);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _live?.stop();
    _text.removeListener(_onText);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _live?.start();
      _load();
    } else if (state == AppLifecycleState.paused) {
      _live?.stop();
    }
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

  // ------------------------------------------------------------- at sende

  void _sendText() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    _live?.stoppedTyping();
    final p = _Pending(text: t);
    setState(() => _pending.add(p));
    _deliver(p);
  }

  Future<void> _deliver(_Pending p) async {
    setState(() => p.failed = false);
    try {
      final game = widget.game;
      if (p.bytes != null) {
        await ChatApi.sendImage(
          widget.withUids,
          p.bytes!,
          width: p.width,
          height: p.height,
          game: game?.code,
        );
      } else if (game != null) {
        await TurnApi.chat(game, p.text!);
      } else {
        await ChatApi.send(widget.withUids, p.text!);
      }
      widget.onSent?.call();
      await _load();
      if (mounted) setState(() => _pending.remove(p));
    } catch (e) {
      if (!mounted) return;
      setState(() => p.failed = true);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    XFile? file;
    try {
      file = await pickChatImage(source);
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            source == ImageSource.camera
                ? tr(
                    'Plonkadonk må ikke bruge kameraet. Det kan du ændre under Indstillinger.',
                  )
                : tr(
                    'Plonkadonk må ikke se dine fotos. Det kan du ændre under Indstillinger.',
                  ),
          ),
        ),
      );
      return;
    }
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    var w = 0, h = 0;
    try {
      final img = await decodeImageFromList(bytes);
      w = img.width;
      h = img.height;
      img.dispose();
    } catch (_) {}
    if (!mounted) return;
    final p = _Pending(bytes: bytes, width: w, height: h);
    setState(() => _pending.add(p));
    _deliver(p);
  }

  // ------------------------------------------------------------- tryk længe

  Future<void> _options(ChatMessage m) async {
    final mine = m.from == _me;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Kort.paper,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.text.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(tr('Kopiér')),
                onTap: () => Navigator.of(context).pop('copy'),
              ),
            if (!mine) ...[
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
                  tr('Du ser ikke flere beskeder fra {name}.', {
                    'name': m.name,
                  }),
                ),
                onTap: () => Navigator.of(context).pop('block'),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (choice == 'copy') {
        await Clipboard.setData(ClipboardData(text: m.text));
        messenger.showSnackBar(SnackBar(content: Text(tr('Kopieret.'))));
      } else if (choice == 'report') {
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

  void _openImage(ChatImage img) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, _, _) =>
            _ImageViewer(url: ChatApi.imageUrl(img.id), headers: _headers),
        transitionsBuilder: (_, a, _, child) =>
            FadeTransition(opacity: a, child: child),
      ),
    );
  }

  // ------------------------------------------------------------- tegning

  @override
  Widget build(BuildContext context) {
    final messages = _messages
        .where((m) => !_blocked.contains(m.from))
        .toList();
    // Alt i tidsorden: serverens beskeder og så dem, der er ved at blive sendt.
    final rows = <Widget>[];
    final all = <({ChatMessage? m, _Pending? p, String from, DateTime at})>[
      for (final m in messages) (m: m, p: null, from: m.from, at: m.at),
      for (final p in _pending) (m: null, p: p, from: _me ?? '', at: p.at),
    ];
    for (var i = 0; i < all.length; i++) {
      final e = all[i];
      final prev = i > 0 ? all[i - 1] : null;
      final next = i < all.length - 1 ? all[i + 1] : null;
      final newDay = prev == null || !_sameDay(prev.at, e.at);
      bool joins(DateTime a, DateTime b) =>
          b.difference(a).inMinutes.abs() < 5 && _sameDay(a, b);
      final first = newDay || prev.from != e.from || !joins(prev.at, e.at);
      final last = next == null || next.from != e.from || !joins(e.at, next.at);
      if (newDay) rows.add(_DayLabel(_day(e.at)));
      if (e.m?.bot == true) {
        rows.add(_PlonkRow(key: ValueKey('m${e.m!.id}'), text: e.m!.text));
        continue;
      }
      final mine = e.from == _me;
      rows.add(
        _MessageRow(
          key: e.p?.key ?? ValueKey('m${e.m!.id}'),
          mine: mine,
          first: first,
          last: last,
          name: e.m?.name ?? '',
          showName: _group && !mine && first,
          showAvatar: _group && !mine,
          text: e.m?.text ?? e.p?.text ?? '',
          image: e.m?.image,
          localBytes: e.p?.bytes,
          localAspect: e.p == null || e.p!.width == 0
              ? null
              : (e.p!.width / e.p!.height).clamp(0.4, 2.5),
          headers: _headers,
          status: e.p == null
              ? (last ? _clock(e.at) : null)
              : e.p!.failed
              ? tr('Ikke sendt – tryk for at prøve igen')
              : tr('Sender …'),
          failed: e.p?.failed ?? false,
          onTap: e.p?.failed == true
              ? () => _deliver(e.p!)
              : e.m?.image != null
              ? () => _openImage(e.m!.image!)
              : null,
          onLongPress: e.m == null ? null : () => _options(e.m!),
        ),
      );
    }

    final typing = _typing.values
        .map((v) => v.name.isEmpty ? widget.title : v.name)
        .toList();
    if (typing.isNotEmpty) {
      rows.add(
        _TypingRow(
          key: const ValueKey('typing'),
          names: typing,
          avatar: _group,
        ),
      );
    }

    return Scaffold(
      backgroundColor: Kort.paper,
      appBar: AppBar(
        backgroundColor: Kort.paper,
        surfaceTintColor: Colors.transparent,
        titleSpacing: Navigator.of(context).canPop() ? 0 : 16,
        title: Row(
          children: [
            ChatAvatar(name: widget.title, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Kort.ink,
                    ),
                  ),
                  Text(
                    typing.isNotEmpty
                        ? tr('skriver …')
                        : tr('Kun I kan se chatten'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Kort.inkSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Kort.ink.withValues(alpha: 0.08)),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: rows.isEmpty
                  ? _Empty(error: _error, title: widget.title)
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        // Udfoldet Duo: chatten bliver ikke en bred stribe.
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: ListView(
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          children: rows.reversed.toList(),
                        ),
                      ),
                    ),
            ),
            _Composer(
              controller: _text,
              focus: _focus,
              onSend: _sendText,
              onPhoto: () => _pickImage(ImageSource.gallery),
              onCamera: () => _pickImage(ImageSource.camera),
            ),
          ],
        ),
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _clock(DateTime t) {
    final l = t.toLocal();
    return '${_two(l.hour)}.${_two(l.minute)}';
  }

  String _day(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(l.year, l.month, l.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return tr('I dag');
    if (diff == 1) return tr('I går');
    if (diff < 7) return weekdayName(l.weekday);
    return '${l.day}. ${monthName(l.month)}${l.year == now.year ? '' : ' ${l.year}'}';
  }
}

/// Ugedagens navn.
String weekdayName(int weekday) => [
  tr('Mandag'),
  tr('Tirsdag'),
  tr('Onsdag'),
  tr('Torsdag'),
  tr('Fredag'),
  tr('Lørdag'),
  tr('Søndag'),
][weekday - 1];

/// Månedens navn (med lille).
String monthName(int month) => [
  tr('januar'),
  tr('februar'),
  tr('marts'),
  tr('april'),
  tr('maj'),
  tr('juni'),
  tr('juli'),
  tr('august'),
  tr('september'),
  tr('oktober'),
  tr('november'),
  tr('december'),
][month - 1];

/// Er beskeden kun en til tre emoji? Så vises de store uden boble.
bool emojiOnly(String text) {
  final t = text.trim();
  if (t.isEmpty || t.characters.length > 3) return false;
  var picture = false;
  for (final r in t.runes) {
    if (r == 0x20 || r == 0x200d || r == 0xfe0f) continue;
    final emoji =
        r >= 0x1f000 ||
        (r >= 0x2190 && r <= 0x2bff) ||
        r == 0x3030 ||
        r == 0x303d ||
        r == 0x00a9 ||
        r == 0x00ae ||
        r == 0x203c ||
        r == 0x2049 ||
        r == 0x2122 ||
        r == 0x2139;
    if (!emoji) return false;
    picture = true;
  }
  return picture;
}

// -------------------------------------------------------------- byggeklodser

/// En rund cirkel med forbogstavet, i en farve der følger navnet.
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({super.key, required this.name, this.size = 30});
  final String name;
  final double size;

  static const _colors = [
    Kort.ink,
    Kort.pin,
    Color(0xFF3F7D5C),
    Color(0xFF8A5A2B),
    Color(0xFF4F6FA8),
    Color(0xFF8B4C7A),
  ];

  @override
  Widget build(BuildContext context) {
    final t = name.trim();
    final c = _colors[t.codeUnits.fold(0, (a, b) => a + b) % _colors.length];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        child: Text(
          t.isEmpty ? '?' : t.characters.first.toUpperCase(),
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.45,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Plonk siger noget i chatten – fx når nogen har skrevet grimt.
class _PlonkRow extends StatelessWidget {
  const _PlonkRow({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width.clamp(0, 720).toDouble();
    return Semantics(
      label: tr('Plonk siger: {text}', {'text': text}),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.86),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Mascot(size: 44, holdingPin: false),
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4D6),
                      border: Border.all(color: Kort.ink, width: 1.5),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(18),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                        bottomLeft: Radius.circular(4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Plonk',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Kort.pin,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.3,
                            color: Kort.ink,
                          ),
                        ),
                      ],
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

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Kort.ink.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Kort.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.error, required this.title});
  final String? error;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Mascot(size: 110),
              const SizedBox(height: 16),
              Text(
                error ?? tr('Sig hej til {name}', {'name': title}),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Kort.ink,
                ),
              ),
              if (error == null) ...[
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Chatten følger med fra spil til spil, og kun I kan se den. Send en besked eller et billede. Tryk længe på en besked for at anmelde den eller blokere afsenderen.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: Kort.inkSoft,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Én besked: boble, billede eller store emoji – grupperet med naboerne.
class _MessageRow extends StatelessWidget {
  const _MessageRow({
    super.key,
    required this.mine,
    required this.first,
    required this.last,
    required this.name,
    required this.showName,
    required this.showAvatar,
    required this.text,
    required this.headers,
    this.image,
    this.localBytes,
    this.localAspect,
    this.status,
    this.failed = false,
    this.onTap,
    this.onLongPress,
  });

  final bool mine;
  final bool first;
  final bool last;
  final String name;
  final bool showName;
  final bool showAvatar;
  final String text;
  final ChatImage? image;
  final Uint8List? localBytes;
  final double? localAspect;
  final Map<String, String> headers;
  final String? status;
  final bool failed;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width.clamp(0, 720).toDouble();
    final maxBubble = width * 0.74;
    const big = Radius.circular(20);
    const small = Radius.circular(6);
    // Hjørnet mod afsenderens side er spidst, hvor beskederne hænger sammen.
    final radius = BorderRadius.only(
      topLeft: !mine && !first ? small : big,
      bottomLeft: !mine && !last ? small : big,
      topRight: mine && !first ? small : big,
      bottomRight: mine && !last ? small : big,
    );
    final isImage = image != null || localBytes != null;
    final emoji = !isImage && emojiOnly(text);

    Widget content;
    if (isImage) {
      content = ClipRRect(
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxBubble.clamp(0, 300),
            maxHeight: 360,
          ),
          child: AspectRatio(
            aspectRatio: localAspect ?? image?.aspect ?? 4 / 3,
            child: localBytes != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(localBytes!, fit: BoxFit.cover),
                      if (!failed)
                        Container(
                          color: Colors.black26,
                          alignment: Alignment.center,
                          child: const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  )
                : Image.network(
                    ChatApi.imageUrl(image!.id),
                    headers: headers,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    loadingBuilder: (_, child, progress) => progress == null
                        ? child
                        : Container(color: Kort.land.withValues(alpha: 0.6)),
                    errorBuilder: (_, _, _) => Container(
                      color: Kort.land.withValues(alpha: 0.6),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.broken_image_outlined,
                        color: Kort.inkSoft,
                      ),
                    ),
                  ),
          ),
        ),
      );
    } else if (emoji) {
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: const TextStyle(fontSize: 44, height: 1.15)),
      );
    } else {
      content = Container(
        constraints: BoxConstraints(maxWidth: maxBubble),
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
        decoration: BoxDecoration(
          color: mine ? Kort.ink : Colors.white,
          borderRadius: radius,
          border: mine
              ? null
              : Border.all(color: Kort.ink.withValues(alpha: 0.08)),
          boxShadow: mine
              ? null
              : [
                  BoxShadow(
                    color: Kort.ink.withValues(alpha: 0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Text(
          text,
          style: TextStyle(
            color: mine ? Colors.white : Kort.ink,
            fontSize: 17,
            height: 1.35,
          ),
        ),
      );
    }

    final bubble = Opacity(
      opacity: failed ? 0.55 : 1,
      child: Semantics(
        label: isImage
            ? (mine
                  ? tr('Dig: billede')
                  : tr('{name}: billede', {'name': name}))
            : (mine
                  ? tr('Dig: {text}', {'text': text})
                  : tr('{name}: {text}', {'name': name, 'text': text})),
        button: onTap != null,
        excludeSemantics: true,
        onLongPressHint: onLongPress == null
            ? null
            : (mine ? tr('Kopiér') : tr('Anmeld eller bloker')),
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          child: content,
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: first ? 10 : 2),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (showName)
            Padding(
              padding: const EdgeInsets.only(left: 52, bottom: 3),
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Kort.inkSoft,
                ),
              ),
            ),
          Row(
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showAvatar) ...[
                SizedBox(
                  width: 34,
                  child: last ? ChatAvatar(name: name) : null,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(child: bubble),
            ],
          ),
          if (status != null)
            Padding(
              padding: EdgeInsets.only(
                top: 4,
                left: showAvatar ? 46 : 6,
                right: 6,
              ),
              child: Text(
                status!,
                style: TextStyle(
                  fontSize: 12,
                  color: failed ? Kort.pin : Kort.inkSoft,
                  fontWeight: failed ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Maja skriver …": tre prikker i en boble.
class _TypingRow extends StatelessWidget {
  const _TypingRow({super.key, required this.names, required this.avatar});
  final List<String> names;
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    final who = trJoin(names);
    final label = names.length == 1
        ? tr('{name} skriver …', {'name': who})
        : tr('{names} skriver …', {'names': who});
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (avatar) ...[
              ChatAvatar(name: names.first),
              const SizedBox(width: 10),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Kort.ink.withValues(alpha: 0.08)),
              ),
              child: const _Dots(),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: Kort.inkSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tre prikker, der hopper efter hinanden (står stille, hvis telefonen
/// beder om færre animationer).
class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Transform.translate(
              offset: Offset(0, -4 * _bounce((_c.value - i * 0.16) % 1)),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Kort.inkSoft.withValues(
                    alpha: 0.45 + 0.55 * _bounce((_c.value - i * 0.16) % 1),
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 0 → 1 → 0 i den første tredjedel, så stille.
  static double _bounce(double t) {
    if (t > 0.34) return 0;
    final x = t / 0.34;
    return x < 0.5 ? x * 2 : (1 - x) * 2;
  }
}

/// Skrivefeltet: billede, kamera og en rund send-knap, når der er tekst.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.onSend,
    required this.onPhoto,
    required this.onCamera,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onSend;
  final VoidCallback onPhoto;
  final VoidCallback onCamera;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Kort.paper,
        border: Border(
          top: BorderSide(color: Kort.ink.withValues(alpha: 0.08)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: tr('Vælg et billede'),
                onPressed: onPhoto,
                icon: const Icon(Icons.photo_outlined, color: Kort.ink),
              ),
              IconButton(
                tooltip: tr('Tag et billede'),
                onPressed: onCamera,
                icon: const Icon(Icons.photo_camera_outlined, color: Kort.ink),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 46),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Kort.ink.withValues(alpha: 0.14)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          focusNode: focus,
                          maxLength: 280,
                          minLines: 1,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => onSend(),
                          style: const TextStyle(fontSize: 17, color: Kort.ink),
                          decoration: InputDecoration(
                            hintText: tr('Skriv en besked'),
                            counterText: '',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.fromLTRB(
                              16,
                              12,
                              8,
                              12,
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: controller,
                        builder: (context, v, _) {
                          final ready = v.text.trim().isNotEmpty;
                          return Padding(
                            padding: const EdgeInsets.all(4),
                            child: AnimatedScale(
                              scale: ready ? 1 : 0.6,
                              duration: const Duration(milliseconds: 160),
                              child: AnimatedOpacity(
                                opacity: ready ? 1 : 0,
                                duration: const Duration(milliseconds: 160),
                                child: IconButton.filled(
                                  tooltip: tr('Send'),
                                  onPressed: ready ? onSend : null,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Kort.pin,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(38, 38),
                                    fixedSize: const Size(38, 38),
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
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

/// Et billede i fuld skærm: knib for at zoome, træk ned eller tryk på krydset
/// for at lukke.
class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.url, required this.headers});
  final String url;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0).abs() > 600) {
                  Navigator.of(context).pop();
                }
              },
              child: InteractiveViewer(
                maxScale: 5,
                child: Center(
                  child: Image.network(
                    url,
                    headers: headers,
                    fit: BoxFit.contain,
                    loadingBuilder: (_, child, p) => p == null
                        ? child
                        : const CircularProgressIndicator(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filled(
                  tooltip: tr('Luk'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white24,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
