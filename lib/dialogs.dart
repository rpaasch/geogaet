import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';

/// Knapper til "er du sikker?"-dialoger. Det sikre valg er den store knap;
/// det, der ikke kan fortrydes, er en diskret rød tekstknap.
List<Widget> confirmActions(
  BuildContext ctx, {
  required String keep,
  required String destroy,
}) => [
  Row(
    children: [
      Expanded(
        child: TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: Kort.pin),
          child: Text(destroy),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: FilledButton(
          onPressed: () => Navigator.pop(ctx, false),
          style: FilledButton.styleFrom(backgroundColor: Kort.ink),
          child: Text(keep),
        ),
      ),
    ],
  ),
];

/// Fejl, som brugeren kan forstå. Netværksfejl bliver til én venlig sætning;
/// serverens egne beskeder (allerede oversat) vises, som de er.
String friendlyError(Object e) {
  final raw = '$e';
  final msg = raw.replaceFirst(RegExp(r'^(Exception|TurnException): '), '');
  final network = RegExp(
    r'SocketException|ClientException|TimeoutException|HandshakeException|Failed host lookup|Connection (refused|reset|closed)|HTTP \d{3}|FormatException',
  );
  if (network.hasMatch(raw)) {
    return tr(
      'Plonk kan ikke få fat i serveren. Tjek internettet og prøv igen.',
    );
  }
  return msg;
}
