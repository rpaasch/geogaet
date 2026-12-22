import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/auth.dart';

void main() {
  test('login-linket fra mailen læses', () {
    const key = '0123456789abcdef0123456789abcdef';
    const token = 'fedcba9876543210fedcba9876543210';
    expect(AuthApi.linkFromUri(Uri.parse('plonkadonk://login/$key/$token')), (
      key,
      token,
    ));
    expect(AuthApi.linkFromUri(Uri.parse('plonkadonk://kode/ABC123')), isNull);
    expect(
      AuthApi.linkFromUri(Uri.parse('plonkadonk://login/xyz/abc')),
      isNull,
    );
  });
}
