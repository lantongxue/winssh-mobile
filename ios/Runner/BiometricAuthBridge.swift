import Flutter
import Foundation
import LocalAuthentication

/// Flutter MethodChannel (`net.winssh.app/biometric_auth`) 的 iOS 原生桥接。
///
/// 基于系统 LocalAuthentication 框架支持 Face ID / Touch ID / Optic ID：
/// - `checkAvailability`：读取硬件能力、生物特征类型与录入状态；
/// - `authenticate`：仅触发系统生物识别（关闭系统设备密码回退，取消后回落到
///   WinSSH 自身启动密码校验与安全冷却策略）。
final class BiometricAuthBridge: NSObject {
  static let shared = BiometricAuthBridge()

  static let channelName = "net.winssh.app/biometric_auth"

  private var channel: FlutterMethodChannel?

  func register(with messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = ch
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkAvailability":
      handleCheckAvailability(result: result)
    case "authenticate":
      handleAuthenticate(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleCheckAvailability(result: @escaping FlutterResult) {
    let context = LAContext()
    var authError: NSError?
    let canEvaluate = context.canEvaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics,
      error: &authError
    )

    var kinds: [String] = []
    switch context.biometryType {
    case .faceID:
      kinds.append("face")
    case .touchID:
      kinds.append("fingerprint")
    default:
      if #available(iOS 17.0, *), context.biometryType == .opticID {
        kinds.append("iris")
      }
    }

    var supported = !kinds.isEmpty
    var enrolled = false

    if canEvaluate {
      supported = true
      enrolled = true
    } else if let err = authError {
      let code = LAError.Code(rawValue: err.code)
      switch code {
      case .biometryNotEnrolled:
        supported = true
        enrolled = false
      case .biometryLockout:
        supported = true
        enrolled = true
      default:
        supported = false
        enrolled = false
      }
    }

    result([
      "supported": supported,
      "enrolled": enrolled,
      "kinds": kinds,
    ])
  }

  private func handleAuthenticate(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let subtitle = (args?["subtitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    let title = (args?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    let cancelLabel = (args?["cancelLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

    let reason = (subtitle?.isEmpty == false ? subtitle! : (title?.isEmpty == false ? title! : "WinSSH"))

    let context = LAContext()
    // 隐藏系统“输入设备密码”回退按钮，让用户改用 WinSSH 启动密码验证。
    context.localizedFallbackTitle = ""
    if let cancelLabel, !cancelLabel.isEmpty {
      context.localizedCancelTitle = cancelLabel
    }

    var authError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
      let mapped = mapError(authError)
      result([
        "status": mapped.status,
        "message": mapped.message ?? "",
      ])
      return
    }

    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) {
      success,
      error in
      DispatchQueue.main.async {
        if success {
          result(["status": "success"])
        } else {
          let mapped = self.mapError(error as NSError?)
          var payload: [String: Any] = ["status": mapped.status]
          if let msg = mapped.message, !msg.isEmpty {
            payload["message"] = msg
          }
          result(payload)
        }
      }
    }
  }

  private func mapError(_ error: NSError?) -> (status: String, message: String?) {
    guard let error else {
      return ("error", nil)
    }
    let code = LAError.Code(rawValue: error.code)
    let message = error.localizedDescription
    switch code {
    case .userCancel, .systemCancel, .appCancel, .userFallback:
      return ("canceled", nil)
    case .authenticationFailed:
      return ("failed", message)
    case .biometryLockout:
      return ("lockout", message)
    case .biometryNotEnrolled:
      return ("not_enrolled", message)
    case .biometryNotAvailable, .passcodeNotSet:
      return ("not_available", message)
    default:
      return ("error", message)
    }
  }
}
