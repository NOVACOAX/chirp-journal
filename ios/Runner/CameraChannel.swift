import AVFoundation
import Flutter
import UIKit

/// `chirp/camera`: Apple's camera with Chirp's own buttons over it. The
/// stock buttons always end on "Retake / Use Photo"; with them hidden,
/// `takePicture` and `stopVideoCapture` hand the shot straight back.
/// `photo` and `video` (`maxSeconds`) answer with a temporary file's path,
/// or nil when cancelled. iPads and devices with no camera answer "not
/// implemented", and Dart opens the stock camera instead.
final class CameraChannel: NSObject {
  private var picker: UIImagePickerController?
  private var overlay: CameraOverlay?
  private var result: FlutterResult?
  private var cancelled = false

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "chirp/camera", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "photo" || call.method == "video" else {
        return result(FlutterMethodNotImplemented)
      }
      guard UIDevice.current.userInterfaceIdiom == .phone,
        UIImagePickerController.isSourceTypeAvailable(.camera)
      else { return result(FlutterMethodNotImplemented) }
      let seconds = (call.arguments as? [String: Any])?["maxSeconds"] as? Int
      self.askThenShow(video: call.method == "video", maxSeconds: seconds, result: result)
    }
  }

  private func askThenShow(video: Bool, maxSeconds: Int?, result: @escaping FlutterResult) {
    AVCaptureDevice.requestAccess(for: .video) { ok in
      DispatchQueue.main.async {
        guard ok else {
          return result(
            FlutterError(
              code: "camera_access_denied", message: "The user did not allow camera access.",
              details: nil))
        }
        self.show(video: video, maxSeconds: maxSeconds, result: result)
      }
    }
  }

  private func show(video: Bool, maxSeconds: Int?, result: @escaping FlutterResult) {
    guard self.result == nil, let host = topController() else {
      return result(FlutterError(code: "busy", message: "The camera can't open now", details: nil))
    }
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.mediaTypes = [video ? "public.movie" : "public.image"]
    picker.cameraCaptureMode = video ? .video : .photo
    if video {
      picker.videoQuality = .typeHigh
      if let maxSeconds { picker.videoMaximumDuration = TimeInterval(maxSeconds) }
    }
    picker.showsCameraControls = false
    picker.delegate = self
    picker.modalPresentationStyle = .fullScreen

    // The preview sits at the top of the screen without the stock controls.
    let screen = host.view.window?.bounds ?? UIScreen.main.bounds
    let preview = screen.width * (video ? 16.0 / 9.0 : 4.0 / 3.0)
    picker.cameraViewTransform = CGAffineTransform(
      translationX: 0, y: max(0, (screen.height - preview) / 2))

    let overlay = CameraOverlay(frame: screen, video: video, maxSeconds: maxSeconds)
    overlay.onCancel = { [weak self] in self?.cancel() }
    overlay.onShutter = { [weak self] in self?.shutter(video: video) }
    overlay.onFlip = { [weak self] in
      guard let self, let picker = self.picker else { return }
      let next: UIImagePickerController.CameraDevice =
        picker.cameraDevice == .rear ? .front : .rear
      guard UIImagePickerController.isCameraDeviceAvailable(next) else { return }
      picker.cameraDevice = next
      self.updateFlash()
    }
    overlay.onFlash = { [weak self] in
      guard let self, let picker = self.picker else { return }
      picker.cameraFlashMode = picker.cameraFlashMode == .on ? .off : .on
      self.updateFlash()
    }
    picker.cameraFlashMode = .off
    picker.cameraOverlayView = overlay

    self.result = result
    self.picker = picker
    self.overlay = overlay
    cancelled = false
    updateFlash()
    host.present(picker, animated: true)
  }

  private func updateFlash() {
    guard let picker else { return }
    overlay?.setFlash(
      on: picker.cameraFlashMode == .on,
      available: UIImagePickerController.isFlashAvailable(for: picker.cameraDevice))
  }

  private func shutter(video: Bool) {
    guard let picker, let overlay else { return }
    if !video {
      overlay.setBusy(true)
      picker.takePicture()
      // A tap before the camera is ready takes nothing: let them try again.
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak overlay] in
        overlay?.setBusy(false)
      }
    } else if overlay.recording {
      overlay.setBusy(true)
      picker.stopVideoCapture()
    } else if picker.startVideoCapture() {
      overlay.setRecording(true)
    }
  }

  private func cancel() {
    if overlay?.recording == true {
      // The delegate gets the half-made file and deletes it.
      cancelled = true
      overlay?.setBusy(true)
      picker?.stopVideoCapture()
    } else {
      finish(nil)
    }
  }

  private func finish(_ value: Any?) {
    guard let result else { return }
    self.result = nil
    overlay?.setRecording(false)
    let picker = self.picker
    self.picker = nil
    overlay = nil
    // Answer once the camera is gone, so the crop or trim screen can open.
    if let picker, picker.presentingViewController != nil {
      picker.dismiss(animated: true) { result(value) }
    } else {
      result(value)
    }
  }

  private func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  private static func tempFile(_ ext: String) -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("chirp-\(UUID().uuidString).\(ext)")
  }
}

