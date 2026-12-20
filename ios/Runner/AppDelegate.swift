import AVFoundation
import BackgroundTasks
import Flutter
import LocalAuthentication
import MediaPlayer
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let appInfoChannelName = "com.rennv.nimexxv2/app_info"
  private let platformUtilsChannelName = "com.rennv.nimexxv2/platform_utils"
  private let refreshTaskIdentifier = "id.nimexx.app.refresh"

  private var platformChannel: FlutterMethodChannel?
  private var pendingDeepLinkUri: String?
  private var pendingNotificationExtras: [String: String]?
  private var initialScreenBrightness: CGFloat?
  private var currentIsPlaying = false
  private var hiddenVolumeView: MPVolumeView?
  private var isRemoteCommandsRegistered = false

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
    if let remoteUserInfo = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
      let extracted = extractNotificationExtras(from: remoteUserInfo)
      if !extracted.isEmpty {
        pendingNotificationExtras = extracted
      }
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
    setupRemoteCommandCenter()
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
        let args = call.arguments as? [String: Any]
        let value = args?["value"] as? Double ?? 0.5
        self.setSystemMediaVolume(value, result: result)
      case "hasAudioPermission":
        result(AVAudioSession.sharedInstance().recordPermission == .granted)
      case "requestAudioPermission":
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
          DispatchQueue.main.async {
            result(granted)
          }
        }
      case "setVoiceAudioRoute":
        let args = call.arguments as? [String: Any]
        let speaker = (args?["speaker"] as? Bool) ?? true
        result(self.configureVoiceAudioSession(preferSpeaker: speaker))
      case "restorePlaybackAudioRoute":
        self.configurePlaybackAudioSession()
        result(true)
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
      case "updateMediaNotification":
        let args = call.arguments as? [String: Any]
        let title = (args?["title"] as? String) ?? "Nimexx"
        let subtitle = (args?["subtitle"] as? String) ?? ""
        let isPlaying = (args?["isPlaying"] as? Bool) ?? false
        let hasNext = (args?["hasNext"] as? Bool) ?? false
        self.currentIsPlaying = isPlaying
        let durationMs = (args?["durationMs"] as? NSNumber)?.doubleValue ?? 0
        let positionMs = (args?["positionMs"] as? NSNumber)?.doubleValue ?? 0
        self.configurePlaybackAudioSessionIfNeeded()
        var info: [String: Any] = [
          MPMediaItemPropertyTitle: title,
          MPMediaItemPropertyArtist: subtitle,
          MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if durationMs > 0 {
          info[MPMediaItemPropertyPlaybackDuration] = durationMs / 1000.0
        }
        if positionMs >= 0 {
          info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = positionMs / 1000.0
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = hasNext
        result(true)
      case "clearMediaNotification":
        self.currentIsPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = false
        result(true)
      case "updateScheduleWidget":
        result(true)
      case "consumePendingLaunchPayload":
        var payload: [String: Any] = [:]
        if let extras = self.pendingNotificationExtras {
          payload["extras"] = extras
          self.pendingNotificationExtras = nil
        }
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
    let finish: (Bool) -> Void = { success in
      DispatchQueue.main.async {
        guard !finished else { return }
        finished = true
        task.setTaskCompleted(success: success)
      }
    }
    task.expirationHandler = {
      finish(false)
    }
    DispatchQueue.main.async { [weak self] in
      guard let channel = self?.platformChannel else {
        finish(false)
        return
      }
      channel.invokeMethod("onBackgroundRefresh", arguments: nil) { _ in
        finish(true)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 20.0) {
        finish(false)
      }
    }
  }

  private func configurePlaybackAudioSessionIfNeeded() {
    let session = AVAudioSession.sharedInstance()
    if session.category == .playAndRecord {
      return
    }
    configurePlaybackAudioSession()
  }

  private func configureVoiceAudioSession(preferSpeaker: Bool) -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      var options: AVAudioSession.CategoryOptions = [
        .mixWithOthers,
        .allowBluetooth,
        .allowBluetoothA2DP,
        .allowAirPlay,
      ]
      if preferSpeaker {
        options.insert(.defaultToSpeaker)
      }
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: options)

      let hasExternalOutput = session.currentRoute.outputs.contains { port in
        switch port.portType {
        case .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .headphones, .usbAudio:
          return true
        default:
          return false
        }
      }
      if preferSpeaker && !hasExternalOutput {
        try session.overrideOutputAudioPort(.speaker)
      } else {
        try session.overrideOutputAudioPort(.none)
      }
      try session.setActive(true)
      return true
    } catch {
      NSLog("Nimexx voice AVAudioSession setup failed: \(error.localizedDescription)")
      return false
    }
  }

  private func configurePlaybackAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.overrideOutputAudioPort(.none)
      try session.setCategory(.playback, mode: .moviePlayback)
      try session.setActive(true)
    } catch {
      NSLog("Nimexx AVAudioSession setup failed: \(error.localizedDescription)")
    }
  }

  private func setupRemoteCommandCenter() {
    guard !isRemoteCommandsRegistered else { return }
    isRemoteCommandsRegistered = true
    UIApplication.shared.beginReceivingRemoteControlEvents()

    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.pauseCommand.isEnabled = true
    center.togglePlayPauseCommand.isEnabled = true
    center.nextTrackCommand.isEnabled = false
    center.changePlaybackPositionCommand.isEnabled = true

    center.playCommand.addTarget { [weak self] _ in
      guard let self = self else { return .commandFailed }
      if !self.currentIsPlaying {
        self.platformChannel?.invokeMethod("onMediaAction", arguments: "play_pause")
      }
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      guard let self = self else { return .commandFailed }
      if self.currentIsPlaying {
        self.platformChannel?.invokeMethod("onMediaAction", arguments: "play_pause")
      }
      return .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.platformChannel?.invokeMethod("onMediaAction", arguments: "play_pause")
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.platformChannel?.invokeMethod("onMediaAction", arguments: "next")
      return .success
    }
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let self = self,
            let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      let targetMs = max(0, Int((posEvent.positionTime * 1000.0).rounded()))
      self.platformChannel?.invokeMethod("onMediaAction", arguments: "seek:\(targetMs)")
      return .success
    }
  }

  private func extractNotificationExtras(from userInfo: [AnyHashable: Any]) -> [String: String] {
    let relevantKeys = [
      "type",
      "openRoute",
      "endpoint",
      "animeEndpoint",
      "animeTitle",
      "episodeId",
      "episodeTitle",
      "thumbUrl",
      "senderId",
      "senderName",
      "senderAvatar",
      "peerId",
      "roomId",
      "fromUserId",
      "commentId",
      "partyCode",
    ]
    var extracted: [String: String] = [:]
    for key in relevantKeys {
      if let raw = userInfo[key] {
        let value = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
          extracted[key] = value
        }
      }
    }
    return extracted
  }

  private func setSystemMediaVolume(_ value: Double, result: @escaping FlutterResult) {
    let clamped = Float(min(max(value, 0.0), 1.0))
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      if self.hiddenVolumeView == nil {
        let volumeView = MPVolumeView(
          frame: CGRect(x: -1000, y: -1000, width: 1, height: 1)
        )
        volumeView.alpha = 0.01
        volumeView.isUserInteractionEnabled = false
        let targetWindow = self.window
          ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
        targetWindow?.addSubview(volumeView)
        self.hiddenVolumeView = volumeView
      }
      if let slider = self.hiddenVolumeView?.subviews.first(where: { $0 is UISlider })
        as? UISlider
      {
        slider.value = clamped
        slider.sendActions(for: .valueChanged)
        result(true)
      } else {
        result(false)
      }
    }
  }

  private func resolveAppStorageDir() -> String? {
    let fm = FileManager.default
    guard var baseUrl = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    if !fm.fileExists(atPath: baseUrl.path) {
      try? fm.createDirectory(at: baseUrl, withIntermediateDirectories: true)
    }
    var offlineUrl = baseUrl.appendingPathComponent("nimexx_offline", isDirectory: true)
    if !fm.fileExists(atPath: offlineUrl.path) {
      try? fm.createDirectory(at: offlineUrl, withIntermediateDirectories: true)
    }
    var excludeValues = URLResourceValues()
    excludeValues.isExcludedFromBackup = true
    try? baseUrl.setResourceValues(excludeValues)
    try? offlineUrl.setResourceValues(excludeValues)
    return baseUrl.path
  }
}
