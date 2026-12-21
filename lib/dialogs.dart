import 'package:material_ui/material_ui.dart';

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
