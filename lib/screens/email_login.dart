import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth.dart';
import '../dialogs.dart';
import '../l10n.dart';
import '../mascot.dart';
import '../theme.dart';

/// Gem profilen med e-mail – eller hent den på en ny telefon. Samme vej:
/// skriv e-mail → få en mail → tryk på linket eller skriv koden.
class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key, this.email});
  final String? email;

  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  late final _email = TextEditingController(text: widget.email ?? '');
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;
  bool _hasProfile = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _hasProfile = p.getString('user_id') != null);
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthApi.start(_email.text);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await AuthApi.verifyCode(_email.text, code);
      if (!mounted) return;
      if (await finishLogin(context, r) && mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _hasProfile
        ? tr('Gem profil med e-mail')
        : tr('Log ind med e-mail');
    final note = TextStyle(color: Kort.inkSoft, fontSize: 16, height: 1.4);
    final field = InputDecoration(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.85),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AutofillGroup(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                children: [
                  const Center(child: Mascot(size: 100)),
                  const SizedBox(height: 16),
                  if (!_sent) ...[
                    Text(
                      _hasProfile
                          ? tr(
                              'Så kan du altid få dine point, venner og spil tilbage – også hvis du mister telefonen.',
                            )
                          : tr(
                              'Har du spillet før, får du din profil tilbage. Ellers laver vi en ny.',
                            ),
                      style: note,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _email,
                      autofocus: widget.email == null,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      autocorrect: false,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: field.copyWith(
                        labelText: tr('Din e-mail'),
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                    ),
                  ] else ...[
                    Text(
                      tr('Tjek din mail'),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Kort.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'Plonk har sendt en mail til {email}. Tryk på knappen i mailen på denne telefon – eller skriv koden her:',
                        {'email': _email.text.trim()},
                      ),
                      style: note,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 10,
                        color: Kort.ink,
                      ),
                      onChanged: (v) {
                        if (v.length == 6) _verify();
                      },
                      decoration: field.copyWith(
                        hintText: '••••••',
                        labelText: tr('Kode fra mailen'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'Kan du ikke finde mailen? Kig i spam. Den er fra Plonk fra Plonkadonk.',
                      ),
                      style: TextStyle(color: Kort.inkSoft, fontSize: 14),
                    ),
                  ],
                  if (_error != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Color(0xFFB5321F),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : (_sent ? _verify : _send),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.6,
                              color: Colors.white,
                            ),
                          )
                        : Text(_sent ? tr('Log ind') : tr('Send mail')),
                  ),
                  if (_sent) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _sent = false;
                              _code.clear();
                              _error = null;
                            }),
                      child: Text(tr('Ret e-mail eller send igen')),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Efter login: bekræft, hvis det er en anden profil end telefonens, og gem.
/// Returnerer true, når profilen er gemt.
Future<bool> finishLogin(BuildContext context, LoginResult r) async {
  if (await AuthApi.replacesProfile(r)) {
    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Skift til {name}s profil?', {'name': r.name})),
        content: Text(
          tr(
            '{email} hører til en anden profil end den, der er på telefonen nu. Venner og spil på skift fra profilen her forsvinder fra telefonen.',
            {'email': r.email},
          ),
        ),
        actions: confirmActions(
          ctx,
          keep: tr('Annullér'),
          destroy: tr('Skift'),
        ),
      ),
    );
    if (ok != true) return false;
  }
  await AuthApi.apply(r);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('Du er logget ind som {name}.', {'name': r.name})),
      ),
    );
  }
  return true;
}
