import Foundation
import NetworkExtension
import os.log

/// WinSSH EasyTier iOS NetworkExtension（NEPacketTunnelProvider）。
///
/// 在独立扩展进程内直接链接 `libeasytier_ffi.a`，启动 EasyTier 实例、配置
/// `NEPacketTunnelNetworkSettings`、定位系统分配的 `utun` fd 并注入 `et_set_tun_fd`，
/// 同时响应主 App 的 `collect_infos` IPC 消息。
class PacketTunnelProvider: NEPacketTunnelProvider {
  private let logger = Logger(subsystem: "net.winssh.app.EasyTierTunnel", category: "Tunnel")
  private static let appGroupId = "group.net.winssh.app"
  private static let configDefaultsKey = "easytier_tun_active_config"

  private var activeInstanceId: String?
  private var configuredRoutes: [String] = []
  private var lastAppliedIpv4: String = ""
  private var lastAppliedRoutes: [String] = []
  private var currentMtu: Int = 1380
  private var routeMonitorTimer: DispatchSourceTimer?

  override func startTunnel(
    options: [String: NSObject]?,
    completionHandler: @escaping (Error?) -> Void
  ) {
    #if targetEnvironment(simulator)
    completionHandler(tunnelError("iOS 模拟器不支持 NetworkExtension TUN 虚拟网卡"))
    return
    #else
    let protoConfig = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
    let sharedConfig = UserDefaults(suiteName: Self.appGroupId)?
      .dictionary(forKey: Self.configDefaultsKey)

    let config = (options as? [String: Any]) ?? protoConfig ?? sharedConfig ?? [:]
    let instanceId = (config["instanceId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      ?? "default"
    let configJson = config["configJson"] as? String ?? ""
    var tomlConfig = config["tomlConfig"] as? String ?? ""
    let configuredIpv4 = (config["ipv4"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let proxyNetworks = config["proxyNetworks"] as? [String] ?? []
    let mtu = max(576, min(1500, config["mtu"] as? Int ?? 1380))

    self.configuredRoutes = proxyNetworks
    self.currentMtu = mtu

    if tomlConfig.isEmpty, !configJson.isEmpty {
      guard let built = callBuildToml(configJson: configJson) else {
        let msg = takeLastError(fallback: "生成 EasyTier TOML 配置失败")
        completionHandler(tunnelError(msg))
        return
      }
      tomlConfig = built
    }

    guard !tomlConfig.isEmpty else {
      completionHandler(tunnelError("缺少 EasyTier 配置，无法启动隧道"))
      return
    }

    let startRc: Int32 = instanceId.withCString { idPtr in
      tomlConfig.withCString { tomlPtr in
        et_start_instance(idPtr, tomlPtr)
      }
    }
    if startRc != 0 {
      let msg = takeLastError(fallback: "启动 EasyTier 实例失败 (rc=\(startRc))")
      completionHandler(tunnelError(msg))
      return
    }

    self.activeInstanceId = instanceId

    // 静态 IPv4 立即可用；DHCP 模式短暂等待组网分配 IPv4，超时则用临时地址先起隧道再动态刷新。
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self = self else { return }
      var resolvedIpv4 = configuredIpv4
      if resolvedIpv4.isEmpty {
        resolvedIpv4 = self.waitForAssignedIpv4(instanceId: instanceId, timeoutSeconds: 5.0)
          ?? "10.144.144.254/24"
      }

      self.applyNetworkSettings(ipv4Cidr: resolvedIpv4, routes: proxyNetworks, mtu: mtu) { err in
        if let err = err {
          self.stopRustInstance()
          completionHandler(err)
          return
        }

        guard let utunFd = self.findUtunFileDescriptor() else {
          self.stopRustInstance()
          completionHandler(self.tunnelError("无法获取 iOS utun 文件描述符"))
          return
        }

        // 上游 easytier 在 create_dev_for_mobile 中设置了 close_fd_on_drop(false)，
        // 由系统 NEPacketTunnelProvider 持有 utunFd 生命周期，此处直接传入原 fd 避免 dup 泄漏。
        let attachRc = instanceId.withCString { idPtr in
          et_set_tun_fd(idPtr, utunFd)
        }
        if attachRc != 0 {
          self.stopRustInstance()
          let msg = self.takeLastError(fallback: "注入 utun fd 失败 (rc=\(attachRc))")
          completionHandler(self.tunnelError(msg))
          return
        }

        self.lastAppliedIpv4 = resolvedIpv4
        self.lastAppliedRoutes = proxyNetworks.sorted()
        self.startRouteMonitor(instanceId: instanceId)
        completionHandler(nil)
      }
    }
    #endif
  }

  override func stopTunnel(
    with reason: NEProviderStopReason,
    completionHandler: @escaping () -> Void
  ) {
    routeMonitorTimer?.cancel()
    routeMonitorTimer = nil
    stopRustInstance()
    completionHandler()
  }

  override func handleAppMessage(
    _ messageData: Data,
    completionHandler: ((Data?) -> Void)?
  ) {
    let command = String(data: messageData, encoding: .utf8) ?? ""
    if command == "collect_infos" {
      let json = collectInfosJson(instanceId: activeInstanceId) ?? "{\"instances\":{}}"
      completionHandler?(Data(json.utf8))
      return
    }
    completionHandler?(nil)
  }

  // MARK: - Network Settings & Route Monitoring

  private func applyNetworkSettings(
    ipv4Cidr: String,
    routes: [String],
    mtu: Int,
    completion: @escaping (Error?) -> Void
  ) {
    guard let (ip, prefixLen) = parseIpv4Cidr(ipv4Cidr) else {
      completion(tunnelError("无效的虚拟 IPv4 地址: \(ipv4Cidr)"))
      return
    }
    let mask = prefixLengthToMask(prefixLen)
    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
    settings.mtu = NSNumber(value: mtu)

    let ipv4Settings = NEIPv4Settings(addresses: [ip], subnetMasks: [mask])
    var included: [NEIPv4Route] = [
      NEIPv4Route(destinationAddress: maskIpv4(ip, prefixLen: prefixLen), subnetMask: mask)
    ]
    for rawRoute in routes {
      if let (rIp, rPrefix) = parseIpv4Cidr(rawRoute) {
        let rMask = prefixLengthToMask(rPrefix)
        included.append(
          NEIPv4Route(destinationAddress: maskIpv4(rIp, prefixLen: rPrefix), subnetMask: rMask)
        )
      }
    }
    ipv4Settings.includedRoutes = included
    settings.ipv4Settings = ipv4Settings

    setTunnelNetworkSettings(settings) { [weak self] error in
      if let error = error {
        self?.logger.error("setTunnelNetworkSettings failed: \(error.localizedDescription)")
      }
      completion(error)
    }
  }

  private func startRouteMonitor(instanceId: String) {
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    timer.schedule(deadline: .now() + 3.0, repeating: 3.0)
    timer.setEventHandler { [weak self] in
      guard let self = self else { return }
      guard let rawJson = self.collectInfosJson(instanceId: instanceId),
        let data = rawJson.data(using: .utf8),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let instances = root["instances"] as? [String: Any],
        let inst = instances[instanceId] as? [String: Any]
      else {
        return
      }

      let myNode = inst["my_node"] as? [String: Any]
      let assignedIpv4 = (myNode?["ipv4"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      var routeSet = Set(self.configuredRoutes)
      if let peers = inst["peers"] as? [[String: Any]] {
        for peer in peers {
          if let cidrs = peer["proxy_cidrs"] as? [String] {
            for c in cidrs { routeSet.insert(c) }
          }
        }
      }
      let nextRoutes = routeSet.sorted()
      let nextIpv4 = assignedIpv4.isEmpty ? self.lastAppliedIpv4 : assignedIpv4
      if nextIpv4 != self.lastAppliedIpv4 || nextRoutes != self.lastAppliedRoutes {
        self.applyNetworkSettings(ipv4Cidr: nextIpv4, routes: nextRoutes, mtu: self.currentMtu) { err in
          if err == nil {
            self.lastAppliedIpv4 = nextIpv4
            self.lastAppliedRoutes = nextRoutes
          }
        }
      }
    }
    timer.resume()
    routeMonitorTimer = timer
  }

  private func waitForAssignedIpv4(instanceId: String, timeoutSeconds: TimeInterval) -> String? {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
      if let rawJson = collectInfosJson(instanceId: instanceId),
        let data = rawJson.data(using: .utf8),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let instances = root["instances"] as? [String: Any],
        let inst = instances[instanceId] as? [String: Any],
        let myNode = inst["my_node"] as? [String: Any],
        let ipv4 = myNode["ipv4"] as? String,
        !ipv4.isEmpty
      {
        return ipv4
      }
      Thread.sleep(forTimeInterval: 0.25)
    }
    return nil
  }

  /// 扫描当前扩展进程内由系统创建的 `utun` socket fd（优先使用标准 POSIX `getsockopt` 校验 `UTUN_OPT_IFNAME`）。
  private func findUtunFileDescriptor() -> Int32? {
    #if targetEnvironment(simulator)
    return nil
    #else
    var buf = [CChar](repeating: 0, count: Int(IFNAMSIZ))
    for fd in Int32(0)..<Int32(1024) {
      var len = socklen_t(buf.count)
      let ret = getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, &buf, &len)
      if ret == 0 {
        let name = String(cString: buf)
        if name.hasPrefix("utun") {
          return fd
        }
      }
    }
    // 兜底：部分系统版本上按 packetFlow 内部属性读取。
    if let fd = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, fd >= 0 {
      return fd
    }
    return nil
    #endif
  }

  // MARK: - Rust FFI Helpers

  private func stopRustInstance() {
    #if !targetEnvironment(simulator)
    if let id = activeInstanceId {
      id.withCString { _ = et_stop_instance($0) }
    } else {
      _ = et_retain_instances(nil)
    }
    #endif
    activeInstanceId = nil
  }

  private func callBuildToml(configJson: String) -> String? {
    #if targetEnvironment(simulator)
    return nil
    #else
    configJson.withCString { jsonPtr in
      guard let resPtr = et_build_config_toml(jsonPtr) else { return nil }
      defer { et_free_string(resPtr) }
      return String(cString: resPtr)
    }
    #endif
  }

  private func collectInfosJson(instanceId: String?) -> String? {
    #if targetEnvironment(simulator)
    return nil
    #else
    if let id = instanceId, !id.isEmpty {
      return id.withCString { ptr in
        guard let resPtr = et_collect_network_infos(ptr) else { return nil }
        defer { et_free_string(resPtr) }
        return String(cString: resPtr)
      }
    }
    guard let resPtr = et_collect_network_infos(nil) else { return nil }
    defer { et_free_string(resPtr) }
    return String(cString: resPtr)
    #endif
  }

  private func takeLastError(fallback: String) -> String {
    #if targetEnvironment(simulator)
    return fallback
    #else
    guard let ptr = et_last_error() else { return fallback }
    defer { et_free_string(ptr) }
    let s = String(cString: ptr)
    return s.isEmpty ? fallback : s
    #endif
  }

  private func tunnelError(_ message: String) -> NSError {
    NSError(
      domain: "net.winssh.app.EasyTierTunnel",
      code: -1,
      userInfo: [NSLocalizedDescriptionKey: message]
    )
  }

  // MARK: - IPv4 CIDR Utilities

  private func parseIpv4Cidr(_ raw: String) -> (String, Int)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let parts = trimmed.split(separator: "/")
    let ip = String(parts[0]).trimmingCharacters(in: .whitespaces)
    let prefix = parts.count >= 2 ? Int(parts[1].trimmingCharacters(in: .whitespaces)) : 24
    guard let prefixLen = prefix, (0...32).contains(prefixLen) else { return nil }
    var addr = in_addr()
    guard inet_pton(AF_INET, ip, &addr) == 1 else { return nil }
    return (ip, prefixLen)
  }

  private func prefixLengthToMask(_ prefixLen: Int) -> String {
    let mask: UInt32 = prefixLen == 0 ? 0 : (~UInt32(0) << (32 - prefixLen))
    return "\(mask >> 24 & 0xFF).\(mask >> 16 & 0xFF).\(mask >> 8 & 0xFF).\(mask & 0xFF)"
  }

  private func maskIpv4(_ ip: String, prefixLen: Int) -> String {
    var addr = in_addr()
    guard inet_pton(AF_INET, ip, &addr) == 1 else { return ip }
    let hostOrder = UInt32(bigEndian: addr.s_addr)
    let mask: UInt32 = prefixLen == 0 ? 0 : (~UInt32(0) << (32 - prefixLen))
    let masked = hostOrder & mask
    return "\(masked >> 24 & 0xFF).\(masked >> 16 & 0xFF).\(masked >> 8 & 0xFF).\(masked & 0xFF)"
  }
}
