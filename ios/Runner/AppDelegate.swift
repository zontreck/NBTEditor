import Flutter
import UIKit
import flutter_local_notifications
import shared_preferences_foundation
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    // Always, and before the launch is over: iOS ends an app that schedules a
    // task it doesn't know. The name is also in notifier.dart and Info.plist.
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "com.zontreck.nbtedit.notices",
      earliestBeginInSeconds: NSNumber(value: 3 * 60 * 60)
    )
    // Looking for announcements while the app is closed needs only these. The
    // others would start things, such as the store.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      if let registrar = registry.registrar(forPlugin: "FlutterLocalNotificationsPlugin") {
        FlutterLocalNotificationsPlugin.register(with: registrar)
      }
      if let registrar = registry.registrar(forPlugin: "SharedPreferencesPlugin") {
        SharedPreferencesPlugin.register(with: registrar)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    ICloudDocuments.register(with: engineBridge.applicationRegistrar.messenger())
  }
}
