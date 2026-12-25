import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../friends.dart';
import '../l10n.dart';
import '../theme.dart';

/// Tal med tusindtalsseparator: 48210 → "48.210" (dansk) / "48,210".
String formatPoints(num n) {
  final s = n.round().abs().toString();
  final sep = isDanish ? '.' : ',';
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(sep);
    out.write(s[i]);
  }
  return out.toString();
}

/// "Dig mod Line: 5–3" (sejre–nederlag, evt. uafgjorte).
String headToHeadText(Friend f) {
  final h = f.h2h;
  if (h.games == 0) return tr('I har ikke spillet mod hinanden endnu');
  final base = tr('Dig mod {name}: {w}–{l}', {
    'name': f.name,
    'w': h.wins,
    'l': h.losses,
  });
  // Stillingen ("2–1") må ikke deles over to linjer.
  final score = '${h.wins}–${h.losses}';
  final kept = base.replaceAll(score, score.replaceAll('–', '\u2060–\u2060'));
  return h.draws == 0 ? kept : '$kept ${tr('({n} uafgjort)', {'n': h.draws})}';
}

/// En række på tavlen: mig selv eller en ven.
class BoardRow {
  const BoardRow({required this.name, required this.stats, this.friend});
  final String name;
  final Stats stats;

  /// null = mig selv.
  final Friend? friend;
  bool get isMe => friend == null;
}

/// Rækkerne sorteret efter gennemsnit pr. runde (flest spil ved lige snit).
/// Under [Stats.minGames] spil står man nederst, til man har spillet nok.
/// Kun venner, der har spillet med nogen, kommer med – og altid en selv.
List<BoardRow> boardRows(Profile p) {
  final rows = [
    BoardRow(name: p.name, stats: p.stats),
    for (final f in p.friends)
      if (f.stats.games > 0) BoardRow(name: f.name, stats: f.stats, friend: f),
  ];
  rows.sort((a, b) {
    if (a.stats.ranked != b.stats.ranked) return a.stats.ranked ? -1 : 1;
    if (!a.stats.ranked) return b.stats.games.compareTo(a.stats.games);
    final c = b.stats.average.compareTo(a.stats.average);
    return c != 0 ? c : b.stats.games.compareTo(a.stats.games);
  });
  return rows;
}

/// Den ven, der ligger lavest – den, appen foreslår at udfordre.
Friend? lowestFriend(Profile p) {
  final rows = boardRows(p).where((r) => !r.isMe && r.stats.ranked).toList();
  return rows.isEmpty ? null : rows.last.friend;
}

/// Scoretavlen med venner. [compact] viser top 3 og en selv.
class FriendsBoard extends StatelessWidget {
  const FriendsBoard({
    super.key,
    required this.profile,
    this.compact = false,
    this.onChallenge,
    this.onOpen,
  });

  final Profile profile;
  final bool compact;

  /// Tryk på "Udfordr" ved den, der ligger lavest.
  final void Function(Friend friend)? onChallenge;

