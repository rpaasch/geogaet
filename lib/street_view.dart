import 'l10n.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

const _viewType = 'geogaet/streetview';

/// Viser et Google Street View-panorama via native kode:
/// GMSPanoramaView på iOS og StreetViewPanoramaView på Android.
/// Vejnavne er skjult, så de ikke afslører svaret.
class StreetViewPanorama extends StatelessWidget {
  const StreetViewPanorama({super.key, required this.panoId, this.reset = 0});

  final String panoId;

  /// Ændres tallet, bygges panoramaet forfra – og man står på startstedet igen.
  final int reset;

  @override
  Widget build(BuildContext context) {
    final params = <String, dynamic>{'panoId': panoId};
    final gestures = <Factory<OneSequenceGestureRecognizer>>{
      Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
    };

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UiKitView(
        key: ValueKey('$panoId#$reset'),
        viewType: _viewType,
        creationParams: params,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: gestures,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      // Hybrid composition, da panoramaet tegnes på en SurfaceView.
      return PlatformViewLink(
        key: ValueKey('$panoId#$reset'),
        viewType: _viewType,
        surfaceFactory: (context, controller) => AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: gestures,
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        ),
        onCreatePlatformView: (params0) {
          return PlatformViewsService.initExpensiveAndroidView(
              id: params0.id,
              viewType: _viewType,
              layoutDirection: TextDirection.ltr,
              creationParams: params,
              creationParamsCodec: const StandardMessageCodec(),
              onFocus: () => params0.onFocusChanged(true),
            )
            ..addOnPlatformViewCreatedListener(params0.onPlatformViewCreated)
            ..create();
        },
      );
    }

    return Center(child: Text(tr('Street View virker kun på iOS og Android.')));
  }
}

/// Giver Google Maps-nøglen til iOS-SDK'et. Kaldes før det første kort vises.
Future<void> provideIosApiKey(String key) async {
  if (defaultTargetPlatform != TargetPlatform.iOS || key.isEmpty) return;
  const channel = MethodChannel('geogaet/config');
  for (var i = 0; i < 20; i++) {
    try {
      await channel.invokeMethod('setApiKey', key);
      return;
    } on MissingPluginException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

/// Street View med en knap, der sender en tilbage til, hvor runden startede.
class StreetViewWithReset extends StatefulWidget {
  const StreetViewWithReset({
    super.key,
    required this.panoId,
    this.bottomInset = 110,
  });

  final String panoId;

  /// Afstand fra bunden, så knappen ligger over "Gæt på kortet".
  final double bottomInset;

  @override
  State<StreetViewWithReset> createState() => _StreetViewWithResetState();
}

class _StreetViewWithResetState extends State<StreetViewWithReset> {
  int _reset = 0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: StreetViewPanorama(panoId: widget.panoId, reset: _reset),
        ),
        Positioned(
          right: 16,
          bottom: widget.bottomInset + MediaQuery.of(context).padding.bottom,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: tr('Tilbage til start'),
              iconSize: 28,
              padding: const EdgeInsets.all(12),
              icon: const Icon(Icons.restart_alt_rounded, color: Colors.white),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _reset++);
              },
            ),
          ),
        ),
      ],
    );
  }
}
