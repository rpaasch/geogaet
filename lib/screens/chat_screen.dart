import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../chat_live.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../mascot.dart';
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
  _Pending({this.text, this.bytes, this.width = 0, this.height = 0, this.reply})
    : at = DateTime.now(),
      key = UniqueKey();
  final String? text;
  final ChatReply? reply;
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

  /// Beskeden, man er ved at svare på.
  ChatMessage? _replyTo;

  /// Nøgler til beskederne, så man kan hoppe til den, der blev svaret på.
  final Map<int, GlobalKey> _rowKeys = {};

  /// Beskeden, der lige blev hoppet til (lyser kort op).
  int? _flash;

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
    _live = ChatLive(widget.withUids, onMessage: _onLive, onTyping: _onTyping)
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

  /// En ny besked fra live-forbindelsen: vis den med det samme, og hent så
  /// chatten i baggrunden (fx hvis filteret har rettet ældre beskeder).
  void _onLive(ChatMessage? m) {
    if (m != null && mounted && !_messages.any((x) => x.id == m.id)) {
      setState(() {
        _messages = [..._messages, m]..sort((a, b) => a.id.compareTo(b.id));
        if (m.from == _me && m.image == null) {
          final i = _pending.indexWhere(
            (p) => !p.failed && p.bytes == null && p.text != null,
          );
          if (i >= 0) _pending.removeAt(i);
        }
      });
      ChatRead.markRead(_key, m.id);
    }
    _load();
  }

  Future<void> _load() async {
    if (_me == null) return;
    try {
      final list = await ChatApi.read(widget.withUids);
      if (!mounted) return;
      setState(() {
        // Er en besked kommet live, mens vi hentede, beholdes den.
        final top = list.fold(0, (a, m) => m.id > a ? m.id : a);
        final have = {for (final m in list) m.id};
        _messages = [
          ...list,
          ..._messages.where((m) => m.id > top && !have.contains(m.id)),
        ];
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
    final reply = _replyTo;
    final p = _Pending(
      text: t,
      reply: reply == null ? null : ChatReply.of(reply),
    );
    setState(() {
      _pending.add(p);
      _replyTo = null;
    });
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
        await TurnApi.chat(game, p.text!, replyTo: p.reply?.id);
      } else {
        await ChatApi.send(widget.withUids, p.text!, replyTo: p.reply?.id);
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

  void _reply(ChatMessage m) {
    HapticFeedback.selectionClick();
    setState(() => _replyTo = m);
    _focus.requestFocus();
  }

  /// Hop til beskeden, der blev svaret på, og lys den kort op.
  void _jumpTo(int id) {
    final ctx = _rowKeys[id]?.currentContext;
    if (ctx == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Beskeden er for gammel til at blive vist.')),
        ),
      );
      return;
    }
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.4,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
    setState(() => _flash = id);
    Timer(const Duration(milliseconds: 1200), () {
      if (mounted && _flash == id) setState(() => _flash = null);
    });
  }

  /// Tryk længe: beskeden løftes frem, og en menu viser sig (som i Beskeder).
  Future<void> _options(ChatMessage m, Rect rect, Widget preview) async {
    final mine = m.from == _me;
    HapticFeedback.mediumImpact();
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Luk'),
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, _) => _MessageMenu(
        rect: rect,
        preview: preview,
        mine: mine,
        items: [
          if (!m.bot)
            (
              id: 'reply',
              label: tr('Svar'),
              icon: Icons.reply_rounded,
              red: false,
            ),
          if (m.text.isNotEmpty && m.image == null)
            (
              id: 'copy',
              label: tr('Kopiér'),
              icon: Icons.copy_rounded,
              red: false,
            ),
          if (!mine && !m.bot) ...[
            (
              id: 'report',
              label: tr('Anmeld besked'),
              icon: Icons.flag_outlined,
              red: false,
            ),
            (
              id: 'block',
              label: tr('Bloker {name}', {'name': m.name}),
              icon: Icons.block_rounded,
              red: true,
            ),
          ],
        ],
      ),
      transitionBuilder: (context, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    );
    if (!mounted || choice == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (choice == 'reply') {
        _reply(m);
      } else if (choice == 'copy') {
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

  Future<void> _attach() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          _AttachSheet(onPick: (s) => Navigator.of(context).pop(s)),
    );
    if (source != null) _pickImage(source);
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
    // "Leveret" står under ens seneste besked, hvis den er den nyeste.
    final lastMine = all.lastIndexWhere((e) => e.from == _me && e.m != null);
    for (var i = 0; i < all.length; i++) {
      final e = all[i];
      final prev = i > 0 ? all[i - 1] : null;
      final next = i < all.length - 1 ? all[i + 1] : null;
      // Tidspunkt i midten ved ny dag eller efter en times pause.
      final stamp =
          prev == null ||
          !_sameDay(prev.at, e.at) ||
          e.at.difference(prev.at).inMinutes >= 60;
      bool joins(DateTime a, DateTime b) =>
          b.difference(a).inMinutes.abs() < 3 && _sameDay(a, b);
      final nextStamp =
          next != null &&
          (!_sameDay(e.at, next.at) ||
              next.at.difference(e.at).inMinutes >= 60);
      final first = stamp || prev.from != e.from || !joins(prev.at, e.at);
      final last =
          next == null ||
          nextStamp ||
          next.from != e.from ||
          !joins(e.at, next.at) ||
          next.m?.reply != null ||
          next.p?.reply != null;
      if (stamp) rows.add(_TimeLabel(at: e.at, day: _day(e.at)));
      final m = e.m;
      final mine = e.from == _me && m?.bot != true;
      final key = m == null
          ? null
          : _rowKeys.putIfAbsent(m.id, () => GlobalKey());
      final reply = m?.reply ?? e.p?.reply;
      final row = _MessageRow(
        key: key ?? e.p!.key,
        mine: mine,
        bot: m?.bot ?? false,
        first: first,
        last: last,
        name: m?.name ?? '',
        showName: (_group || m?.bot == true) && !mine && first,
        showAvatar: (_group || m?.bot == true) && !mine,
        text: m?.text ?? e.p?.text ?? '',
        image: m?.image,
        localBytes: e.p?.bytes,
        localAspect: e.p == null || e.p!.width == 0
            ? null
            : (e.p!.width / e.p!.height).clamp(0.4, 2.5),
        headers: _headers,
        reply: reply,
        replyMine: reply != null && reply.from == _me,
        onReplyTap: reply == null ? null : () => _jumpTo(reply.id),
        flash: m != null && _flash == m.id,
        status: e.p != null
            ? (e.p!.failed ? tr('Ikke leveret') : tr('Sender …'))
            : (i == lastMine ? tr('Leveret') : null),
        failed: e.p?.failed ?? false,
        onTap: e.p?.failed == true
            ? () => _deliver(e.p!)
            : m?.image != null
            ? () => _openImage(m!.image!)
            : null,
        onLongPress: m == null
            ? null
            : (rect, preview) => _options(m, rect, preview),
      );
      rows.add(
        m == null || m.bot
            ? row
            : _SwipeToReply(
                key: ValueKey('s${m.id}'),
                onReply: () => _reply(m),
                child: row,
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

    final canPop = Navigator.of(context).canPop();
    return Theme(
      data: Theme.of(context).copyWith(
        textTheme: Theme.of(context).textTheme.apply(fontFamily: iosFont),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: iosFont),
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(92),
            child: _Header(
              title: widget.title,
              typing: typing.isNotEmpty,
              canPop: canPop,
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
                            child: SingleChildScrollView(
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: rows,
                              ),
                            ),
                          ),
                        ),
                ),
                _Composer(
                  controller: _text,
                  focus: _focus,
                  onSend: _sendText,
                  onAttach: _attach,
                  replyTo: _replyTo,
                  replyMine: _replyTo?.from == _me,
                  onCancelReply: () => setState(() => _replyTo = null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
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

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime t) {
  final l = t.toLocal();
  return '${_two(l.hour)}.${_two(l.minute)}';
}

/// Systemskriften på iPhone (SF), så chatten ligner Beskeder.
const iosFont = 'CupertinoSystemText';

/// Farverne fra Beskeder.
class IMsg {
  static const blue = Color(0xFF0A84FF);
  static const grey = Color(0xFFE9E9EB);
  static const text = Color(0xFF000000);
  static const meta = Color(0xFF8E8E93);
  static const line = Color(0xFFC6C6C8);
  static const field = Color(0xFFF2F2F7);
  static const red = Color(0xFFFF3B30);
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

/// En rund cirkel med forbogstavet (grå som kontakter i Beskeder).
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({super.key, required this.name, this.size = 30});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = name.trim();
    final parts = t.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : parts.length == 1
        ? parts.first.characters.first.toUpperCase()
        : (parts.first.characters.first + parts.last.characters.first)
              .toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFA5ABB8), Color(0xFF858994)],
          ),
        ),
        child: Text(
          initials,
          style: TextStyle(
            fontFamily: iosFont,
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: size * (initials.length > 1 ? 0.4 : 0.46),
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Toppen: tilbage-pil, billede og navn i midten (som i Beskeder).
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.typing,
    required this.canPop,
  });
  final String title;
  final bool typing;
  final bool canPop;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.only(top: top),
      decoration: const BoxDecoration(
        color: Color(0xFFF9F9F9),
        border: Border(bottom: BorderSide(color: IMsg.line, width: 0.5)),
      ),
      child: SizedBox(
        height: 92,
        child: Stack(
          children: [
            if (canPop)
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: tr('Tilbage'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: IMsg.blue,
                    size: 24,
                  ),
                ),
              ),
            Center(
              child: Semantics(
                header: true,
                label: typing ? tr('{name} skriver …', {'name': title}) : title,
                excludeSemantics: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ChatAvatar(name: title, size: 52),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.6,
                          ),
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: iosFont,
                              fontSize: 12,
                              color: IMsg.text,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: IMsg.meta,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "I dag 14.47" i midten, når der er gået et stykke tid.
class _TimeLabel extends StatelessWidget {
  const _TimeLabel({required this.at, required this.day});
  final DateTime at;
  final String day;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: day,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: ' ${_clock(at)}'),
          ],
        ),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontFamily: iosFont,
          fontSize: 11,
          color: IMsg.meta,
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
              const Mascot(size: 96),
              const SizedBox(height: 16),
              Text(
                error ?? tr('Sig hej til {name}', {'name': title}),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: iosFont,
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: IMsg.text,
                ),
              ),
              if (error == null) ...[
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Kun I kan se chatten, og den følger med fra spil til spil. Stryg en besked til højre for at svare på den. Tryk længe for flere muligheder.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: iosFont,
                    fontSize: 15,
                    height: 1.35,
                    color: IMsg.meta,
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

/// En taleboble med hale nederst mod afsenderens side.
class _BubblePainter extends CustomPainter {
  _BubblePainter({required this.color, required this.mine, required this.tail});
  final Color color;
  final bool mine;
  final bool tail;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = color;
    final r = (h / 2).clamp(0, 18).toDouble();
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(r)),
      paint,
    );
    if (!tail) return;
    // Halen: en lille bue, der stikker ud forneden.
    final p = Path();
    if (mine) {
      p
        ..moveTo(w - 8, h - 16)
        ..cubicTo(w - 7, h - 5, w - 3, h - 1, w + 5, h)
        ..cubicTo(w - 3, h + 1.5, w - 11, h - 1, w - 16, h - 5)
        ..close();
    } else {
      p
        ..moveTo(8, h - 16)
        ..cubicTo(7, h - 5, 3, h - 1, -5, h)
        ..cubicTo(3, h + 1.5, 11, h - 1, 16, h - 5)
        ..close();
    }
    canvas.drawPath(p, paint);
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.color != color || old.mine != mine || old.tail != tail;
}

