import 'package:material_ui/material_ui.dart';

/// iPhone Duo melder hele højre kant som "optaget" på grund af ur- og
/// batteripillen øverst til højre. Den kant fjerner vi for indholdet, så hele
/// skærmen bruges – men toplinjer kan stadig holde afstand til pillen.
class PillInset extends InheritedWidget {
  const PillInset({super.key, required this.right, required super.child});

  /// Hvor meget toplinjer skal holde fri i højre side.
  final double right;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PillInset>()?.right ?? 0;

  @override
  bool updateShouldNotify(PillInset old) => old.right != right;

  /// Bruges i MaterialApp.builder.
  static Widget wrap(BuildContext context, Widget child) {
    final mq = MediaQuery.of(context);
    final right = mq.padding.right;
    // Kun når der er en kant i højre side og ikke i venstre (som Duo'en).
    // En almindelig iPhone på tværs har kant i begge sider og lades i fred.
    if (right <= 0 || mq.padding.left > 0) {
      return PillInset(right: 0, child: child);
    }
    final theme = Theme.of(context);
    return MediaQuery(
      data: mq.copyWith(
        padding: mq.padding.copyWith(right: 0),
        viewPadding: mq.viewPadding.copyWith(right: 0),
      ),
      child: PillInset(
        right: right,
        child: Theme(
          data: theme.copyWith(
            appBarTheme: theme.appBarTheme.copyWith(
              actionsPadding: EdgeInsets.only(right: right),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
