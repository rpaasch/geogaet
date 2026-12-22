import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/screens/profile_screen.dart';
import 'package:geogaet/friends.dart';

void main() {
  test('gendannelseskode kan læses tilbage', () {
    const id = 'K7Q2M9X';
    const secret = '0f1e2d3c4b5a69788796a5b4c3d2e1f0';
    final code = FriendsApi.formatCode(id, secret);
    expect(code.startsWith('K7Q2M9X-'), isTrue);
    expect(FriendsApi.parseCode(code), (id, secret));
    // Små bogstaver, mellemrum og forvekslinger (O/0, I/1) tåles.
    final sloppy = code.toLowerCase().replaceAll('-', ' ').replaceAll('0', 'o');
    expect(FriendsApi.parseCode(sloppy), (id, secret));
    expect(FriendsApi.parseCode('K7Q2M9X-ABCD'), isNull);
  });

  test('QR-linket giver den samme profil tilbage', () {
    final code = FriendsApi.formatCode('2MQ4HFV', 'a' * 32);
    final link = ProfileScreen.recoveryLink(code);
    expect(link, startsWith('plonkadonk://gendan/'));
    final back = ProfileScreen.codeFromScan(link);
    expect(back, isNotNull);
    expect(FriendsApi.parseCode(back!), FriendsApi.parseCode(code));
    // Koden skrevet med bindestreger virker også.
    expect(ProfileScreen.codeFromScan(code), code);
    // Andre QR-koder afvises.
    expect(ProfileScreen.codeFromScan('https://example.com'), isNull);
  });
}
