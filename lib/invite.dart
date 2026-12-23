import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'l10n.dart';

/// Invitationer: et link, man kan sende til dem, man vil spille med.
/// Har modtageren appen, åbner linket spillet. Ellers viser det en side med
/// koden og links til at hente appen.
class Invite {
  static const host = 'plonkadonk.netdot.dk';

  static String url(String code) => 'https://$host/k/${code.toUpperCase()}';

  /// Koden i et link: https://plonkadonk.netdot.dk/k/ABC123 eller plonkadonk://kode/ABC123.
  static String? codeFromUri(Uri uri) {
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String? raw;
    if (uri.scheme == 'plonkadonk') {
      raw = uri.host == 'kode' && segs.isNotEmpty ? segs.first : null;
    } else if (uri.host == host && segs.length >= 2 && segs.first == 'k') {
      raw = segs[1];
    }
    return _clean(raw);
  }

  /// Finder en kode i fx kopieret tekst: et link eller koden alene.
  static String? codeFromText(String? text) {
    if (text == null) return null;
    final t = text.trim();
    final link = RegExp(r'/k/([A-Za-z0-9]{5,6})\b').firstMatch(t);
    if (link != null) return _clean(link.group(1));
    return RegExp(r'^[A-Za-z0-9]{6}$').hasMatch(t) ? _clean(t) : null;
  }

  static String? _clean(String? raw) {
    if (raw == null) return null;
    final c = raw.toUpperCase();
    return RegExp(r'^[A-Z0-9]{5,6}$').hasMatch(c) ? c : null;
  }

  /// Åbner telefonens del-menu med invitationen.
  /// [region] og [rounds] beskriver spillet; [turnBased] om man spiller på skift.
  static Future<void> share(
    BuildContext context,
    String code, {
    String region = '',
    int rounds = 0,
    bool turnBased = false,
  }) async {
    final box = context.findRenderObject() as RenderBox?;
    final prefs = await SharedPreferences.getInstance();
    final name = (prefs.getString('name') ?? '').trim();
    final lines = [
      if (region.isNotEmpty)
        tr('{who} udfordrer dig i Plonkadonk: Hvor godt kender du {region}?', {
          'who': name.isEmpty ? tr('Jeg') : name,
          'region': region,
        })
      else
        tr('{who} udfordrer dig i Plonkadonk!', {
          'who': name.isEmpty ? tr('Jeg') : name,
        }),
      [
        if (rounds > 0) tr('{n} runder', {'n': rounds}),
        turnBased
            ? tr('spil nu eller når det passer dig.')
            : tr('vi spiller samtidig.'),
      ].join(' – '),
      tr('Tryk her: {url}', {'url': url(code)}),
      tr('(Har du appen, kan du også bruge koden {code}.)', {
        'code': code.toUpperCase(),
      }),
    ];
    final text = lines.join('\n');
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: 'Plonkadonk',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      // Kan delingen ikke åbnes, kopieres linket i stedet.
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('Invitationen er kopieret'))));
      }
    }
  }
}
