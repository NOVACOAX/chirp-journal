import UIKit
import Network
import Flutter



@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var videoChannel: VideoChannel?
  private var dictationChannel: DictationChannel?
  private var vaultChannel: VaultChannel?
  private var cameraChannel: CameraChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
     if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// With scenes the engine starts after launch, so plugins and Chirp's own
  /// channels are set up here.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let plugins = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: plugins)
    if let registrar = plugins.registrar(forPlugin: "ChirpVideoChannel") {
      videoChannel = VideoChannel(messenger: registrar.messenger())
    }
    if let registrar = plugins.registrar(forPlugin: "ChirpDictationChannel") {
      dictationChannel = DictationChannel(messenger: registrar.messenger())
    }
    if let registrar = plugins.registrar(forPlugin: "ChirpVaultChannel") {
      vaultChannel = VaultChannel(messenger: registrar.messenger())
    }
    if let registrar = plugins.registrar(forPlugin: "ChirpCameraChannel") {
      cameraChannel = CameraChannel(messenger: registrar.messenger())
    }
    if let registrar = plugins.registrar(forPlugin: "ChirpDeviceChannel") {
      // chirp/device: what the on-device AI needs to know (see DeviceChannel.kt).
      FlutterMethodChannel(name: "chirp/device", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          if call.method == "batteryLow" {
            let device = UIDevice.current
            device.isBatteryMonitoringEnabled = true
            let low = ProcessInfo.processInfo.isLowPowerModeEnabled
              || (device.batteryState == .unplugged && device.batteryLevel >= 0
                && device.batteryLevel < 0.2)
            return result(low)
          }
          if call.method == "unmetered" {
            // Wi-Fi or another connection that isn't billed by the byte.
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
              monitor.cancel()
              DispatchQueue.main.async { result(!path.isExpensive && !path.isConstrained) }
            }
            monitor.start(queue: DispatchQueue.global())
            return
          }
          guard call.method == "info" else { return result(FlutterMethodNotImplemented) }
          let home = URL(fileURLWithPath: NSHomeDirectory())
          let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
          var cactusOk = false
          if #available(iOS 27.2, *) { cactusOk = true }  // libcactus.a targets 27.2
          result([
            "ram": Int(ProcessInfo.processInfo.physicalMemory),
            "arm64": true,
            "free": Int(free),
            "cactusOk": cactusOk,
          ])
        }
    }
  }
}

/// The app's one window. iOS apps built with the iOS 27 SDK must use scenes,
/// or the system stops them at launch. Named in Info.plist.
class SceneDelegate: FlutterSceneDelegate {
  /// Covers the app switcher's picture while the vault is open.
  private var vaultCover: UIView?

  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    guard VaultChannel.secure, vaultCover == nil, let window = self.window else { return }
    let cover = UIView(frame: window.bounds)
    cover.backgroundColor = .systemBackground
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(cover)
    vaultCover = cover
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    vaultCover?.removeFromSuperview()
    vaultCover = nil
  }
}
