import AVFoundation
import Flutter
import UIKit

/// The `chirp/video` channel: trims One second a day clips and makes the
/// movie with AVFoundation. Errors use the codes `too_short`, `failed` and
/// `cancelled` (see lib/services/video_native.dart).
final class VideoChannel: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var export: AVAssetExportSession?
  private var cancelled = false

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "chirp/video", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    FlutterEventChannel(name: "chirp/video/progress", binaryMessenger: messenger)
      .setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "durationMs":
      let asset = AVURLAsset(url: URL(fileURLWithPath: args["path"] as! String))
      result(Int(CMTimeGetSeconds(asset.duration) * 1000))
    case "firstFrame":
      firstFrame(args["path"] as! String, dst: args["dst"] as! String, result: result)
    case "trim":
      trim(
        src: args["src"] as! String,
        startMs: (args["startMs"] as! NSNumber).int64Value,
        lengthMs: (args["lengthMs"] as! NSNumber).int64Value,
        dst: args["dst"] as! String,
        result: result)
    case "cancel":
      cancelled = true
      export?.cancelExport()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func firstFrame(_ path: String, dst: String, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: 480, height: 480)
      do {
        let image = try generator.copyCGImage(at: .zero, actualTime: nil)
        let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
        try data?.write(to: URL(fileURLWithPath: dst))
        DispatchQueue.main.async { result(dst) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func trim(
    src: String, startMs: Int64, lengthMs: Int64, dst: String, result: @escaping FlutterResult
  ) {
    let asset = AVURLAsset(url: URL(fileURLWithPath: src))
    let durationMs = Int64(CMTimeGetSeconds(asset.duration) * 1000)
    if durationMs < 1000 {
      result(FlutterError(code: "too_short", message: "Shorter than a second", details: nil))
      return
    }
    // * The 1080p preset shrinks bigger sources and leaves smaller ones be.
    guard
      let session = AVAssetExportSession(
        asset: asset, presetName: AVAssetExportPreset1920x1080)
    else {
      result(FlutterError(code: "failed", message: "No export session", details: nil))
      return
    }
    let out = URL(fileURLWithPath: dst)
    try? FileManager.default.removeItem(at: out)
    session.outputURL = out
    session.outputFileType = .mp4
    session.timeRange = CMTimeRange(
      start: CMTime(value: startMs, timescale: 1000),
      duration: CMTime(value: min(lengthMs, durationMs - startMs), timescale: 1000))
    cancelled = false
    export = session
    session.exportAsynchronously { [weak self] in
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.export = nil
        switch session.status {
        case .completed:
          result(nil)
        case .cancelled:
          try? FileManager.default.removeItem(at: out)
          result(FlutterError(code: "cancelled", message: "Cancelled", details: nil))
        default:
          try? FileManager.default.removeItem(at: out)
          result(
            FlutterError(
              code: self.cancelled ? "cancelled" : "failed",
              message: session.error?.localizedDescription, details: nil))
        }
      }
    }
  }
}