/// Teksten i en boble (bruges også til forhåndsvisningen i menuen).
Widget _bubbleText(String text, bool mine, bool tail, {double maxWidth = 280}) {
  return CustomPaint(
    painter: _BubblePainter(
      color: mine ? IMsg.blue : IMsg.grey,
      mine: mine,
      tail: tail,
    ),
    child: Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.fromLTRB(13, 7, 13, 8),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: iosFont,
          color: mine ? Colors.white : IMsg.text,
          fontSize: 17,
          height: 1.25,
          letterSpacing: -0.2,
        ),
      ),
    ),
  );
}

/// Den besked, der svares på: en lille, blegere boble over svaret, med en
/// tynd streg ned til svaret.
class _QuotedBubble extends StatelessWidget {
  const _QuotedBubble({
    required this.reply,
    required this.quotedMine,
    required this.alignRight,
    required this.maxWidth,
    this.onTap,
  });
  final ChatReply reply;
  final bool quotedMine;
  final bool alignRight;
  final double maxWidth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = reply.image
        ? tr('Billede')
        : (reply.text.isEmpty ? '…' : reply.text);
    final quote = Container(
      constraints: BoxConstraints(maxWidth: maxWidth * 0.85),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (quotedMine ? IMsg.blue : IMsg.meta).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (reply.image) ...[
            const Icon(Icons.photo_outlined, size: 16, color: IMsg.meta),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: iosFont,
                fontSize: 15,
                height: 1.2,
                color: IMsg.meta,
              ),
            ),
          ),
        ],
      ),
    );
    final line = SizedBox(
      width: 14,
      child: CustomPaint(painter: _ThreadLine(right: alignRight)),
    );
    return Semantics(
      button: onTap != null,
      label: tr('Svar på {name}: {text}', {'name': reply.name, 'text': text}),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: alignRight
                ? [Flexible(child: quote), line]
                : [line, Flexible(child: quote)],
          ),
        ),
      ),
    );
  }
}

