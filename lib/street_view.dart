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
  const StreetViewPanorama({super.key, required this.panoId});

  final String panoId;

  @override
  Widget build(BuildContext context) {
    final params = <String, dynamic>{'panoId': panoId};
    final gestures = <Factory<OneSequenceGestureRecognizer>>{
      Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
    };

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return UiKitView(
        key: ValueKey(panoId),
        viewType: _viewType,
        creationParams: params,
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: gestures,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      // Hybrid composition, da panoramaet tegnes på en SurfaceView.
      return PlatformViewLink(
        key: ValueKey(panoId),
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
