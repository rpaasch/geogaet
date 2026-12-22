import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dialogs.dart';
import '../friends.dart';
import '../l10n.dart';
import '../mascot.dart';
import '../theme.dart';
import '../version.dart';

/// Dig: navn, gendannelseskode (ny telefon) og version.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _name = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _name = p.getString('name') ?? '');
    });
  }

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
        title: Text(tr('Din gendannelseskode')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Gem koden et sikkert sted, fx i Noter eller som et skærmbillede. Med den kan du få dine venner og spil tilbage på en ny telefon.',
              ),
            ),
            const SizedBox(height: 14),
            SelectableText(
              code,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: Kort.ink,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tr('Del den ikke med andre – den virker som en adgangskode.'),
              style: TextStyle(color: Kort.inkSoft, fontSize: 14),
            ),
          ],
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

  Future<void> _restore() async {
    final c = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hent profil fra anden telefon')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Skriv eller indsæt din gendannelseskode. Profilen på denne telefon bliver erstattet.',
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
                Text(tr('Ny telefon?'), style: heading),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Gem din gendannelseskode, så kan du få dine venner og spil på skift med over på en ny telefon.',
                  ),
                  style: TextStyle(color: Kort.inkSoft),
                ),
                const SizedBox(height: 12),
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
                const SizedBox(height: 40),
                Center(
                  child: Text(
                    tr('Version {v}', {'v': appVersion}),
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
