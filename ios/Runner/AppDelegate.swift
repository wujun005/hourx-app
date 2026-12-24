import firebase_messaging
import FirebaseMessaging
import Flutter
import GoogleMaps
import GooglePlaces
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let places = GooglePlacesBridge()
  private var mapsConfigured = false
  private var awaitingOptedInAPNSToken = false
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let key = Bundle.main.object(forInfoDictionaryKey: "HourXGoogleMapsApiKey") as? String,
      !key.isEmpty, !key.hasPrefix("$(")
    {
      mapsConfigured = GMSServices.provideAPIKey(key)
      places.configure(apiKey: key)
    }
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    if awaitingOptedInAPNSToken {
      awaitingOptedInAPNSToken = false
      // FlutterFire otherwise holds this token while Firebase auto-init is off.
      Messaging.messaging().setAPNSToken(deviceToken, type: .unknown)
    }
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let pushRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "HourXPushNotifications") {
      FlutterMethodChannel(name: "hourx/push_notifications", binaryMessenger: pushRegistrar.messenger())
        .setMethodCallHandler { call, result in
          switch call.method {
          case "registerWithAPNs":
            self.awaitingOptedInAPNSToken = true
            UIApplication.shared.registerForRemoteNotifications()
            result(nil)
          case "openSettings":
            let settings = if #available(iOS 16.0, *) {
              UIApplication.openNotificationSettingsURLString
            } else {
              UIApplication.openSettingsURLString
            }
            if let url = URL(string: settings) {
              UIApplication.shared.open(url)
            }
            result(nil)
          case "clearDelivered":
            self.awaitingOptedInAPNSToken = false
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            result(nil)
          default:
            result(FlutterMethodNotImplemented)
          }
        }
    }
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HourXMapsConfiguration") else { return }
    let configured = mapsConfigured
    FlutterMethodChannel(name: "hourx/maps_configuration", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        switch call.method {
        case "isConfigured":
          result(configured)
        case "getMapLicenses":
          result([
            GMSServices.openSourceLicenseInfo(),
            GMSPlacesClient.openSourceLicenseInfo(),
          ].joined(separator: "\n\n"))
        default:
          self.places.handle(call, result: result)
        }
      }
  }
}