extension CameraChannel: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    guard result != nil else { return }
    if let movie = info[.mediaURL] as? URL {
      if cancelled {
        try? FileManager.default.removeItem(at: movie)
        return finish(nil)
      }
      // The system deletes its file once this returns.
      let kept = CameraChannel.tempFile(movie.pathExtension.isEmpty ? "mov" : movie.pathExtension)
      do {
        try FileManager.default.moveItem(at: movie, to: kept)
        finish(kept.path)
      } catch {
        finish(FlutterError(code: "save_failed", message: "\(error)", details: nil))
      }
      return
    }
    guard let image = info[.originalImage] as? UIImage else { return finish(nil) }
    DispatchQueue.global(qos: .userInitiated).async {
      let file = CameraChannel.tempFile("jpg")
      var answer: Any? = FlutterError(
        code: "save_failed", message: "The photo couldn't be saved", details: nil)
      if let data = image.jpegData(compressionQuality: 0.9),
        (try? data.write(to: file, options: .atomic)) != nil
      {
        answer = file.path
      }
      DispatchQueue.main.async {
        guard !self.cancelled, self.result != nil else {
          try? FileManager.default.removeItem(at: file)
          return
        }
        self.finish(answer)
      }
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
}

/// Cancel, flash, shutter and flip. Touches elsewhere reach the camera, so
/// pinch to zoom and tap to focus still work.
private final class CameraOverlay: UIView {
  var onCancel: (() -> Void)?
  var onShutter: (() -> Void)?
  var onFlip: (() -> Void)?
  var onFlash: (() -> Void)?
  private(set) var recording = false

  private let video: Bool
  private let maxSeconds: Int?
  private let cancelButton = UIButton(type: .system)
  private let flashButton = UIButton(type: .system)
  private let flipButton = UIButton(type: .system)
  private let shutterButton = UIButton(type: .custom)
  private let shutterFill = UIView()
  private let timeLabel = UILabel()
  private var timer: Timer?
  private var flashAvailable = false

