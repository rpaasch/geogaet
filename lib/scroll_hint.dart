import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Viser tydeligt, at der er mere at se: en blød fade nederst og en lille
/// "Mere"-pil, der forsvinder, når man har scrollet ned. Tryk på pilen
/// scroller ned.
class ScrollHint extends StatefulWidget {
  const ScrollHint({super.key, required this.builder});

  /// Bygger den scrollbare liste med den controller, der skal bruges.
  final Widget Function(ScrollController controller) builder;

  @override
  State<ScrollHint> createState() => _ScrollHintState();
}

class _ScrollHintState extends State<ScrollHint> {
  final _ctrl = ScrollController();
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  void _update() {
    if (!mounted || !_ctrl.hasClients) return;
    final more = _ctrl.position.extentAfter > 8;
    if (more != _more) setState(() => _more = more);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _update());
        return false;
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: Scrollbar(
              controller: _ctrl,
              thumbVisibility: _more,
              child: widget.builder(_ctrl),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: !_more,
              child: AnimatedOpacity(
                opacity: _more ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  height: 56,
                  alignment: Alignment.bottomCenter,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Kort.paper.withValues(alpha: 0), Kort.paper],
                    ),
                  ),
                  child: GestureDetector(
                    onTap: () => _ctrl.animateTo(
                      _ctrl.position.maxScrollExtent,
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOut,
                    ),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Kort.ink,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
