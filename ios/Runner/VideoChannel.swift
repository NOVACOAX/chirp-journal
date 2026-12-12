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
    case "videoSize":
      let path = args["path"] as! String
      DispatchQueue.global(qos: .userInitiated).async {
        let size = Self.shownSize(AVURLAsset(url: URL(fileURLWithPath: path)))
        DispatchQueue.main.async {
          result(size.map { ["width": Int($0.width), "height": Int($0.height)] })
        }
      }
    case "audioLevel":
      let path = args["path"] as! String
      DispatchQueue.global(qos: .userInitiated).async {
        let level = Self.audioLevel(AVURLAsset(url: URL(fileURLWithPath: path)))
        DispatchQueue.main.async { result(level) }
      }
    case "makeMovie":
      makeMovie(args, result: result)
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

  // MARK: - Movie

  /// The first video track's size as shown (its transform applied).
  static func shownSize(_ asset: AVAsset) -> CGSize? {
    guard let track = asset.tracks(withMediaType: .video).first else { return nil }
    let r = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
    return CGSize(width: abs(r.width), height: abs(r.height))
  }

  private static let floatPCM: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVLinearPCMBitDepthKey: 32,
    AVLinearPCMIsFloatKey: true,
    AVLinearPCMIsNonInterleaved: false,
    AVLinearPCMIsBigEndianKey: false,
  ]

  /// RMS and peak of the sound in dBFS, or nil when there's none.
  static func audioLevel(_ asset: AVAsset) -> [String: Double]? {
    guard let track = asset.tracks(withMediaType: .audio).first,
      let reader = try? AVAssetReader(asset: asset)
    else { return nil }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: floatPCM)
    reader.add(output)
    guard reader.startReading() else { return nil }
    var sum = 0.0
    var count = 0
    var peak: Float = 0
    while let sb = output.copyNextSampleBuffer() {
      for v in samples(sb) {
        sum += Double(v * v)
        peak = max(peak, abs(v))
        count += 1
      }
    }
    if count == 0 { return nil }
    func db(_ v: Double) -> Double { v <= 1e-9 ? -120 : 20 * log10(v) }
    return ["rmsDb": db((sum / Double(count)).squareRoot()), "peakDb": db(Double(peak))]
  }

  private static func samples(_ sb: CMSampleBuffer) -> [Float] {
    guard let block = CMSampleBufferGetDataBuffer(sb) else { return [] }
    let length = CMBlockBufferGetDataLength(block)
    var data = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
    data.withUnsafeMutableBytes { raw in
      _ = CMBlockBufferCopyDataBytes(
        block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
    }
    return data
  }

  private struct Failure: Error { let message: String }

  private func makeMovie(_ args: [String: Any], result: @escaping FlutterResult) {
    let clips = (args["clips"] as? [[String: Any]]) ?? []
    let outroDir = args["outroFramesDir"] as! String
    let fps = Int32((args["outroFps"] as! NSNumber).intValue)
    let size = CGSize(
      width: (args["width"] as! NSNumber).intValue, height: (args["height"] as! NSNumber).intValue)
    let keepSound = args["keepSound"] as! Bool
    let dst = URL(fileURLWithPath: args["dst"] as! String)
    cancelled = false
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let session = try self.buildMovie(
          clips: clips, outroDir: outroDir, fps: fps, size: size, keepSound: keepSound, dst: dst)
        DispatchQueue.main.async { self.export(session, dst: dst, result: result) }
      } catch {
        try? FileManager.default.removeItem(at: dst)
        let message = (error as? Failure)?.message ?? error.localizedDescription
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: self.cancelled ? "cancelled" : "failed", message: message, details: nil))
        }
      }
    }
  }

  private func buildMovie(
    clips: [[String: Any]], outroDir: String, fps: Int32, size: CGSize, keepSound: Bool, dst: URL
  ) throws -> AVAssetExportSession {
    let work = URL(fileURLWithPath: outroDir).deletingLastPathComponent()
    let outro = work.appendingPathComponent("outro.mp4")
    try writeOutro(frames: outroDir, fps: fps, size: size, to: outro)

    let comp = AVMutableComposition()
    guard
      let videoTrack = comp.addMutableTrack(
        withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
      let audioTrack = comp.addMutableTrack(
        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw Failure(message: "No composition tracks") }
    var instructions: [AVMutableVideoCompositionInstruction] = []
    let parent = CALayer()
    parent.frame = CGRect(origin: .zero, size: size)
    let videoLayer = CALayer()
    videoLayer.frame = parent.frame
    parent.addSublayer(videoLayer)
    var cursor = CMTime.zero
    var anySound = false

    func place(_ source: AVAssetTrack, range: CMTimeRange, transform: CGAffineTransform) throws {
      try videoTrack.insertTimeRange(range, of: source, at: cursor)
      let instruction = AVMutableVideoCompositionInstruction()
      instruction.timeRange = CMTimeRange(start: cursor, duration: range.duration)
      instruction.backgroundColor = UIColor.black.cgColor
      let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
      layer.setTransform(transform, at: cursor)
      instruction.layerInstructions = [layer]
      instructions.append(instruction)
    }

    for (i, clip) in clips.enumerated() {
      if cancelled { throw Failure(message: "Cancelled") }
      let asset = AVURLAsset(url: URL(fileURLWithPath: clip["path"] as! String))
      guard let source = asset.tracks(withMediaType: .video).first else { continue }
      let range = CMTimeRange(start: .zero, duration: source.timeRange.duration)
      try place(source, range: range, transform: Self.fit(source, into: size))
      if keepSound, asset.tracks(withMediaType: .audio).first != nil {
        let gain = Float(truncating: (clip["gainDb"] as? NSNumber) ?? 0)
        let sound = work.appendingPathComponent("sound_\(i).m4a")
        let soundAsset: AVAsset =
          gain == 0 ? asset : try Self.gained(asset, by: gain, to: sound)
        if let a = soundAsset.tracks(withMediaType: .audio).first {
          let d = CMTimeMinimum(a.timeRange.duration, range.duration)
          try audioTrack.insertTimeRange(
            CMTimeRange(start: a.timeRange.start, duration: d), of: a, at: cursor)
          anySound = true
        }
      }
      if let image = UIImage(contentsOfFile: clip["labelPng"] as! String)?.cgImage {
        // * A small image of the date alone, so a year of clips stays light.
        // * Core Animation here counts y from the bottom of the frame.
        let x = CGFloat((clip["labelX"] as? NSNumber)?.doubleValue ?? 0)
        let y = CGFloat((clip["labelY"] as? NSNumber)?.doubleValue ?? 0)
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let label = CALayer()
        label.frame = CGRect(x: x, y: size.height - y - h, width: w, height: h)
        label.contents = image
        label.opacity = 0
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 1
        show.toValue = 1
        show.beginTime =
          cursor == .zero ? AVCoreAnimationBeginTimeAtZero : CMTimeGetSeconds(cursor)
        show.duration = CMTimeGetSeconds(range.duration)
        show.isRemovedOnCompletion = false
        label.add(show, forKey: "show")
        parent.addSublayer(label)
      }
      cursor = CMTimeAdd(cursor, range.duration)
    }

    let outroAsset = AVURLAsset(url: outro)
    if let source = outroAsset.tracks(withMediaType: .video).first {
      try place(
        source, range: CMTimeRange(start: .zero, duration: source.timeRange.duration),
        transform: .identity)
    }
    if !anySound { comp.removeTrack(audioTrack) }

    let video = AVMutableVideoComposition()
    video.renderSize = size
    video.frameDuration = CMTime(value: 1, timescale: 30)
    video.instructions = instructions
    video.animationTool = AVVideoCompositionCoreAnimationTool(
      postProcessingAsVideoLayer: videoLayer, in: parent)

    guard
      let session = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)
    else { throw Failure(message: "No export session") }
    try? FileManager.default.removeItem(at: dst)
    session.outputURL = dst
    session.outputFileType = .mp4
    session.videoComposition = video
    session.shouldOptimizeForNetworkUse = true
    return session
  }

  private func export(_ session: AVAssetExportSession, dst: URL, result: @escaping FlutterResult) {
    if cancelled {
      result(FlutterError(code: "cancelled", message: "Cancelled", details: nil))
      return
    }
    export = session
    let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      self?.sink?(Double(session.progress))
    }
    session.exportAsynchronously { [weak self] in
      DispatchQueue.main.async {
        timer.invalidate()
        guard let self else { return }
        self.export = nil
        switch session.status {
        case .completed:
          self.sink?(1.0)
          result(nil)
        case .cancelled:
          try? FileManager.default.removeItem(at: dst)
          result(FlutterError(code: "cancelled", message: "Cancelled", details: nil))
        default:
          try? FileManager.default.removeItem(at: dst)
          result(
            FlutterError(
              code: self.cancelled ? "cancelled" : "failed",
              message: session.error?.localizedDescription, details: nil))
        }
      }
    }
  }

  /// Turns [source] upright and fits it into [size], centred.
  private static func fit(_ source: AVAssetTrack, into size: CGSize) -> CGAffineTransform {
    let t = source.preferredTransform
    let r = CGRect(origin: .zero, size: source.naturalSize).applying(t)
    let w = abs(r.width)
    let h = abs(r.height)
    guard w > 0, h > 0 else { return t }
    let s = min(size.width / w, size.height / h)
    return t
      .concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY))
      .concatenating(CGAffineTransform(scaleX: s, y: s))
      .concatenating(
        CGAffineTransform(translationX: (size.width - w * s) / 2, y: (size.height - h * s) / 2))
  }

  /// [asset]'s sound times [gainDb], written to [url] as AAC. AVAudioMix
  /// can't go above 1.0, so quiet clips are re-rendered instead.
  private static func gained(_ asset: AVAsset, by gainDb: Float, to url: URL) throws -> AVAsset {
    guard let track = asset.tracks(withMediaType: .audio).first,
      let desc = track.formatDescriptions.first,
      let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(
        desc as! CMAudioFormatDescription)?.pointee
    else { return asset }
    try? FileManager.default.removeItem(at: url)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: floatPCM)
    reader.add(output)
    let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
    let channels = max(1, min(2, Int(asbd.mChannelsPerFrame)))
    let input = AVAssetWriterInput(
      mediaType: .audio,
      outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: asbd.mSampleRate > 0 ? asbd.mSampleRate : 44_100,
        AVNumberOfChannelsKey: channels,
        AVEncoderBitRateKey: 128_000,
      ])
    input.expectsMediaDataInRealTime = false
    writer.add(input)
    guard reader.startReading(), writer.startWriting() else {
      throw Failure(message: "Could not read the sound")
    }
    writer.startSession(atSourceTime: .zero)
    let g = powf(10, gainDb / 20)
    while let sb = output.copyNextSampleBuffer() {
      guard let scaled = scale(sb, by: g) else { continue }
      while !input.isReadyForMoreMediaData { usleep(2000) }
      input.append(scaled)
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    if writer.status != .completed {
      throw Failure(message: writer.error?.localizedDescription ?? "Could not write the sound")
    }
    return AVURLAsset(url: url)
  }

  private static func scale(_ sb: CMSampleBuffer, by g: Float) -> CMSampleBuffer? {
    var data = samples(sb)
    if data.isEmpty { return nil }
    for i in data.indices { data[i] = max(-1, min(1, data[i] * g)) }
    let length = data.count * MemoryLayout<Float>.size
    var block: CMBlockBuffer?
    guard
      CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: length,
        blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
        dataLength: length, flags: 0, blockBufferOut: &block) == noErr,
      let block
    else { return nil }
    let copied = data.withUnsafeBytes { raw in
      CMBlockBufferReplaceDataBytes(
        with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
    }
    guard copied == noErr, let format = CMSampleBufferGetFormatDescription(sb) else { return nil }
    var out: CMSampleBuffer?
    let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
      sampleCount: CMSampleBufferGetNumSamples(sb),
      presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb),
      packetDescriptions: nil, sampleBufferOut: &out)
    return status == noErr ? out : nil
  }

  /// Encodes the outro PNGs (0000.png, 0001.png, …) to a silent H.264 file.
  private func writeOutro(frames dir: String, fps: Int32, size: CGSize, to url: URL) throws {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
      .filter { $0.hasSuffix(".png") }.sorted()
    if names.isEmpty { throw Failure(message: "No outro frames") }
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(size.width),
        AVVideoHeightKey: Int(size.height),
      ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(size.width),
        kCVPixelBufferHeightKey as String: Int(size.height),
      ])
    writer.add(input)
    guard writer.startWriting() else {
      throw Failure(message: writer.error?.localizedDescription ?? "Could not start the outro")
    }
    writer.startSession(atSourceTime: .zero)
    for (i, name) in names.enumerated() {
      if cancelled { throw Failure(message: "Cancelled") }
      guard let image = UIImage(contentsOfFile: "\(dir)/\(name)")?.cgImage,
        let pool = adaptor.pixelBufferPool
      else { continue }
      var buffer: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
      guard let buffer else { continue }
      CVPixelBufferLockBaseAddress(buffer, [])
      if let ctx = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width),
        height: Int(size.height), bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue)
      {
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      while !input.isReadyForMoreMediaData { usleep(2000) }
      adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(names.count), timescale: fps))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    if writer.status != .completed {
      throw Failure(message: writer.error?.localizedDescription ?? "Could not write the outro")
    }
  }
}
