# WinSSH Pro App · EasyTier 组网功能设计文档

| | |
|---|---|
| 版本 | v1 |
| 日期 | 2026-12-10 |
| 状态 | 方案定稿，进入实施 |
| 上游依赖 | `easytier` Rust crate (`github.com/EasyTier/EasyTier`, tag `v2.7.1`) |
| 关联 | [CLAUDE.md](../CLAUDE.md)、[design-v1.md](design-v1.md)、[tech-selection-v1.md](tech-selection-v1.md) |

---

## 1. 背景与技术决策（Rust 逃生舱评审）

`tech-selection-v1.md` 确立了「Dart 优先，Rust 仅作逃生舱按需评审」的原则。EasyTier 组网协议栈（WireGuard/Noise 加密隧道、UDP/TCP/WS/QUIC 多传输、STUN 打洞、OSPF 去中心化路由、smoltcp 用户态协议栈、内置 SOCKS5 与 TUN 转发）原生以 Rust 实现且无 Dart 等价实现，符合引入 Rust 的前提条件。

**关键架构决策**：

1. **轻量 C-ABI 桥接（无 codegen）**：在 `rust/easytier_ffi/` 下新建独立 Rust crate，依赖上游 `easytier` `v2.7.1`，以 `cdylib`（Android `.so` / macOS `.dylib`）与 `staticlib`（iOS `.a` / `XCFramework`）双产物输出极简 C-ABI；Dart 侧通过 `dart:ffi` 直接绑定，Android Kotlin 与 iOS Swift（尤其是 `NEPacketTunnelProvider` 独立进程）可直接复用同一份原生库与 C 头文件。
2. **双接入模式全量支持**：
   - **SOCKS5 用户态模式（默认）**：`no_tun = true` + EasyTier 内置 `socks5_proxy = socks5://127.0.0.1:<port>`。零系统权限、Android / iOS / macOS 同源运行；App 内 SSH / SFTP 会话在主机代理选择 `EasyTier` 时经本地 SOCKS5 代理透明连通虚拟网。
   - **TUN 系统 VPN 模式**：
     - Android：`EasyTierVpnService`（继承 `VpnService` + 前台通知 + `VpnService.prepare()` 权限流 + 动态路由/防回环排除本应用），获取 `tun_fd` 后通过 FFI `et_set_tun_fd` 注入 Rust EasyTier 实例。
     - iOS：`EasyTierTunnel`（`NEPacketTunnelProvider` Network Extension，Bundle ID `net.winssh.app.EasyTierTunnel`，App Group `group.net.winssh.app`）在扩展进程内静态链接 `libeasytier_ffi.a`，提取 `utun` fd 注入 `et_set_tun_fd`，并通过 `sendProviderMessage` / App Group 与主 App 同步状态与配置。
3. **100% 桌面端数据格式兼容**：复用现有 SQLite `hosts` 表（`kind = 'easytier'`、`easytier_settings` JSON、`hosts.proxy` JSON），与桌面端 `winssh-pro` 及 `.wspbak` 备份无缝互通，不新建存储表。

---

## 2. 数据契约与桌面端对齐

### 2.1 `hosts` 表 EasyTier 条目映射

| 列名 | 语义 | 默认值 / 示例 |
|---|---|---|
| `kind` | `'easytier'`（`HostKind.easyTier`） | `'easytier'` |
| `name` | 显示名称（可选，空则回退 `hostname`） | `'公司内网'` |
| `hostname` | **网络名称** (`network_name`，必填) | `'corp-mesh'` |
| `password` | **网络密钥** (`network_secret`，可选) | `'secret123'` |
| `port` | `0`（不拼端口） | `0` |
| `easytier_settings` | JSON（出厂档写空串），字段与桌面端一致 | 见下表 |

`EasyTierSettings` 字段（`lib/domain/models.dart`）：

