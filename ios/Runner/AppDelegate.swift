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

class StreetViewPlatformView: NSObject, FlutterPlatformView, GMSPanoramaViewDelegate {
  private let container: UIView
  private var panorama: GMSPanoramaView
  private let panoId: String?
  private var loaded = false
  private var attempts = 0

  init(frame: CGRect, panoId: String?) {
    // Panoramaet ligger i en container, der følger med, når vinduet ændrer størrelse
    // (fx når iPhone Duo foldes ud og sammen).
    container = UIView(frame: frame)
    container.backgroundColor = .black
    self.panoId = panoId
    panorama = StreetViewPlatformView.makePanorama(frame: container.bounds)
    super.init()
    panorama.delegate = self
    container.addSubview(panorama)
    load()
  }

  private static func makePanorama(frame: CGRect) -> GMSPanoramaView {
    let p = GMSPanoramaView(frame: frame)
    p.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    p.streetNamesHidden = true  // vejnavne ville afsløre svaret
    p.navigationLinksHidden = false
    p.orientationGestures = true
    p.zoomGestures = true
    p.navigationGestures = true
    return p
  }

  /// Indlæser panoramaet. Nogle gange når SDK'et ikke at hente det (sort skærm),
  /// så vi prøver igen – sidste gang med et helt nyt panorama-view.
  private func load() {
    guard let panoId = panoId else { return }
    attempts += 1
    panorama.move(toPanoramaID: panoId)
    let attempt = attempts
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
      guard let self = self, !self.loaded, self.attempts == attempt, attempt < 4 else { return }
      self.retry(fresh: attempt >= 2)
    }
  }

  private func retry(fresh: Bool) {
    if fresh {
      panorama.delegate = nil
      panorama.removeFromSuperview()
      panorama = StreetViewPlatformView.makePanorama(frame: container.bounds)
      panorama.delegate = self
      container.addSubview(panorama)
    }
    load()
  }

  func panoramaView(_ view: GMSPanoramaView, didMoveTo panorama: GMSPanorama?) {
    if panorama != nil { loaded = true }
  }

  func panoramaView(_ view: GMSPanoramaView, error: Error, onMoveToPanoramaID panoramaID: String) {
    guard !loaded, attempts < 4 else { return }
    let attempt = attempts
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
      guard let self = self, !self.loaded, self.attempts == attempt else { return }
      self.retry(fresh: attempt >= 2)
    }
  }

  func view() -> UIView {
    return container
  }
}
