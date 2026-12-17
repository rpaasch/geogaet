import Flutter
import GoogleMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GeoGaetNative") else {
      return
    }

    // Dart sender Google Maps-nøglen hertil ved opstart (fra --dart-define=MAPS_API_KEY).
    let config = FlutterMethodChannel(name: "geogaet/config", binaryMessenger: registrar.messenger())
    config.setMethodCallHandler { call, result in
      if call.method == "setApiKey", let key = call.arguments as? String {
        GMSServices.provideAPIKey(key)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    registrar.register(StreetViewFactory(), withId: "geogaet/streetview")
  }
}

/// Opretter Street View-panoramaer til Flutter-widget'en StreetViewPanorama.
class StreetViewFactory: NSObject, FlutterPlatformViewFactory {
  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let params = args as? [String: Any]
    return StreetViewPlatformView(frame: frame, panoId: params?["panoId"] as? String)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class StreetViewPlatformView: NSObject, FlutterPlatformView {
  private let container: UIView
  private let panorama: GMSPanoramaView

  init(frame: CGRect, panoId: String?) {
    // Panoramaet ligger i en container, der følger med, når vinduet ændrer størrelse
    // (fx når iPhone Duo foldes ud og sammen).
    container = UIView(frame: frame)
    container.backgroundColor = .black
    panorama = GMSPanoramaView(frame: container.bounds)
    panorama.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    panorama.streetNamesHidden = true  // vejnavne ville afsløre svaret
    panorama.navigationLinksHidden = false
    panorama.orientationGestures = true
    panorama.zoomGestures = true
    panorama.navigationGestures = true
    container.addSubview(panorama)
    super.init()
    if let panoId = panoId {
      panorama.move(toPanoramaID: panoId)
    }
  }

  func view() -> UIView {
    return container
  }
}
