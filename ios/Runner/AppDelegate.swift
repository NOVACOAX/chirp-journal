import UIKit
import Flutter



@main
@objc class AppDelegate: FlutterAppDelegate {
  private var videoChannel: VideoChannel?
  private var dictationChannel: DictationChannel?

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
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
