import 'package:material_ui/material_ui.dart';

/// iPhone Duo melder hele højre kant som "optaget" på grund af ur- og
/// batteripillen øverst til højre. Forsiden må fylde hele bredden under
/// toplinjen; alle andre steder respekteres sikkerhedszonen.
class PillInset extends InheritedWidget {
  const PillInset({super.key, required this.right, required super.child});

  /// Hvor meget toplinjer skal holde fri i højre side.
  final double right;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PillInset>()?.right ?? 0;

  @override
  bool updateShouldNotify(PillInset old) => old.right != right;

  /// Bruges i MaterialApp.builder. Sikkerhedszonerne bevares overalt; værdien
  /// bruges kun af de skærme, der selv vil fylde hele bredden under toplinjen.
  static Widget wrap(BuildContext context, Widget child) {
    final mq = MediaQuery.of(context);
    final right = mq.padding.right;
    // Kun på iPhone, og kun når der er en kant i højre side og ikke i venstre
    // (som Duo'en). En iPhone på tværs har lige store kanter i begge sider.
    // På Android kan et kamerahul sidde i én side på tværs – der bevares zonen.
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final pill = ios && right > 0 && mq.padding.left == 0 ? right : 0.0;
    return PillInset(right: pill, child: child);
  }
}