| JSON 键 | Dart 类型 | 默认值 | EasyTier TOML 映射 |
|---|---|---|---|
| `peers` | `List<String>` | `[]` | `[[peer]] uri = "..."` |
| `ipv4` | `String` | `""` | 非空 → `ipv4 = "<cidr>"`, `dhcp = false`；空 → `dhcp = true` |
| `node_name` | `String` | `""` | 非空 → `hostname = "..."` |
| `proxy_networks` | `List<String>` | `[]` | `[[proxy_network]] cidr = "..."` |
| `access` | `"socks5"` \| `"tun"` | `"socks5"` | `socks5` → `flags.no_tun = true`, `socks5_proxy = "socks5://127.0.0.1:<socks5_port>"`；`tun` → `flags.no_tun = false` |
| `socks5_port` | `int` | `11080` | `socks5_proxy` 端口 |
| `listen` | `bool` | `false` | `true` → `listeners = ["tcp://0.0.0.0:<port>", "udp://0.0.0.0:<port>"]`；`false` → `listeners = []` |
| `listen_port` | `int` | `11010` | 监听端口 |
| `latency_first` | `bool` | `false` | `flags.latency_first` |
| `encryption` | `bool` | `true` | `flags.enable_encryption` |

### 2.2 `hosts.proxy` 与 SSH/SFTP 代理联动

- 修复 `ProxyMode.easyTier.asStr`：改为 `'easytier'`（与桌面端 `serde(rename_all = "lowercase")` 一致）。
- 补齐 `HostRow`：新增 `easytierSettings` 与 `proxy` 字段，并在 `_DartHostsApi.update` 保留 `HostRow` 未编辑的其余列（`forwards`/`sftpSettings`/`vncSettings` 等），确保编辑不丢桌面端配置。
- 当 SSH / SFTP 主机配置 `proxy.mode == ProxyMode.easyTier` 时：
  1. 按 `proxy.network` 查找对应的 EasyTier 主机条目（优先匹配 `id`，其次匹配 `hostname` 网络名与 `displayName`）。
  2. 若目标组网未启动，自动按其配置启动并等待就绪（SOCKS5 监听就绪或 TUN 启动完成）。
  3. 若目标组网为 `socks5` 模式，`DartSshSession` 通过自实现的 RFC 1928/1929 `Socks5SshSocket` 经 `127.0.0.1:<socks5Port>` 建立 SSH 连接（同时顺带支持 `ProxyMode.custom` 自定义 SOCKS5 代理）。
  4. 若目标组网为 `tun` 模式，直连目标虚拟 IP / 子网地址（由系统 VPN 路由转发）。

---

## 3. Rust `easytier_ffi` 设计

目录：`rust/easytier_ffi/`

### 3.1 Crate 特性选择

- 依赖 `easytier = { git = "https://github.com/EasyTier/EasyTier.git", tag = "v2.7.1", default-features = false, features = [...] }`
- 启用特性：`wireguard`, `websocket`, `smoltcp`, `tun`, `socks5`, `quic`, `aes-gcm`, `zstd`, `dhcp-ipv4`, `dns-resolver`, `management`
- 刻意关闭 `upnp`（移除 `natpmp`/`netdev` 以确保 `aarch64-apple-ios` 零补丁原生交叉编译）、`cli`、`magic-dns`、`mimalloc`/`jemalloc`：使用系统默认分配器并大幅缩减包体与内存占用，满足 iOS `NEPacketTunnelProvider` 50MB Jetsam 内存上限要求。

### 3.2 C-ABI 接口（`include/easytier_ffi.h`）

所有返回 `char*` 的接口均返回堆分配 UTF-8 C 字符串，调用方必须用 `et_free_string` 释放；返回 `int32_t` 的接口成功返回 `0`，失败返回负值并通过线程安全 `et_last_error()` 读取错误信息。

```c
void et_free_string(char* ptr);
char* et_last_error(void);
char* et_version(void);
char* et_build_config_toml(const char* config_json);
int32_t et_parse_config(const char* config_toml);
int32_t et_start_instance(const char* instance_id, const char* config_toml);
int32_t et_stop_instance(const char* instance_id);
int32_t et_retain_instances(const char* keep_ids_json);
int32_t et_set_tun_fd(const char* instance_id, int32_t fd);
char* et_collect_network_infos(const char* instance_id);
```

### 3.3 统一状态快照 JSON 格式

`et_collect_network_infos` 将 `easytier::launcher::NetworkInstanceRunningInfo` 规整为前端友好的扁平 JSON（IPv4/IPv6 CIDR 全部格式化为标准字符串，延迟统一为 `latency_ms` 浮点毫秒）：

