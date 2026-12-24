import Flutter
import Foundation
import UIKit

/// Flutter MethodChannel (`net.winssh.app/app_updater`) 的 iOS 原生桥接。
///
/// iOS 平台受系统限制与商店合规要求（design-v1.md §9.5）不支持应用内安装安装包，
/// 仅提供版本/架构读取与系统浏览器打开外部发布页能力。
final class AppUpdaterBridge: NSObject {
  static let shared = AppUpdaterBridge()

  static let channelName = "net.winssh.app/app_updater"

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
    case "getAppInfo":
      handleGetAppInfo(result: result)
    case "installApk":
      result([
        "status": "unsupported",
        "message": "iOS does not support in-app APK installation",
      ])
    case "openUrl":
      handleOpenUrl(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleGetAppInfo(result: @escaping FlutterResult) {
    let info = Bundle.main.infoDictionary
    let version = (info?["CFBundleShortVersionString"] as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let buildNumber = (info?["CFBundleVersion"] as? String)?
      .trimmingCharacters(in: .whitespacesAndNewlines)

    #if arch(arm64)
      let arch = "arm64"
      let abi = "arm64"
    #elseif arch(x86_64)
      let arch = "x64"
      let abi = "x86_64"
    #else
      let arch = "arm64"
      let abi = "arm64"
    #endif

    result([
      "version": (version?.isEmpty == false ? version! : "1.0.0"),
      "buildNumber": (buildNumber?.isEmpty == false ? buildNumber! : "1"),
      "os": "ios",
      "arch": arch,
      "supportedAbis": [abi],
    ])
  }

  private func handleOpenUrl(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let rawUrl = (args["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      let url = URL(string: rawUrl),
      let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http"
    else {
      result(false)
      return
    }

    DispatchQueue.main.async {
      UIApplication.shared.open(url, options: [:]) { success in
        result(success)
      }
    }
  }
}
