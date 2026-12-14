import AVFoundation
import BackgroundTasks
import Flutter
import LocalAuthentication
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let appInfoChannelName = "com.rennv.nimexxv2/app_info"
  private let platformUtilsChannelName = "com.rennv.nimexxv2/platform_utils"
  private let refreshTaskIdentifier = "id.nimexx.app.refresh"

  private var platformChannel: FlutterMethodChannel?
  private var pendingDeepLinkUri: String?
  private var initialScreenBrightness: CGFloat?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    registerBackgroundRefreshTask()

    if let url = launchOptions?[.url] as? URL,
       url.scheme?.lowercased() == "nimexx" {
      pendingDeepLinkUri = url.absoluteString
    }

    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      registerChannels(with: controller)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme?.lowercased() == "nimexx" {
      let uriString = url.absoluteString
      if let channel = platformChannel {
        channel.invokeMethod("onDeepLinkUri", arguments: uriString)
      } else {
        pendingDeepLinkUri = uriString
      }
    }
    return super.application(app, open: url, options: options)
  }

  private func registerChannels(with controller: FlutterViewController) {
    let messenger = controller.binaryMessenger

    let appInfoChannel = FlutterMethodChannel(
      name: appInfoChannelName,
      binaryMessenger: messenger
    )
    appInfoChannel.setMethodCallHandler { call, result in
      guard call.method == "getAppVersion" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let info = Bundle.main.infoDictionary
      let versionName = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
      let buildRaw = (info?["CFBundleVersion"] as? String) ?? "1"
      let buildNumber = Int(buildRaw) ?? 1
      result([
        "versionName": versionName,
        "buildNumber": buildNumber,
      ])
    }

    let pChannel = FlutterMethodChannel(
      name: platformUtilsChannelName,
      binaryMessenger: messenger
    )
    platformChannel = pChannel
    pChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "getAppStorageDir":
        result(self.resolveAppStorageDir())
      case "getScreenBrightness":
        let screen = self.window?.windowScene?.screen ?? UIScreen.main
        result(Double(screen.brightness))
      case "setScreenBrightness":
        let args = call.arguments as? [String: Any]
        let value = args?["value"] as? Double ?? -1.0
        let screen = self.window?.windowScene?.screen ?? UIScreen.main
        if value < 0 {
          if let original = self.initialScreenBrightness {
            screen.brightness = original
            self.initialScreenBrightness = nil
          }
        } else {
          if self.initialScreenBrightness == nil {
            self.initialScreenBrightness = screen.brightness
          }
          screen.brightness = CGFloat(min(max(value, 0.03), 1.0))
        }
        result(true)
      case "getMediaVolume":
        result(Double(AVAudioSession.sharedInstance().outputVolume))
      case "setMediaVolume":
        // iOS does not provide a public API to override hardware media volume directly.
        result(false)
      case "hasAudioPermission":
        result(AVAudioSession.sharedInstance().recordPermission == .granted)
      case "requestAudioPermission":
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
          DispatchQueue.main.async {
            result(granted)
          }
        }
      case "canUseBiometrics":
        let context = LAContext()
        var error: NSError?
        result(context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error))
      case "authenticateBiometric":
        let args = call.arguments as? [String: Any]
        let reason = (args?["subtitle"] as? String)
          ?? (args?["title"] as? String)
          ?? "Verifikasi identitas untuk membuka Nimexx"
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
          DispatchQueue.main.async {
            result(success)
          }
        }
      case "updateMediaNotification", "clearMediaNotification", "updateScheduleWidget":
        result(true)
      case "consumePendingLaunchPayload":
        var payload: [String: Any] = [:]
        if let deepLink = self.pendingDeepLinkUri {
          payload["deepLink"] = deepLink
          self.pendingDeepLinkUri = nil
        }
        result(payload)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    scheduleBackgroundRefreshTask()
    super.applicationDidEnterBackground(application)
  }

  private func registerBackgroundRefreshTask() {
    if #available(iOS 13.0, *) {
      BGTaskScheduler.shared.register(
        forTaskWithIdentifier: refreshTaskIdentifier,
        using: nil
      ) { [weak self] task in
        guard let refreshTask = task as? BGAppRefreshTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self?.handleBackgroundRefreshTask(refreshTask)
      }
    }
  }

  private func scheduleBackgroundRefreshTask() {
    if #available(iOS 13.0, *) {
      let request = BGAppRefreshTaskRequest(identifier: refreshTaskIdentifier)
      request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
      try? BGTaskScheduler.shared.submit(request)
    }
  }

  @available(iOS 13.0, *)
  private func handleBackgroundRefreshTask(_ task: BGAppRefreshTask) {
    scheduleBackgroundRefreshTask()
    var finished = false
    task.expirationHandler = {
      finished = true
      task.setTaskCompleted(success: false)
    }
    DispatchQueue.main.async { [weak self] in
      self?.platformChannel?.invokeMethod("onBackgroundRefresh", arguments: nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) {
        if !finished {
          finished = true
          task.setTaskCompleted(success: true)
        }
      }
    }
  }

  private func resolveAppStorageDir() -> String? {
    let fm = FileManager.default
    guard let baseUrl = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    if !fm.fileExists(atPath: baseUrl.path) {
      try? fm.createDirectory(at: baseUrl, withIntermediateDirectories: true)
    }
    return baseUrl.path
  }
}