```json
{
  "instances": {
    "<instance_id>": {
      "running": true,
      "error": null,
      "dev_name": "utun4",
      "my_node": {
        "peer_id": 123456,
        "ipv4": "10.144.144.1/24",
        "hostname": "my-phone",
        "version": "2.6.4",
        "nat_type": "PortRestricted",
        "listeners": ["udp://0.0.0.0:11010"],
        "proxy_cidrs": []
      },
      "peers": [
        {
          "peer_id": 789012,
          "hostname": "office-gw",
          "ipv4": "10.144.144.2/24",
          "cost": 1,
          "latency_ms": 14.2,
          "loss_rate": 0.0,
          "rx_bytes": 102400,
          "tx_bytes": 204800,
          "tunnel_proto": "udp",
          "nat_type": "Restricted",
          "version": "2.6.4",
          "proxy_cidrs": ["192.168.10.0/24"]
        }
      ],
      "events": ["..."]
    }
  }
}
```

---

## 4. 双端原生 VPN 桥接（TUN 模式）

统一 Platform Channel：`net.winssh.app/easytier_vpn`

| MethodChannel 方法 | 参数 | 返回值 |
|---|---|---|
| `startTun` | `{instanceId, configJson, tomlConfig, networkName, ipv4, proxyNetworks, mtu}` | `{started, tunFd?, ipv4?, message?}` |
| `stopTun` | `{instanceId?}` | `bool` |
| `getTunStatus` | `{instanceId?}` | `{running, activeInstanceId?, rawInfoJson?}` |
| `updateTunRoutes` | `{instanceId, ipv4, routes}` | `bool` |

### 4.1 Android (`android/app/src/main/kotlin/net/winssh/app/`)

- `EasyTierVpnPlugin.kt`：注册 `MethodChannel`，处理 `VpnService.prepare(activity)` 授权回调、启动/停止前台服务、查询状态。
- `EasyTierVpnService.kt`：继承 `VpnService`：
  - `AndroidManifest.xml` 声明 `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`、`POST_NOTIFICATIONS` 与 `BIND_VPN_SERVICE` 服务定义。
  - 启动流程：先通过 JNI/Dart 启动 EasyTier 实例（或服务内保活），建立 `VpnService.Builder`（`setSession`、`addAddress`、`addRoute`、`setMtu(1380)`、`addDisallowedApplication(packageName)` 防回环），`detachFd()` 或传递 `pfd.fd` 交给 Dart/FFI `et_set_tun_fd(instanceId, fd)`，同时支持 DHCP 拿到虚拟 IP 后动态重建/更新路由。
  - 运行期间维持低干扰前台通知，停止时关闭 `ParcelFileDescriptor` 并 `stopForeground`。

### 4.2 iOS (`ios/Runner/` + `ios/EasyTierTunnel/`)

- `ios/Runner/EasyTierVpnBridge.swift`：通过 `NETunnelProviderManager.loadAllFromPreferences` 配置/保存/启停 `NETunnelProviderProtocol`（`providerBundleIdentifier = "net.winssh.app.EasyTierTunnel"`），将配置传入 `providerConfiguration` 与 App Group `group.net.winssh.app`，并通过 `session.sendProviderMessage` 轮询扩展进程内的 `et_collect_network_infos` 实时状态。
- `ios/EasyTierTunnel/PacketTunnelProvider.swift`：继承 `NEPacketTunnelProvider`：
  - 静态链接 `libeasytier_ffi.a`（通过 Bridging Header 引入 `easytier_ffi.h`）。
  - `startTunnel`：读取配置 → `et_start_instance` → 如 DHCP 模式短轮询等待获取虚拟 IP（或使用配置的静态 IPv4）→ 调用 `setTunnelNetworkSettings` 配置 IPv4 / 子网路由 / MTU → 扫描进程打开的 `utun` 控制 socket fd（优先 `CTL_INFO` 校验 `com.apple.net.utun_control`，回退 KVC）→ 调用 `et_set_tun_fd`。
  - `stopTunnel`：调用 `et_stop_instance` 释放资源。
  - `handleAppMessage`：响应主 App 状态查询，返回 `et_collect_network_infos` JSON。
- Entitlements：`ios/Runner/Runner.entitlements` 与 `ios/EasyTierTunnel/EasyTierTunnel.entitlements` 声明 `com.apple.developer.networking.networkextension` (`packet-tunnel-provider`) 与 `com.apple.security.application-groups` (`group.net.winssh.app`)。

