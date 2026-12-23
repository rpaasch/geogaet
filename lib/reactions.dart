import 'l10n.dart';

/// De faste reaktioner – samme liste som på serveren. Ingen fri tekst.
class ReactionKind {
  const ReactionKind(this.id, this.emoji, this.label);
  final String id;
  final String emoji;
  final String label;

  String get text => tr(label);

  static const all = [
    ReactionKind('clap', '👏', 'Godt gået!'),
    ReactionKind('haha', '😂', 'Haha!'),
    ReactionKind('wow', '😮', 'Wow!'),
    ReactionKind('lucky', '🍀', 'Heldig!'),
    ReactionKind('close', '🔥', 'Tæt på!'),
    ReactionKind('ouch', '🫣', 'Av!'),
  ];

  static ReactionKind? byId(String id) {
    for (final k in all) {
      if (k.id == id) return k;
    }
    return null;
  }
}
