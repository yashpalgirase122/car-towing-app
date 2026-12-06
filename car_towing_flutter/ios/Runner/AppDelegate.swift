import CoreLocation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, CLLocationManagerDelegate {
  private let locationManager = CLLocationManager()
  private var pendingLocationResult: FlutterResult?
  private var locationTimer: Timer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let storageChannel = FlutterMethodChannel(
      name: "com.cartowing.app/storage",
      binaryMessenger: messenger
    )
    storageChannel.setMethodCallHandler { call, result in
      let defaults = UserDefaults.standard
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "getString":
        if let key = args?["key"] as? String {
          result(defaults.string(forKey: key))
        } else {
          result(nil)
        }
      case "setString":
        if let key = args?["key"] as? String, let val = args?["value"] as? String {
          defaults.set(val, forKey: key)
        }
        result(true)
      case "remove":
        if let key = args?["key"] as? String {
          defaults.removeObject(forKey: key)
        }
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let locationChannel = FlutterMethodChannel(
      name: "com.cartowing.app/location",
      binaryMessenger: messenger
    )
    locationManager.delegate = self
    locationManager.desiredAccuracy = kCLLocationAccuracyBest

    locationChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      if call.method == "getCurrentLocation" {
        self.handleGetCurrentLocation(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleGetCurrentLocation(result: @escaping FlutterResult) {
    if !CLLocationManager.locationServicesEnabled() {
      result(FlutterError(
        code: "GPS_DISABLED",
        message: "Location Services are disabled on this iPhone. Enable them in Settings.",
        details: nil
      ))
      return
    }

    let status = locationManager.authorizationStatus
    switch status {
    case .denied, .restricted:
      result(FlutterError(
        code: "PERMISSION_DENIED",
        message: "Location permission denied. Enable When In Use access in Settings.",
        details: nil
      ))
    case .notDetermined:
      pendingLocationResult = result
      locationManager.requestWhenInUseAuthorization()
    case .authorizedWhenInUse, .authorizedAlways:
      requestSingleFix(result: result)
    @unknown default:
      result(FlutterError(code: "GPS_ERROR", message: "Unsupported location state.", details: nil))
    }
  }

  private func requestSingleFix(result: @escaping FlutterResult) {
    pendingLocationResult = result
    locationTimer?.invalidate()
    locationTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
      guard let self = self, let res = self.pendingLocationResult else { return }
      self.pendingLocationResult = nil
      self.locationManager.stopUpdatingLocation()
      res(FlutterError(code: "TIMEOUT", message: "GPS request timed out. Please try again.", details: nil))
    }
    locationManager.requestLocation()
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard let res = pendingLocationResult else { return }
    let status = manager.authorizationStatus
    if status == .authorizedWhenInUse || status == .authorizedAlways {
      requestSingleFix(result: res)
    } else if status == .denied || status == .restricted {
      pendingLocationResult = nil
      res(FlutterError(
        code: "PERMISSION_DENIED",
        message: "Location permission denied. Enable access in iPhone Settings.",
        details: nil
      ))
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let loc = locations.last, let res = pendingLocationResult else { return }
    locationTimer?.invalidate()
    pendingLocationResult = nil
    res([
      "lat": loc.coordinate.latitude,
      "lng": loc.coordinate.longitude,
      "accuracy": loc.horizontalAccuracy
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    guard let res = pendingLocationResult else { return }
    locationTimer?.invalidate()
    pendingLocationResult = nil
    res(FlutterError(code: "GPS_ERROR", message: error.localizedDescription, details: nil))
  }
}