---

## 5. UI 交互与双视觉体系一致性

1. **主机列表与网格（`host_browser.dart` / `os_icon.dart` / `host_actions.dart`）**：
   - `HostKind.easyTier` 成为一等可操作项（不再显示「桌面端专用」只读灰态）：
     - 徽标瓦片：采用 `AppIcons.globe` / `ET` 语义色（在线着 `t.teal` 发光圆点与边框，离线着 `t.sky` 柔底）。
     - 副标题：展示网络名 + 模式徽章（`SOCKS5 :11080` 或 `TUN`）及运行中虚拟 IPv4 / Peer 数量。
     - 列表行尾部提供快捷「启停」按钮（对标 SSH 行的快捷 SFTP 按钮）；点击行进入「EasyTier 组网控制台」。
     - 长按菜单提供：打开控制台、启动/停止组网、移动分组、编辑、复制、删除。
2. **主机编辑页（`host_edit_page.dart`）**：
   - 新建主机顶部提供协议类型切换：`SSH` / `EasyTier`（编辑既有条目时锁定其类型，并兼容编辑既有 SFTP 条目）。
   - **EasyTier 表单**：基本标识（名称、分组）、网络凭据（网络名、网络密钥）、接入模式（SOCKS5 代理 + 端口 / 系统 VPN TUN）、节点与路由（虚拟 IPv4 留空 DHCP、节点名、对等节点 Peers 多行/快捷填入公共节点、子网代理 CIDR 多行）、高级开关（监听入站 + 端口、延迟优先、数据加密）。
   - **SSH/SFTP 表单新增「代理」区块**：支持「无代理 / 全局 / 自定义 SOCKS5 / EasyTier 组网」四档；选 `EasyTier` 时弹出/下拉选择已有 EasyTier 网络条目。
3. **EasyTier 组网控制台（`lib/features/easytier/easytier_console_page.dart`，路由 `Routes.easytier`）**：
   - 顶部操作栏：标题 + 右上角编辑配置按钮。
   - **状态英雄卡**：运行状态点 + 一键「启动 / 停止」主按钮 + 虚拟 IPv4（点按复制）+ 接入入口（`127.0.0.1:11080` 或 `TUN VPN`）+ NAT 类型 / 版本 / 错误提示。
   - **对等节点（Peers）**：卡片列表展示每个 Peer 的节点名、虚拟 IPv4、直连(`P2P`) / 中继(`Relay`)徽章、延迟 ms、丢包率、上下行流量、传输协议与子网路由；已连接的远程虚拟 IP 支持快捷「SSH 连接」或一键复制 IP。
   - **运行事件日志**：可折叠/紧凑等宽日志区域，便于排查打洞/连接问题。
   - 严格遵循 `AppTokens`、双视觉体系（Classic / Glass）与中英双语 `AppTranslations`。

---

## 6. 交叉编译与 CI 集成

- 本地一键脚本：`tool/build_easytier_rust.sh`
  - `./tool/build_easytier_rust.sh macos`：编译本机 `libeasytier_ffi.dylib` 并放入 `build/easytier/` / `macos/Frameworks/` 供 `flutter test` 与 macOS 调试使用。
  - `./tool/build_easytier_rust.sh android`：通过 `cargo-ndk` 编译 `arm64-v8a` / `armeabi-v7a` / `x86_64` 的 `libeasytier_ffi.so` 到 `android/app/src/main/jniLibs/<abi>/`。
  - `./tool/build_easytier_rust.sh ios`：编译 `aarch64-apple-ios` 与 `aarch64-apple-ios-sim`（及可选 `x86_64-apple-ios`），用 `xcodebuild -create-xcframework` 输出 `ios/Frameworks/EasyTierFFI.xcframework`。
- GitHub Actions（`.github/workflows/build-apk.yml`）：
  - 安装 Rust toolchain + `aarch64-linux-android` / `armv7-linux-androideabi` / `x86_64-linux-android` targets + `cargo-ndk` + `protobuf-compiler` (`protoc`) + Cargo 缓存，在 `flutter build apk` 前自动构建并放置三架构 `libeasytier_ffi.so`。
