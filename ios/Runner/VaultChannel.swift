import Flutter
import LocalAuthentication
import Security
import UIKit

/// `chirp/vault`: a copy of the vault key in the Keychain behind Face ID or
/// Touch ID (`.biometryCurrentSet`, this device only, needs a passcode set),
/// and a cover over the app's switcher picture while the vault is open.
/// There is no fallback to the phone's passcode: someone who knows it can't
/// open the vault with it. Adding a face or finger destroys the copy.
final class VaultChannel {
  /// Read by `AppDelegate` when the app resigns active.
  static var secure = false

  private static let service = "chirp.vault"

  init(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chirp/vault", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      let args = call.arguments as? [String: Any]
      let uid = (args?["uid"] as? String) ?? ""
      switch call.method {
      case "available":
        result(self.available())
      case "kind":
        result(self.kind())
      case "enable":
        guard let key = args?["key"] as? FlutterStandardTypedData, !uid.isEmpty else {
          result(false)
          return
        }
        self.enable(uid: uid, key: key.data, result: result)
      case "unlock":
        self.unlock(uid: uid, result: result)
      case "disable":
        self.disable(uid: uid)
        result(nil)
      case "setSecure":
        VaultChannel.secure = (args?["on"] as? Bool) ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func available() -> Bool {
    var error: NSError?
    return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
  }

  /// "face", "touch" or "none". `biometryType` is only set after a check.
  private func kind() -> String {
    let context = LAContext()
    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    switch context.biometryType {
    case .faceID: return "face"
    case .touchID: return "touch"
    default: return "none"
    }
  }

  /// Marks that this phone has a copy for `uid`, so a missing item means
  /// the copy was destroyed rather than never made.
  private func markerKey(_ uid: String) -> String { "chirp.vault.on.\(uid)" }

  private func enable(uid: String, key: Data, result: @escaping FlutterResult) {
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.evaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics,
      localizedReason: "Use \(kind() == "face" ? "Face ID" : "Touch ID") for your vault"
    ) { ok, _ in
      DispatchQueue.main.async {
        guard ok else {
          result(false)
          return
        }
        self.disable(uid: uid)
        guard
          let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
        else {
          result(false)
          return
        }
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: VaultChannel.service,
          kSecAttrAccount as String: uid,
          kSecAttrAccessControl as String: access,
          kSecUseAuthenticationContext as String: context,
          kSecValueData as String: key,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
          UserDefaults.standard.set(true, forKey: self.markerKey(uid))
          result(true)
        } else {
          result(false)
        }
      }
    }
  }

  private func unlock(uid: String, result: @escaping FlutterResult) {
    guard !uid.isEmpty, UserDefaults.standard.bool(forKey: markerKey(uid)) else {
      result(nil)
      return
    }
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.localizedReason = "Open your vault"
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: VaultChannel.service,
      kSecAttrAccount as String: uid,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
      kSecUseAuthenticationContext as String: context,
    ]
    DispatchQueue.global(qos: .userInitiated).async {
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      DispatchQueue.main.async {
        switch status {
        case errSecSuccess:
          if let data = item as? Data {
            result(FlutterStandardTypedData(bytes: data))
          } else {
            result(nil)
          }
        case errSecItemNotFound, errSecInvalidData:
          // * A face or finger was added, so the item is gone.
          self.disable(uid: uid)
          result(FlutterError(code: "invalidated", message: "The copy was destroyed", details: nil))
        default:
          // * Cancelled, or too many tries: the PIN still works.
          result(nil)
        }
      }
    }
  }

  private func disable(uid: String) {
    guard !uid.isEmpty else { return }
    UserDefaults.standard.removeObject(forKey: markerKey(uid))
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: VaultChannel.service,
      kSecAttrAccount as String: uid,
    ]
    SecItemDelete(query as CFDictionary)
  }
}
