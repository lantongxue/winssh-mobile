import Flutter
import Foundation
import NetworkExtension

/// Flutter MethodChannel (`net.winssh.app/easytier_vpn`) 的 iOS 原生桥接。
///
/// 通过 `NETunnelProviderManager` 管理 `EasyTierTunnel`（`NEPacketTunnelProvider`）
/// 扩展进程，并通过 `sendProviderMessage` 查询扩展内的 Rust EasyTier 实时状态快照。
final class EasyTierVpnBridge: NSObject {
  static let shared = EasyTierVpnBridge()

  static let channelName = "net.winssh.app/easytier_vpn"
  static let extensionBundleId = "net.winssh.app.EasyTierTunnel"
  static let appGroupId = "group.net.winssh.app"
  static let configDefaultsKey = "easytier_tun_active_config"

  private var channel: FlutterMethodChannel?
  private var activeInstanceId: String?

  func register(with messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = ch
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startTun":
      handleStartTun(call: call, result: result)
    case "stopTun":
      handleStopTun(result: result)
    case "getTunStatus":
      handleGetTunStatus(call: call, result: result)
    case "updateTunRoutes":
      handleUpdateTunRoutes(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func loadOrCreateManager(
    completion: @escaping (NETunnelProviderManager?, Error?) -> Void
  ) {
    NETunnelProviderManager.loadAllFromPreferences { managers, error in
      if let error = error {
        completion(nil, error)
        return
      }
      if let existing = managers?.first(where: {
        ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
          == Self.extensionBundleId
      }) {
        completion(existing, nil)
        return
      }
      let manager = NETunnelProviderManager()
      let proto = NETunnelProviderProtocol()
      proto.providerBundleIdentifier = Self.extensionBundleId
      proto.serverAddress = "EasyTier Mesh"
      manager.protocolConfiguration = proto
      manager.localizedDescription = "WinSSH EasyTier"
      manager.isEnabled = true
      completion(manager, nil)
    }
  }

  private func handleStartTun(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
      let instanceId = args["instanceId"] as? String, !instanceId.isEmpty
    else {
      result(
        FlutterError(code: "INVALID_ARGS", message: "instanceId 不能为空", details: nil)
      )
      return
    }

    let configJson = args["configJson"] as? String ?? ""
    let tomlConfig = args["tomlConfig"] as? String ?? ""
    let networkName = args["networkName"] as? String ?? instanceId
    let ipv4 = args["ipv4"] as? String ?? ""
    let proxyNetworks = args["proxyNetworks"] as? [String] ?? []
    let mtu = args["mtu"] as? Int ?? 1380

    let payload: [String: Any] = [
      "instanceId": instanceId,
      "configJson": configJson,
      "tomlConfig": tomlConfig,
      "networkName": networkName,
      "ipv4": ipv4,
      "proxyNetworks": proxyNetworks,
      "mtu": mtu,
    ]

    if let sharedDefaults = UserDefaults(suiteName: Self.appGroupId) {
      sharedDefaults.set(payload, forKey: Self.configDefaultsKey)
      sharedDefaults.synchronize()
    }

    loadOrCreateManager { [weak self] manager, error in
      guard let self = self else { return }
      if let error = error {
        result(
          FlutterError(
            code: "VPN_LOAD_FAILED",
            message: "读取 iOS VPN 配置失败: \(error.localizedDescription)",
            details: nil
          )
        )
        return
      }
      guard let manager = manager else {
        result(
          FlutterError(code: "VPN_NO_MANAGER", message: "无法初始化 NETunnelProviderManager", details: nil)
        )
        return
      }

      let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol)
        ?? NETunnelProviderProtocol()
      proto.providerBundleIdentifier = Self.extensionBundleId
      proto.serverAddress = networkName.isEmpty ? "EasyTier Mesh" : networkName
      proto.providerConfiguration = payload
      manager.protocolConfiguration = proto
      manager.localizedDescription = "WinSSH EasyTier · \(networkName)"
      manager.isEnabled = true

      manager.saveToPreferences { saveErr in
        if let saveErr = saveErr {
          result(
            FlutterError(
              code: "VPN_SAVE_FAILED",
              message: "保存 VPN 配置失败（请确认已允许系统添加 VPN 配置）: \(saveErr.localizedDescription)",
              details: nil
            )
          )
          return
        }

        manager.loadFromPreferences { reloadErr in
          if let reloadErr = reloadErr {
            result(
              FlutterError(
                code: "VPN_RELOAD_FAILED",
                message: "重载 VPN 配置失败: \(reloadErr.localizedDescription)",
                details: nil
              )
            )
            return
          }

          do {
            try manager.connection.startVPNTunnel(options: payload as? [String: NSObject])
            self.activeInstanceId = instanceId
            result([
              "started": true,
              "ipv4": ipv4,
            ])
          } catch {
            result(
              FlutterError(
                code: "VPN_START_FAILED",
                message: "启动 iOS VPN 隧道失败: \(error.localizedDescription)",
                details: nil
              )
            )
          }
        }
      }
    }
  }

  private func handleStopTun(result: @escaping FlutterResult) {
    loadOrCreateManager { [weak self] manager, _ in
      manager?.connection.stopVPNTunnel()
      self?.activeInstanceId = nil
      result(true)
    }
  }

  private func handleGetTunStatus(call: FlutterMethodCall, result: @escaping FlutterResult) {
    loadOrCreateManager { [weak self] manager, _ in
      guard let self = self, let manager = manager else {
        result(["running": false])
        return
      }
      let status = manager.connection.status
      let running = (status == .connected || status == .connecting || status == .reasserting)
      let currentId = self.activeInstanceId
        ?? ((manager.protocolConfiguration as? NETunnelProviderProtocol)?
          .providerConfiguration?["instanceId"] as? String)

      guard running, let session = manager.connection as? NETunnelProviderSession else {
        result([
          "running": running,
          "activeInstanceId": currentId as Any,
        ])
        return
      }

      let cmd = Data("collect_infos".utf8)
      do {
        try session.sendProviderMessage(cmd) { responseData in
          let rawJson = responseData.flatMap { String(data: $0, encoding: .utf8) }
          result([
            "running": running,
            "activeInstanceId": currentId as Any,
            "rawInfoJson": rawJson as Any,
          ])
        }
      } catch {
        result([
          "running": running,
          "activeInstanceId": currentId as Any,
        ])
      }
    }
  }

  private func handleUpdateTunRoutes(call: FlutterMethodCall, result: @escaping FlutterResult) {
    // iOS 扩展进程内部自动监听 DHCP IP 与对端路由变更，这里直接返回当前状态。
    result(["started": true])
  }
}