  init(frame: CGRect, video: Bool, maxSeconds: Int?) {
    self.video = video
    self.maxSeconds = maxSeconds
    super.init(frame: frame)
    autoresizingMask = [.flexibleWidth, .flexibleHeight]

    style(cancelButton, symbol: "xmark", label: "Cancel", action: #selector(tapCancel))
    style(flashButton, symbol: "bolt.slash.fill", label: "Flash", action: #selector(tapFlash))
    style(
      flipButton, symbol: "arrow.triangle.2.circlepath.camera", label: "Switch camera",
      action: #selector(tapFlip))

    shutterButton.layer.borderColor = UIColor.white.cgColor
    shutterButton.layer.borderWidth = 4
    shutterButton.layer.cornerRadius = 38
    shutterButton.accessibilityLabel = video ? "Record" : "Take photo"
    shutterButton.addTarget(self, action: #selector(tapShutter), for: .touchUpInside)
    shutterFill.backgroundColor = video ? .systemRed : .white
    shutterFill.layer.cornerRadius = 30
    shutterFill.isUserInteractionEnabled = false
    shutterButton.addSubview(shutterFill)

    timeLabel.textColor = .white
    timeLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
    timeLabel.isHidden = !video

    for view in [cancelButton, flashButton, flipButton, shutterButton, timeLabel, shutterFill] {
      view.translatesAutoresizingMaskIntoConstraints = false
    }
    for view in [cancelButton, flashButton, flipButton, shutterButton, timeLabel] {
      addSubview(view)
    }
    let safe = safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      cancelButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
      cancelButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
      flashButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
      flashButton.topAnchor.constraint(equalTo: cancelButton.topAnchor),
      timeLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      timeLabel.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
      shutterButton.centerXAnchor.constraint(equalTo: centerXAnchor),
      shutterButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -24),
      shutterButton.widthAnchor.constraint(equalToConstant: 76),
      shutterButton.heightAnchor.constraint(equalToConstant: 76),
      shutterFill.centerXAnchor.constraint(equalTo: shutterButton.centerXAnchor),
      shutterFill.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
      shutterFill.widthAnchor.constraint(equalToConstant: 60),
      shutterFill.heightAnchor.constraint(equalToConstant: 60),
      flipButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -32),
      flipButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
    ])
    showTime(0)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  deinit { timer?.invalidate() }

  private func style(_ button: UIButton, symbol: String, label: String, action: Selector) {
    button.setImage(UIImage(systemName: symbol), for: .normal)
    button.tintColor = .white
    button.backgroundColor = UIColor.black.withAlphaComponent(0.4)
    button.layer.cornerRadius = 24
    button.accessibilityLabel = label
    button.addTarget(self, action: action, for: .touchUpInside)
    button.widthAnchor.constraint(equalToConstant: 48).isActive = true
    button.heightAnchor.constraint(equalToConstant: 48).isActive = true
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    return hit === self ? nil : hit
  }

  func setFlash(on: Bool, available: Bool) {
    flashAvailable = available
    flashButton.isHidden = !available || recording
    flashButton.setImage(
      UIImage(systemName: on ? "bolt.fill" : "bolt.slash.fill"), for: .normal)
    flashButton.accessibilityValue = on ? "On" : "Off"
  }

  func setBusy(_ busy: Bool) {
    shutterButton.isEnabled = !busy
    shutterButton.alpha = busy ? 0.5 : 1
  }

  func setRecording(_ on: Bool) {
    recording = on
    flipButton.isHidden = on
    flashButton.isHidden = on || !flashAvailable
    shutterButton.accessibilityLabel = on ? "Stop" : (video ? "Record" : "Take photo")
    shutterFill.layer.cornerRadius = on ? 8 : 30
    shutterFill.transform = on ? CGAffineTransform(scaleX: 0.55, y: 0.55) : .identity
    timer?.invalidate()
    timer = nil
    guard on else { return }
    let started = Date()
    timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      self?.showTime(Int(Date().timeIntervalSince(started)))
    }
  }

  private func showTime(_ seconds: Int) {
    let shown = min(seconds, maxSeconds ?? seconds)
    let time = String(format: "%d:%02d", shown / 60, shown % 60)
    timeLabel.text = maxSeconds.map { time + String(format: " / %d:%02d", $0 / 60, $0 % 60) } ?? time
  }

  @objc private func tapCancel() { onCancel?() }
  @objc private func tapShutter() { onShutter?() }
  @objc private func tapFlip() { onFlip?() }
  @objc private func tapFlash() { onFlash?() }
}