  /// Tryk på tavlen (fx på forsiden): åbn Venner.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final all = boardRows(profile);
    final hasGames = all.any((r) => r.stats.games > 0);
    final lowest = lowestFriend(profile);
    var shown = all;
    if (compact && all.length > 3) {
      shown = all.take(3).toList();
      final me = all.firstWhere((r) => r.isMe);
      if (!shown.contains(me)) shown = [...shown, me];
    }
    final card = Material(
      color: Colors.white.withValues(alpha: 0.75),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Kort.ink, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.emoji_events_rounded, color: Kort.pin),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Scoretavle med venner'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Kort.ink,
                      ),
                    ),
                  ),
                  if (onOpen != null)
                    const Icon(Icons.chevron_right_rounded, color: Kort.ink),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                hasGames
                    ? tr('Point i gennemsnit pr. runde med venner')
                    : tr('Spil med venner – så kommer I på tavlen.'),
                style: TextStyle(color: Kort.inkSoft, fontSize: 14),
              ),
              if (hasGames) ...[
                const SizedBox(height: 8),
                for (final r in shown)
                  _Row(
                    place: all.indexOf(r) + 1,
                    row: r,
                    challenge:
                        !compact &&
                            onChallenge != null &&
                            r.friend != null &&
                            r.friend == lowest &&
                            all.length > 2
                        ? () => onChallenge!(r.friend!)
                        : null,
                  ),
                if (compact && lowest != null && all.length > 2) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr('{name} ligger sidst – udfordr {name}!', {
                      'name': lowest.name,
                    }),
                    style: const TextStyle(
                      color: Kort.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      label: tr('Scoretavle med venner'),
      child: card,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.place, required this.row, this.challenge});
  final int place;
  final BoardRow row;
  final VoidCallback? challenge;

  @override
  Widget build(BuildContext context) {
    final s = row.stats;
    // Uden nok spil har man ingen plads endnu – kun en streg.
    final place = row.stats.ranked ? this.place : 0;
    final medal = switch (place) {
      1 => const Color(0xFFD4A017),
      2 => const Color(0xFF9AA5AE),
      3 => const Color(0xFFB0703C),
      _ => Kort.land,
    };
    final medalBadge = CircleAvatar(
      radius: 15,
      backgroundColor: medal,
      child: Text(
        place == 0 ? '–' : '$place',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: place >= 1 && place <= 3 ? Colors.white : Kort.ink,
        ),
      ),
    );
    final name = Text(
      row.isMe ? tr('{name} (dig)', {'name': row.name}) : row.name,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: Kort.ink,
      ),
    );
    final details = Text(
      !s.ranked
          ? (s.games == 1
                ? tr('1 spil – kommer med efter {n}', {'n': Stats.minGames})
                : tr('{games} spil – kommer med efter {n}', {
                    'games': s.games,
                    'n': Stats.minGames,
                  }))
          : tr('{games} spil – {wins} – {points} point i alt', {
              'games': s.games,
              'wins': s.wins == 1
                  ? tr('1 sejr')
                  : tr('{n} sejre', {'n': s.wins}),
              'points': formatPoints(s.points),
            }),
      style: TextStyle(color: Kort.inkSoft, fontSize: 13),
    );
    final score = Text(
      s.ranked ? formatPoints(s.average) : '–',
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: Kort.ink,
      ),
    );
    final button = challenge == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OutlinedButton.icon(
              onPressed: challenge,
              icon: const Icon(Icons.sports_kabaddi_rounded, size: 18),
              label: Text(tr('Udfordr {name}', {'name': row.name})),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          );
    // Stor tekst: navn og point på første linje, tallene under i fuld bredde,
    // så de ikke presses ned i en smal søjle.
    final big = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: row.isMe ? Kort.land.withValues(alpha: 0.6) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: big
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    medalBadge,
                    const SizedBox(width: 10),
                    Expanded(child: name),
                    const SizedBox(width: 8),
                    score,
                  ],
                ),
                const SizedBox(height: 2),
                details,
                ?button,
              ],
            )
          : Row(
              children: [
                medalBadge,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, details, ?button],
                  ),
                ),
                const SizedBox(width: 8),
                score,
              ],
            ),
    );
  }
}

/// Scoretavlen efter et spil med venner. Henter profilen lidt efter, at
/// spillet er slut, så resultatet er nået med.
class AfterGameBoard extends StatefulWidget {
  const AfterGameBoard({super.key});

  @override
  State<AfterGameBoard> createState() => _AfterGameBoardState();
}

class _AfterGameBoardState extends State<AfterGameBoard> {
  Profile? _p;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    try {
      final p = await FriendsApi.profile(prefs.getString('name') ?? '');
      if (mounted && p.friends.isNotEmpty) setState(() => _p = p);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: FriendsBoard(profile: p, compact: true),
    );
  }
}

/// Under slutresultatet: stillingen mod hver ven i spillet ("Dig mod Maja: 4–2").
class AfterGameScore extends StatefulWidget {
  const AfterGameScore({super.key, required this.uids});
  final List<String> uids;

  @override
  State<AfterGameScore> createState() => _AfterGameScoreState();
}

class _AfterGameScoreState extends State<AfterGameScore> {
  List<Friend> _friends = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.uids.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') == null) return;
    // Lidt ro først, så resultatet fra spillet er talt med.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    try {
      final p = await FriendsApi.profile(prefs.getString('name') ?? '');
      final list = p.friends.where((f) => widget.uids.contains(f.id)).toList();
      if (mounted) setState(() => _friends = list);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_friends.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final f in _friends)
            Text(
              headToHeadText(f),
              style: const TextStyle(fontSize: 15, color: Kort.inkSoft),
            ),
        ],
      ),
    );
  }
}
