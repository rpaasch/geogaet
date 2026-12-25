import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geogaet/update_check.dart';
import 'package:geogaet/version.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('isNewer sammenligner tal for tal', () {
    expect(isNewer('0.24.0', '0.23.9'), isTrue);
    expect(isNewer('0.23.10', '0.23.9'), isTrue);
    expect(isNewer('1.0.0', '0.99.99'), isTrue);
    expect(isNewer('0.23.0', '0.23.0'), isFalse);
    expect(isNewer('0.22.5', '0.23.0'), isFalse);
  });

  group('UpdateCheck', () {
    Map<String, Object?> reply = {};
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      UpdateCheck.platformOverride = 'android';
      UpdateCheck.client = MockClient(
        (req) async => http.Response(jsonEncode(reply), 200),
      );
    });
    tearDown(() {
      UpdateCheck.platformOverride = null;
      UpdateCheck.client = null;
    });

    test('melder en nyere version til egen platform', () async {
      reply = {
        'android': {
          'version': '99.0.0',
          'url': 'https://plonkadonk.netdot.dk/android',
        },
        'ios': {
          'version': '98.0.0',
          'url': 'https://plonkadonk.netdot.dk/iphone',
        },
      };
      final u = await UpdateCheck.check();
      expect(u?.version, '99.0.0');
      expect(u?.url.path, '/android');
    });

    test('tier om samme version og om andre platforme', () async {
      reply = {
        'android': {'version': appVersion, 'url': 'x'},
        'ios': {'version': '99.0.0', 'url': 'y'},
      };
      expect(await UpdateCheck.check(), isNull);
    });

    test('tier, når beskeden er skjult – indtil en nyere kommer', () async {
      reply = {
        'android': {'version': '99.0.0', 'url': 'x'},
      };
      await UpdateCheck.dismiss(UpdateInfo('99.0.0', Uri.parse('x')));
      expect(await UpdateCheck.check(), isNull);
      reply = {
        'android': {'version': '99.1.0', 'url': 'x'},
      };
      expect((await UpdateCheck.check())?.version, '99.1.0');
    });

    test('tier ved fejl', () async {
      UpdateCheck.client = MockClient((_) async => http.Response('nej', 500));
      expect(await UpdateCheck.check(), isNull);
    });
  });

  test('nøgle og visning med build-nummer', () {
    final a = UpdateInfo('0.30.0', Uri.parse('x'), build: 120);
    expect(a.key, '0.30.0+120');
    expect(a.label, '0.30');
    expect(UpdateInfo('0.30.1', Uri.parse('x')).label, '0.30.1');
    expect(UpdateInfo('0.30.0', Uri.parse('x')).key, '0.30.0');
  });
}
