import ActivityKit
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Talks to lib/notifications/live_activity.dart: the tokens the church's server needs to start
  /// and end "We're live" on the Lock Screen, and "open the live stream" when the card is tapped.
  private var liveChannel: FlutterMethodChannel?
  private var startToken: String?
  private var activityToken: String?
  private var pendingRoute: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets the app show its notifications while it's open (reminders and pushes).
    UNUserNotificationCenter.current().delegate = self
    watchLiveActivityTokens()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "BethelLive")?.messenger() else { return }
    let channel = FlutterMethodChannel(name: "bethel/live", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      if call.method == "state" {
        result(["start": self.startToken as Any, "activity": self.activityToken as Any, "route": self.pendingRoute as Any])
        self.pendingRoute = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    liveChannel = channel
  }

  /// bethelprayerhouse://live from the Lock Screen card or the Dynamic Island.
  override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if url.scheme == "bethelprayerhouse" {
      let route = url.host ?? "live"
      if let channel = liveChannel {
        channel.invokeMethod("open", arguments: route)
      } else {
        pendingRoute = route
      }
      return true
    }
    return super.application(app, open: url, options: options)
  }

  private func send() {
    liveChannel?.invokeMethod("tokens", arguments: ["start": startToken as Any, "activity": activityToken as Any])
  }

  private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

  private func watchLiveActivityTokens() {
    if #available(iOS 17.2, *) {
      Task { @MainActor in
        for await data in Activity<BethelLiveAttributes>.pushToStartTokenUpdates {
          self.startToken = self.hex(data)
          self.send()
        }
      }
    }
    if #available(iOS 16.2, *) {
      Task { @MainActor in
        for await activity in Activity<BethelLiveAttributes>.activityUpdates {
          Task { @MainActor in
            for await data in activity.pushTokenUpdates {
              self.activityToken = self.hex(data)
              self.send()
            }
          }
        }
      }
    }
  }
}
