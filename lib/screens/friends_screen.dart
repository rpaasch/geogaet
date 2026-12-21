import '../l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../friends.dart';
import '../mascot.dart';
import '../theme.dart';

/// Ens venner: egen vennekode, tilføj med en vens kode, fjern venner.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.name});
  final String name;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  Profile? _p;
  String? _error;
  bool _busy = false;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await FriendsApi.profile(widget.name, updateName: true);
      if (mounted) setState(() => _p = p);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _add() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final before = _p?.friends.length ?? 0;
      final p = await FriendsApi.addFriend(widget.name, code);
      if (!mounted) return;
      setState(() => _p = p);
      _code.clear();
      if (p.friends.length > before) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('{name} er nu din ven', {'name': p.friends.last.name}),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showRecovery() async {
    String code;
    try {
      code = await FriendsApi.recoveryCode(widget.name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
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
        title: Text(tr('Gendan profil')),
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
    setState(() => _busy = true);
    try {
      final p = await FriendsApi.restore(code);
      if (!mounted) return;
      setState(() => _p = p);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Velkommen tilbage, {name}!', {'name': p.name})),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(Friend f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Fjern {name}?', {'name': f.name})),
        content: Text(tr('I forsvinder fra hinandens venneliste.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Behold')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Fjern')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final p = await FriendsApi.removeFriend(widget.name, f.id);
      if (mounted) setState(() => _p = p);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Venner'))),
      body: SafeArea(
        top: false,
        child: p == null
            ? Center(
                child: _error == null
                    ? const BouncingMascot(size: 100)
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Mascot(size: 100, sad: 1),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () {
                                setState(() => _error = null);
                                _load();
                              },
                              child: Text(tr('Prøv igen')),
                            ),
                          ],
                        ),
                      ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Kort.ink,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        Text(
                          tr('Din vennekode'),
                          style: TextStyle(color: Kort.paper, fontSize: 15),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          p.id,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(
                            tr(
                              'Giv den til en ven. Når den er tastet ind, er I venner begge veje.',
                            ),
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Kort.paper),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: p.id));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(tr('Vennekoden er kopieret')),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            color: Kort.paper,
                          ),
                          label: Text(
                            tr('Kopiér'),
                            style: TextStyle(color: Kort.paper),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Kort.paper),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    tr('Tilføj en ven'),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Kort.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _code,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp('[A-Za-z0-9]'),
                            ),
                            LengthLimitingTextInputFormatter(7),
                          ],
                          style: const TextStyle(
                            fontSize: 22,
                            letterSpacing: 4,
                          ),
                          decoration: InputDecoration(
                            hintText: tr('Vennens kode'),
                          ),
                          onSubmitted: (_) => _add(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _busy ? null : _add,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(96, 56),
                        ),
                        child: Text(tr('Tilføj')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    p.friends.isEmpty
                        ? tr('Ingen venner endnu')
                        : tr('Dine venner'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Kort.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (p.friends.isEmpty)
                    Text(
                      tr(
                        tr(
                          'Når I er venner, kan du starte et spil på skift med dem direkte – uden at sende en kode.',
                        ),
                      ),
                      style: TextStyle(color: Kort.inkSoft),
                    ),
                  for (final f in p.friends)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: Kort.land,
                        foregroundColor: Kort.ink,
                        child: Text(f.name.characters.first.toUpperCase()),
                      ),
                      title: Text(
                        f.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Kort.ink,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: tr('Fjern {name}', {'name': f.name}),
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () => _remove(f),
                      ),
                    ),
                  const SizedBox(height: 28),
                  Text(
                    tr('Ny telefon?'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Kort.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'Gem din gendannelseskode, så kan du få dine venner og spil på skift med over på en ny telefon.',
                    ),
                    style: TextStyle(color: Kort.inkSoft),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _showRecovery,
                        icon: const Icon(Icons.key_rounded),
                        label: Text(tr('Vis gendannelseskode')),
                      ),
                      TextButton.icon(
                        onPressed: _busy ? null : _restore,
                        icon: const Icon(Icons.restore_rounded),
                        label: Text(tr('Gendan profil')),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