/// Den tynde, buede streg fra citatet ned til svaret.
class _ThreadLine extends CustomPainter {
  _ThreadLine({required this.right});
  final bool right;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = IMsg.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final y = size.height / 2;
    final p = Path();
    if (right) {
      p
        ..moveTo(0, y)
        ..quadraticBezierTo(size.width - 4, y, size.width - 4, y + 8)
        ..lineTo(size.width - 4, size.height + 4);
    } else {
      p
        ..moveTo(size.width, y)
        ..quadraticBezierTo(4, y, 4, y + 8)
        ..lineTo(4, size.height + 4);
    }
    canvas.drawPath(p, paint);
  }

  @override
  bool shouldRepaint(_ThreadLine old) => old.right != right;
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
    this.bot = false,
    this.image,
    this.localBytes,
    this.localAspect,
    this.reply,
    this.replyMine = false,
    this.onReplyTap,
    this.flash = false,
    this.status,
    this.failed = false,
    this.onTap,
    this.onLongPress,
  });

  final bool mine;
  final bool bot;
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
  final ChatReply? reply;
  final bool replyMine;
  final VoidCallback? onReplyTap;
  final bool flash;
  final String? status;
  final bool failed;
  final VoidCallback? onTap;
  final void Function(Rect rect, Widget preview)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width.clamp(0, 720).toDouble();
    final maxBubble = width * 0.72;
    final isImage = image != null || localBytes != null;
    final emoji = !isImage && emojiOnly(text);

    Widget content;
    if (isImage) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxBubble.clamp(0, 260),
            maxHeight: 340,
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
                            width: 26,
                            height: 26,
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
                    loadingBuilder: (_, child, progress) =>
                        progress == null ? child : Container(color: IMsg.grey),
                    errorBuilder: (_, _, _) => Container(
                      color: IMsg.grey,
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.broken_image_outlined,
                        color: IMsg.meta,
                      ),
                    ),
                  ),
          ),
        ),
      );
    } else if (emoji) {
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: const TextStyle(fontSize: 46, height: 1.15)),
      );
    } else {
      content = _bubbleText(text, mine, last, maxWidth: maxBubble);
    }

    final bubbleKey = GlobalKey();
    void longPress() {
      final box = bubbleKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || onLongPress == null) return;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      onLongPress!(rect, content);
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
        onLongPressHint: onLongPress == null ? null : tr('Flere muligheder'),
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress == null ? null : longPress,
          child: AnimatedScale(
            scale: flash ? 1.06 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: KeyedSubtree(key: bubbleKey, child: content),
          ),
        ),
      ),
    );

    // Plads til halen ude i siden.
    final sidePad = EdgeInsets.only(left: mine ? 0 : 6, right: mine ? 6 : 0);
    return Padding(
      padding: EdgeInsets.only(top: first ? 8 : 2),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (showName)
            Padding(
              padding: EdgeInsets.only(left: showAvatar ? 52 : 18, bottom: 2),
              child: Text(
                name,
                style: const TextStyle(
                  fontFamily: iosFont,
                  fontSize: 11,
                  color: IMsg.meta,
                ),
              ),
            ),
          if (reply != null)
            Padding(
              padding: EdgeInsets.only(
                left: mine ? 0 : (showAvatar ? 36 : 0),
                right: mine ? 6 : 0,
                bottom: 2,
              ),
              child: _QuotedBubble(
                reply: reply!,
                quotedMine: replyMine,
                alignRight: mine,
                maxWidth: maxBubble,
                onTap: onReplyTap,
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
                  width: 30,
                  child: last
                      ? (bot
                            ? const Mascot(size: 30, holdingPin: false)
                            : ChatAvatar(name: name))
                      : null,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Padding(padding: sidePad, child: bubble),
              ),
            ],
          ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.only(top: 3, right: 8, left: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    status!,
                    style: TextStyle(
                      fontFamily: iosFont,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: failed ? IMsg.red : IMsg.meta,
                    ),
                  ),
                  if (failed) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.error_rounded, size: 16, color: IMsg.red),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Stryg en besked til højre for at svare på den (som i Beskeder).
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({super.key, required this.child, required this.onReply});
  final Widget child;
  final VoidCallback onReply;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const _trigger = 56.0;
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(() => setState(() => _dx = _from * (1 - _back.value)));
  double _dx = 0, _from = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dx / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        _back.stop();
        // Det bliver tungere, jo længere man trækker.
        final next = (_dx + d.delta.dx * (_dx > _trigger ? 0.3 : 0.8)).clamp(
          0.0,
          96.0,
        );
        setState(() => _dx = next);
        if (!_armed && _dx >= _trigger) {
          _armed = true;
          HapticFeedback.selectionClick();
        } else if (_armed && _dx < _trigger) {
          _armed = false;
        }
      },
      onHorizontalDragEnd: (_) {
        if (_armed) widget.onReply();
        _armed = false;
        _from = _dx;
        _back.forward(from: 0);
      },
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 0)
            Positioned(
              left: 4,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.6 + 0.4 * progress,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: IMsg.grey,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.reply_rounded,
                      size: 18,
                      color: IMsg.meta,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// Menuen ved tryk længe: baggrunden sløres, beskeden står frem, og
/// valgene står lige under (eller over, hvis der ikke er plads).
class _MessageMenu extends StatelessWidget {
  const _MessageMenu({
    required this.rect,
    required this.preview,
    required this.mine,
    required this.items,
  });
  final Rect rect;
  final Widget preview;
  final bool mine;
  final List<({String id, String label, IconData icon, bool red})> items;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final menuHeight = items.length * 46.0;
    // Er der ikke plads under beskeden, flyttes den op.
    final maxTop = size.height - pad.bottom - menuHeight - 24 - rect.height;
    final top = rect.top.clamp(
      pad.top + 12,
      maxTop.clamp(pad.top + 12, size.height),
    );
    const menuWidth = 230.0;
    final left = mine
        ? (rect.right - menuWidth).clamp(12.0, size.width - menuWidth - 12)
        : rect.left.clamp(12.0, size.width - menuWidth - 12);
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: iosFont),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(color: Colors.white.withValues(alpha: 0.55)),
              ),
            ),
          ),
          Positioned(
            left: rect.left,
            top: top,
            width: rect.width,
            child: IgnorePointer(child: preview),
          ),
          Positioned(
            left: left.toDouble(),
            top: top + rect.height + 8,
            width: menuWidth,
            child: Material(
              color: const Color(0xF2F2F2F2),
              borderRadius: BorderRadius.circular(13),
              clipBehavior: Clip.antiAlias,
              elevation: 12,
              shadowColor: Colors.black26,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, it) in items.indexed) ...[
                    if (i > 0)
                      const Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: IMsg.line,
                      ),
                    InkWell(
                      onTap: () => Navigator.of(context).pop(it.id),
                      child: SizedBox(
                        height: 45.5,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  it.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: iosFont,
                                    fontSize: 17,
                                    color: it.red ? IMsg.red : IMsg.text,
                                  ),
                                ),
                              ),
                              Icon(
                                it.icon,
                                size: 20,
                                color: it.red ? IMsg.red : IMsg.text,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Maja skriver …": tre prikker i en grå boble.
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
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (avatar) ...[
              ChatAvatar(name: names.first),
              const SizedBox(width: 6),
            ],
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: CustomPaint(
                painter: _BubblePainter(
                  color: IMsg.grey,
                  mine: false,
                  tail: true,
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: _Dots(),
                ),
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
                  color: IMsg.meta.withValues(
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

/// Skrivefeltet: plus-knap til billeder, et rundt felt og en blå send-pil.
/// Svarer man på en besked, står den over feltet.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.onSend,
    required this.onAttach,
    required this.replyTo,
    required this.replyMine,
    required this.onCancelReply,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final ChatMessage? replyTo;
  final bool replyMine;
  final VoidCallback onCancelReply;

  @override
  Widget build(BuildContext context) {
    final r = replyTo;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(8, 6, 10, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: r == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(50, 0, 0, 6),
                        child: Row(
                          children: [
                            Container(
                              width: 3,
                              height: 34,
                              decoration: BoxDecoration(
                                color: replyMine ? IMsg.blue : IMsg.meta,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    replyMine
                                        ? tr('Svar til dig selv')
                                        : tr('Svar til {name}', {
                                            'name': r.name,
                                          }),
                                    style: const TextStyle(
                                      fontFamily: iosFont,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: IMsg.text,
                                    ),
                                  ),
                                  Text(
                                    r.image != null ? tr('Billede') : r.text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: iosFont,
                                      fontSize: 13,
                                      color: IMsg.meta,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: tr('Svar ikke'),
                              onPressed: onCancelReply,
                              icon: const Icon(
                                Icons.cancel_rounded,
                                color: IMsg.meta,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: IconButton(
                      tooltip: tr('Vælg et billede'),
                      onPressed: onAttach,
                      style: IconButton.styleFrom(
                        backgroundColor: IMsg.field,
                        foregroundColor: IMsg.meta,
                        minimumSize: const Size(34, 34),
                        fixedSize: const Size(34, 34),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 24),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: IMsg.line),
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
                              cursorColor: IMsg.blue,
                              style: const TextStyle(
                                fontFamily: iosFont,
                                fontSize: 17,
                                color: IMsg.text,
                              ),
                              decoration: InputDecoration(
                                hintText: tr('Besked'),
                                hintStyle: const TextStyle(
                                  fontFamily: iosFont,
                                  fontSize: 17,
                                  color: Color(0xFFB0B0B5),
                                ),
                                counterText: '',
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.fromLTRB(
                                  14,
                                  8,
                                  6,
                                  8,
                                ),
                              ),
                            ),
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: controller,
                            builder: (context, v, _) {
                              final ready = v.text.trim().isNotEmpty;
                              return Padding(
                                padding: const EdgeInsets.all(3),
                                child: AnimatedScale(
                                  scale: ready ? 1 : 0.5,
                                  duration: const Duration(milliseconds: 150),
                                  child: AnimatedOpacity(
                                    opacity: ready ? 1 : 0,
                                    duration: const Duration(milliseconds: 150),
                                    child: IconButton.filled(
                                      tooltip: tr('Send'),
                                      onPressed: ready ? onSend : null,
                                      style: IconButton.styleFrom(
                                        backgroundColor: IMsg.blue,
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(28, 28),
                                        fixedSize: const Size(28, 28),
                                        padding: EdgeInsets.zero,
                                      ),
                                      icon: const Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 20,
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
            ],
          ),
        ),
      ),
    );
  }
}

/// Valget mellem fotos og kamera (som plus-knappen i Beskeder).
class _AttachSheet extends StatelessWidget {
  const _AttachSheet({required this.onPick});
  final void Function(ImageSource source) onPick;

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, Color color, String label, ImageSource s) =>
        ListTile(
          leading: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
          title: Text(
            label,
            style: const TextStyle(fontFamily: iosFont, fontSize: 17),
          ),
          onTap: () => onPick(s),
        );
    return SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Material(
        color: const Color(0xFFF9F9F9),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              item(
                Icons.photo_library_rounded,
                const Color(0xFF34C759),
                tr('Fotos'),
                ImageSource.gallery,
              ),
              item(
                Icons.photo_camera_rounded,
                const Color(0xFF8E8E93),
                tr('Kamera'),
                ImageSource.camera,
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
