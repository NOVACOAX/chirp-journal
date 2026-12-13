import UIKit
import Flutter



@main
@objc class AppDelegate: FlutterAppDelegate {
  private var videoChannel: VideoChannel?
  private var dictationChannel: DictationChannel?
  private var vaultChannel: VaultChannel?
  /// Covers the app switcher's picture while the vault is open.
  private var vaultCover: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
     if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "ChirpVideoChannel") {
      videoChannel = VideoChannel(messenger: registrar.messenger())
    }
    if let registrar = registrar(forPlugin: "ChirpDictationChannel") {
      dictationChannel = DictationChannel(messenger: registrar.messenger())
    }
    if let registrar = registrar(forPlugin: "ChirpVaultChannel") {
      vaultChannel = VaultChannel(messenger: registrar.messenger())
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    super.applicationWillResignActive(application)
    guard VaultChannel.secure, vaultCover == nil, let window = self.window else { return }
    let cover = UIView(frame: window.bounds)
    cover.backgroundColor = .systemBackground
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(cover)
    vaultCover = cover
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    vaultCover?.removeFromSuperview()
    vaultCover = nil
  }
}
