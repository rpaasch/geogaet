import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth.dart';
import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../mascot.dart';
import '../theme.dart';
import '../version.dart';
import 'email_login.dart';

/// Dig: navn, gendannelseskode (ny telefon) og version.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.restoreCode});

  /// En gendannelseskode fra en scannet QR-kode (plonkadonk://gendan/…):
  /// så går skærmen direkte til "Hent profil fra anden telefon".
  final String? restoreCode;

  /// Linket i QR-koden. Telefonens kamera kan åbne det direkte i appen.
  static String recoveryLink(String code) =>
      'plonkadonk://gendan/${code.replaceAll('-', '')}';

  /// Gendannelseskoden fra et scannet link eller en tekst – eller null.
  static String? codeFromScan(String raw) {
    final t = raw.trim();
    final uri = Uri.tryParse(t);
    if (uri != null && uri.scheme == 'plonkadonk' && uri.host == 'gendan') {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      return segs.isEmpty ? null : segs.first;
    }
    return FriendsApi.parseCode(t) == null ? null : t;
  }

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _name = '';
  bool _busy = false;

  /// E-mailen, profilen er gemt med – null, hvis den ikke er gemt.
  String? _email;

  /// Dem, man har blokeret i chatten (vennekode, navn).
  List<(String, String)> _blocked = const [];

  Future<void> _unblock(String uid) async {
    await FriendsApi.block(uid, block: false);
    final list = await FriendsApi.blockedWithNames();
    if (mounted) setState(() => _blocked = list);
  }

  @override
  void initState() {
    super.initState();
    FriendsApi.blockedWithNames().then((b) {
      if (mounted) setState(() => _blocked = b);
    });
    SharedPreferences.getInstance().then((p) async {
      if (!mounted) return;
      setState(() {
        _name = p.getString('name') ?? '';
        _email = p.getString('email');
      });
      // Serveren ved, om profilen er gemt med e-mail (fx fra en anden telefon).
      if (p.getString('user_id') != null) {
        try {
          final prof = await FriendsApi.profile(_name);
          if (prof.email != null) await p.setString('email', prof.email!);
          final blocked = await FriendsApi.blockedWithNames(profile: prof);
          if (mounted) {
            setState(() {
              _email = prof.email;
              _blocked = blocked;
            });
          }
        } catch (_) {}
      }
    });
    if (widget.restoreCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restore(preset: widget.restoreCode);
      });
    }
  }

  /// Gem med e-mail eller log ind med e-mail – samme skærm.
  Future<void> _emailLogin() async {
    final r = await Navigator.of(context).push<LoginResult>(
      MaterialPageRoute(builder: (_) => const EmailLoginScreen()),
    );
    if (r == null || !mounted) return;
    setState(() {
      _name = r.name;
      _email = r.email;
    });
  }

  /// Scan QR-koden fra den anden telefon.
  Future<String?> _scan() =>
      Navigator.of(context)
          .push<String>(MaterialPageRoute(builder: (_) => const _ScanScreen()));

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: _name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Kort.paper,
        title: Text(tr('Hvad er dit fornavn?')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(20)],
          decoration: InputDecoration(hintText: tr('Fornavn')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Annullér')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(tr('Gem')),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', name.trim());
    setState(() => _name = name.trim());
    // Vennerne skal se det nye navn.
    if (prefs.getString('user_id') != null) {
      FriendsApi.profile(name.trim(), updateName: true).ignore();
    }
  }

  Future<void> _showRecovery() async {
    String code;
    try {
      code = await FriendsApi.recoveryCode(_name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Flyt til ny telefon')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Åbn Plonkadonk på den nye telefon, og vælg Din profil → Hent profil fra anden telefon. Scan så denne kode.',
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Semantics(
                    label: tr('QR-kode til at flytte din profil'),
                    // QrPainter direkte: AlertDialog måler sit indhold, og
                    // QrImageView bruger LayoutBuilder, som ikke kan måles.
                    child: CustomPaint(
                      size: const Size.square(200),
                      painter: QrPainter(
                        data: ProfileScreen.recoveryLink(code),
                        version: QrVersions.auto,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: Kort.ink,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: Kort.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                tr('Eller skriv koden:'),
                style: TextStyle(color: Kort.inkSoft, fontSize: 14),
              ),
              const SizedBox(height: 4),
              SelectableText(
                code,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: Kort.ink,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Gem den gerne som skærmbillede – men vis den ikke til andre. Den virker som en adgangskode.',
                ),
                style: TextStyle(color: Kort.inkSoft, fontSize: 14),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('Gendannelseskoden er kopieret'))),
              );
            },
            child: Text(tr('Kopiér')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Færdig')),
          ),
        ],
      ),
    );
  }

  Future<void> _restore({String? preset}) async {
    final c = TextEditingController();
    final code =
        preset ??
        await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Hent profil fra anden telefon')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Scan QR-koden på den anden telefon – eller skriv koden. Profilen på denne telefon bliver erstattet.',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final scanned = await _scan();
                    if (scanned != null && ctx.mounted) {
                      Navigator.pop(ctx, scanned);
                    }
                  },
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: Text(tr('Scan QR-kode')),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: c,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  decoration: InputDecoration(hintText: tr('Gendannelseskode')),
                  onSubmitted: (v) => Navigator.pop(ctx, v),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Annullér')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text),
                child: Text(tr('Gendan')),
              ),
            ],
          ),
        );
    c.dispose();
    if (code == null || code.trim().isEmpty || !mounted) return;
    // Har telefonen allerede en profil, skal man bekræfte, at den erstattes.
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('user_id') != null && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Erstat profilen?')),
          content: Text(
            tr(
              'Venner og spil på skift fra profilen på denne telefon forsvinder herfra. Gem først denne telefons gendannelseskode, hvis du vil kunne få dem tilbage.',
            ),
          ),
          actions: confirmActions(
            ctx,
            keep: tr('Annullér'),
            destroy: tr('Erstat'),
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final p = await FriendsApi.restore(code);
      if (!mounted) return;
      setState(() => _name = p.name);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Velkommen tilbage, {name}!', {'name': p.name})),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const heading = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: Kort.ink,
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Din profil'))),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Row(
                  children: [
                    const Mascot(size: 72),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        _name.isEmpty ? tr('Hvad hedder du?') : _name,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Kort.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _editName,
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(
                    _name.isEmpty ? tr('Skriv dit navn') : tr('Skift navn'),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 30),
                Text(tr('Gem din profil'), style: heading),
                const SizedBox(height: 6),
                if (_email == null) ...[
                  Text(
                    tr(
                      'Gem profilen med din e-mail. Så kan du altid få point, venner og spil tilbage – også hvis du mister telefonen.',
                    ),
                    style: TextStyle(color: Kort.inkSoft),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _emailLogin(),
                    icon: const Icon(Icons.mail_outline_rounded),
                    label: Text(tr('Gem med e-mail')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  ),
                ] else
                  Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF2E7D4F),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('Gemt med {email}', {'email': _email!}),
                          style: const TextStyle(
                            color: Kort.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 30),
                Text(tr('Ny telefon?'), style: heading),
                const SizedBox(height: 6),
                Text(
                  _email == null
                      ? tr(
                          'Har du gemt profilen med e-mail på en anden telefon, så log ind her. Du kan også bruge QR-koden.',
                        )
                      : tr(
                          'På den nye telefon: log ind med {email}. Du kan også bruge QR-koden.',
                          {'email': _email!},
                        ),
                  style: TextStyle(color: Kort.inkSoft),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _emailLogin(),
                  icon: const Icon(Icons.login_rounded),
                  label: Text(tr('Log ind med e-mail')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy || _name.isEmpty ? null : _showRecovery,
                  icon: const Icon(Icons.key_rounded),
                  label: Text(tr('Vis kode til ny telefon')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                if (_name.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      tr('Skriv dit navn først.'),
                      style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                    ),
                  ),
                const SizedBox(height: 8),
                const SizedBox(height: 14),
                Text(
                  tr('Har du en kode fra en anden telefon?'),
                  style: TextStyle(color: Kort.inkSoft, fontSize: 15),
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _restore,
                  icon: const Icon(Icons.restore_rounded),
                  label: Text(tr('Hent profil fra anden telefon')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                if (_blocked.isNotEmpty) ...[
                  const SizedBox(height: 30),
                  Text(tr('Blokeret i chatten'), style: heading),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'Du ser ikke beskeder fra dem og får ingen notifikationer om deres beskeder.',
                    ),
                    style: TextStyle(color: Kort.inkSoft),
                  ),
                  const SizedBox(height: 8),
                  for (final (uid, name) in _blocked)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.block_rounded, color: Kort.inkSoft),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: Kort.ink,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _unblock(uid),
                            child: Text(tr('Fjern blokering')),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 40),
                Center(
                  child: Text(
                    tr('Version {v}', {'v': appVersionLabel}),
                    style: TextStyle(color: Kort.inkSoft, fontSize: 13),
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

/// Kameraet, der leder efter QR-koden fra den anden telefon.
class _ScanScreen extends StatefulWidget {
  const _ScanScreen();

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  final _ctrl = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  bool _wrong = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _found(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final code = ProfileScreen.codeFromScan(b.rawValue ?? '');
      if (code != null) {
        _done = true;
        HapticFeedback.mediumImpact();
        Navigator.pop(context, code);
        return;
      }
    }
    if (!_wrong) setState(() => _wrong = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(tr('Scan QR-kode'))),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _ctrl,
            onDetect: _found,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  tr(
                    'Plonk kan ikke bruge kameraet. Giv Plonkadonk adgang til kameraet i telefonens indstillinger – eller skriv koden i stedet.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 17),
                ),
              ),
            ),
          ),
          // Sigtefelt.
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Semantics(
              liveRegion: true,
              child: Text(
                _wrong
                    ? tr(
                        'Det er ikke en Plonkadonk-kode. Find QR-koden under Din profil på den anden telefon.',
                      )
                    : tr('Hold kameraet over QR-koden på den anden telefon.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(blurRadius: 6)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
