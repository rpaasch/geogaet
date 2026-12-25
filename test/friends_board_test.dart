import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/friends.dart';
import 'package:geogaet/l10n.dart';
import 'package:geogaet/screens/friends_board.dart';

void main() {
  test('tavlen sorteres efter gennemsnit, og den laveste udfordres', () {
    final p = Profile(
      'me',
      'Rasmus',
      [
        Friend(
          'a',
          'Line',
          stats: const Stats(games: 9, wins: 5, points: 128400),
        ),
        Friend('b', 'Ny', stats: const Stats()),
        Friend('c', 'Grethe', stats: const Stats(games: 4, points: 31900)),
      ],
      const [],
      stats: const Stats(games: 12, wins: 6, points: 151230),
    );
    final rows = boardRows(p);
    // Venner uden spil kommer ikke med.
    expect(rows.map((r) => r.name), ['Line', 'Rasmus', 'Grethe']);
    expect(lowestFriend(p)?.name, 'Grethe');
  });

  test('gennemsnit pr. runde, og under 3 spil står man nederst', () {
    final p = Profile(
      'me',
      'Rasmus',
      [
        // Ét heldigt spil med 10 runder: højt pr. spil, men ikke på tavlen endnu.
        Friend(
          'line',
          'Line',
          stats: const Stats(
            games: 1,
            wins: 1,
            points: 46988,
            storedRounds: 10,
          ),
        ),
        // 3 spil á 10 runder: lavere pr. runde end Rasmus' spil á 5 runder.
        Friend(
          'maja',
          'Maja',
          stats: const Stats(games: 3, points: 90000, storedRounds: 30),
        ),
      ],
      const [],
      stats: const Stats(games: 4, wins: 2, points: 73833),
    );
    final rows = boardRows(p);
    expect(rows.map((r) => r.name), ['Rasmus', 'Maja', 'Line']);
    expect(rows.first.stats.average, closeTo(73833 / 20, 0.01));
    expect(rows.last.stats.ranked, isFalse);
    // Den, man foreslår at udfordre, skal være med på tavlen.
    expect(lowestFriend(p)?.name, 'Maja');
  });

  test('point skrives med tusindtalsseparator', () {
    forceLanguage(danish: true);
    expect(formatPoints(151230), '151.230');
    expect(formatPoints(999), '999');
  });

  test('venner med samme navn får en del af vennekoden bag navnet', () {
    final list = distinctNames('Rasmus', [
      Friend('K7QABCD', 'Maja'),
      Friend('2MQ4HFV', 'maja'),
      Friend('XYZ1234', 'Line'),
      Friend('RAS9999', 'Rasmus'),
    ]);
    expect(list.map((f) => f.name), [
      'Maja · K7Q',
      'maja · 2MQ',
      'Line',
      'Rasmus · RAS',
    ]);
  });

  test('hvornår en ven sidst spillede', () {
    forceLanguage(danish: true);
    final now = DateTime(2026, 12, 25, 12, 0);
    String t(DateTime d) => lastPlayedText(d, now: now);
    expect(lastPlayedText(null, now: now), '');
    expect(t(DateTime(2026, 12, 25, 11, 58)), 'Spiller lige nu');
    expect(t(DateTime(2026, 12, 25, 11, 20)), 'Spillede for 40 min. siden');
    expect(t(DateTime(2026, 12, 25, 9, 0)), 'Spillede for 3 timer siden');
    expect(t(DateTime(2026, 12, 24, 22, 0)), 'Spillede i går');
    expect(t(DateTime(2026, 12, 21, 12, 0)), 'Spillede for 4 dage siden');
    expect(t(DateTime(2026, 12, 15, 12, 0)), 'Spillede for en uge siden');
    expect(t(DateTime(2026, 11, 20, 12, 0)), 'Spillede for 5 uger siden');
    expect(t(DateTime(2026, 6, 1)), 'Har ikke spillet i lang tid');
  });
}
