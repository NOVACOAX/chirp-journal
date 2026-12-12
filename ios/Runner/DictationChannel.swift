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
      default: result(FlutterMethodNotImplemented)
      }
    }
    FlutterEventChannel(name: "chirp/dictation/events", binaryMessenger: messenger)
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
