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

  test('point skrives med tusindtalsseparator', () {
    forceLanguage(danish: true);
    expect(formatPoints(151230), '151.230');
    expect(formatPoints(999), '999');
  });
}
