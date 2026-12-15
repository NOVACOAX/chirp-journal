import AVFoundation
import Flutter
import Speech

/// `chirp/dictation`: Apple's speech recognizer with
/// `requiresOnDeviceRecognition`, so audio never leaves the phone. A
/// language without on-device support reports `noOfflineModel` instead of
/// falling back to Apple's servers.
final class DictationChannel: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private let engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var listening = false
  /// Tasks in a row that ended without hearing anything.
  private var misses = 0

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "chirp/dictation", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      let args = call.arguments as? [String: Any]
      let tag = (args?["locale"] as? String) ?? ""
      switch call.method {
      case "check": self.check(tag, result)
      case "locales": result(self.locales())
      case "start": self.start(tag); result(nil)
      case "stop": self.stop(); result(nil)
      case "canDownloadModel": result(false)
      case "downloadModel": result(nil)
      case "startPcm": result(self.pcm.start())
      case "stopPcm": self.pcm.stop(); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    FlutterEventChannel(name: "chirp/dictation/events", binaryMessenger: messenger)
      .setStreamHandler(self)
    FlutterEventChannel(name: "chirp/dictation/pcm", binaryMessenger: messenger)
      .setStreamHandler(pcm)
  }

  private let pcm = PcmStream()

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

  private func send(_ type: String, _ text: String = "") {
    DispatchQueue.main.async { self.sink?(["type": type, "text": text]) }
  }

  private func recognizer(_ tag: String) -> SFSpeechRecognizer? {
    tag.isEmpty
      ? SFSpeechRecognizer()
      : SFSpeechRecognizer(locale: Locale(identifier: tag.replacingOccurrences(of: "-", with: "_")))
  }

  private func check(_ tag: String, _ result: @escaping FlutterResult) {
    guard let r = recognizer(tag) else { return result("noOfflineModel") }
    guard r.supportsOnDeviceRecognition else { return result("noOfflineModel") }
    SFSpeechRecognizer.requestAuthorization { status in
      DispatchQueue.main.async {
        result(status == .authorized ? "ok" : "noPermission")
      }
    }
  }

  private func locales() -> [String] {
    SFSpeechRecognizer.supportedLocales()
      .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
      .map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
  }

  private func start(_ tag: String) {
    stop()
    guard let r = recognizer(tag), r.supportsOnDeviceRecognition else {
      send("error", "on-device recognition unavailable")
      send("end")
      return
    }
    listening = true
    misses = 0
    begin(r)
  }

  /// One recognition task; a final result starts the next while listening.
  private func begin(_ r: SFSpeechRecognizer) {
    let req = SFSpeechAudioBufferRecognitionRequest()
    req.requiresOnDeviceRecognition = true
    req.shouldReportPartialResults = true
    request = req
    do {
      if !engine.isRunning {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) {
          [weak self] buffer, _ in
          self?.request?.append(buffer)
        }
        engine.prepare()
        try engine.start()
      }
    } catch {
      send("error", error.localizedDescription)
      finish()
      send("end")
      return
    }
    task = r.recognitionTask(with: req) { [weak self] result, error in
      guard let self, self.listening else { return }
      if let result {
        self.misses = 0
        let text = result.bestTranscription.formattedString
        if result.isFinal {
          if !text.isEmpty { self.send("final", text) }
          self.request?.endAudio()
          self.begin(r)
          return
        }
        self.send("partial", text)
      }
      if error != nil, result == nil {
        // * No speech in this stretch: Dart's 5 s timer decides when to stop.
        // * A recognizer that keeps failing at once ends instead of looping.
        self.misses += 1
        if self.misses > 3 {
          self.send("error", error?.localizedDescription ?? "recognizer failed")
          self.stop()
          self.send("end")
          return
        }
        self.request?.endAudio()
        self.begin(r)
      }
    }
  }

  private func stop() {
    let was = listening
    finish()
    if was { try? AVAudioSession.sharedInstance().setActive(false) }
  }

  private func finish() {
    listening = false
    task?.cancel()
    task = nil
    request?.endAudio()
    request = nil
    if engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
  }
}

/// Raw mic audio for Whistle on `chirp/dictation/pcm`: 16 kHz mono float
/// frames of about 100 ms.
final class PcmStream: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private let engine = AVAudioEngine()
  private var converter: AVAudioConverter?
  private let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
  private var pending: [Float] = []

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

  func start() -> Bool {
    stop()
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: .duckOthers)
      try session.setActive(true, options: .notifyOthersOnDeactivation)
    } catch {
      return false
    }
    let input = engine.inputNode
    let inFormat = input.outputFormat(forBus: 0)
    guard let conv = AVAudioConverter(from: inFormat, to: format) else { return false }
    converter = conv
    pending = []
    input.installTap(onBus: 0, bufferSize: 1600, format: inFormat) { [weak self] buffer, _ in
      self?.convert(buffer)
    }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      stop()
      return false
    }
    return true
  }

  private func convert(_ buffer: AVAudioPCMBuffer) {
    guard let conv = converter else { return }
    let ratio = format.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
    guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
    var fed = false
    conv.convert(to: out, error: nil) { _, status in
      if fed {
        status.pointee = .noDataNow
        return nil
      }
      fed = true
      status.pointee = .haveData
      return buffer
    }
    guard let data = out.floatChannelData?[0] else { return }
    pending.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
    while pending.count >= 1600 {
      let frame = Array(pending.prefix(1600))
      pending.removeFirst(1600)
      let bytes = frame.withUnsafeBufferPointer { Data(buffer: $0) }
      DispatchQueue.main.async {
        self.sink?(FlutterStandardTypedData(float32: bytes))
      }
    }
  }

  func stop() {
    if engine.isRunning {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    converter = nil
    pending = []
    try? AVAudioSession.sharedInstance().setActive(false)
  }
}
