# WinSSH Pro App · UI 框架选型调研 v1

| | |
|---|---|
| 版本 | v1（调研稿 · 待评审） |
| 日期 | 2026-11-27 |
| 背景 | 原 nsh 方案已彻底否决（见 design-v1.md v0.5），UI 框架重新选型 |
| 方法 | 本会话 WebSearch 不可用；事实经 **gh CLI（GitHub API）、curl（pub.dev / crates.io / itunes JSON API）、WebFetch（官方文档站）** 核实。分析性判断与未核实处明确标注 |
| 关联 | [design-v1.md](design-v1.md) v0.5（硬规则与 §3.3 桥接要求）、[CLAUDE.md](../CLAUDE.md) |

> 结论速览：**推荐 Flutter**（一致性硬规则最强契合 + frb 健康 + ServerBox 活跃 SSH 先例）；
> **备选 Compose Multiplatform**（Rust 亲和、iOS Stable，但终端需自绘）；
> **条件备选 Tauri 2**（引擎复用理想 + 合规已证，但终端中文 IME 是硬伤，须先解决）；
> **不推荐 React Native**（原生控件渲染与一致性硬规则根本冲突）。详见 §6。

---

## 1. 评估维度（硬规则映射）

| 维度 | 来源硬规则 | 评估点 |
|---|---|---|
| 双端一致 | ①② | 渲染机制是否自绘同源；平台默认分叉能否统一；手机/平板形态同源 |
| 引擎复用与桥接 | ④ | Rust 引擎（russh + winssh-db）集成方式；有界队列背压 / UTF-8 组帧 / 合帧 / 类型化边界能否满足 |
| 终端 | ⑤ | VT 组件成熟度；**中文 IME**；触摸选择；扩展键栏；yes 洪水帧率 |
| 键盘 / 返回 | ⑦ + ⑤ | 软键盘几何；Android 预测返回 ↔ iOS 边缘返回对齐 |
| 商店合规 | ⑥ | 静态 bundle 上架可行性与同品类先例 |
| 字体 / 图标 | ③ | 内嵌字体双端渲染一致 |
| 生态 / 团队 | — | 语言栈、维护活跃度、生产先例、许可证 |

---

## 2. 固定前提（已核实，不随框架变）

- **协议引擎固定 Rust**：`russh` 当前 stable **0.65.4**（2026-11-21，crates.io 核实）；`russh-sftp` 4.0.0；
  `russh-keys` 0.49.2 **停滞**（2025-01-08，先例 Voltius 改用 `ssh-key` 0.6）。
- **winssh-db 可 path 复用**：依赖仅 sea-orm / tokio / anyhow / dirs / log / chrono / rust-i18n，**无 GUI**
  （本地 `../winssh-pro/crates/winssh-db/Cargo.toml` 核实）。
- **winssh-backup 整 crate 不可移动复用**：经 winssh-s3 / webdav → domain → gpui_kit 依赖桌面 GUI
  （本地核实）；容器 `encrypt_backup` / `decrypt_backup` 函数复制 + 同版本加密依赖（design §6.5 / R3）。
- **crypto 后端**：russh 可选 `ring` / `aws-lc-rs`；Android 上 aws-lc-rs 路径有 TLS 卡死报告，先例用 **ring + rustls**。
  **ring 后端下 russh `rsa` 特性可用**（Voltius Cargo.toml 核实）→ design R11 的 rsa 冲突是 nsh 依赖图特有，非 russh 固有。
- **桥接要求与框架无关**（design §3.3）：有界队列背压传回 TCP、UTF-8 组帧、每 UI 帧至多一次 data 交付、类型化边界。
  **任何候选都需应用层实现这些语义，框架只提供传输通道**——这是评估④时的统一口径。

---

## 3. 候选总览与仓库健康（核实日期 2026-11-27）

| 候选 | 渲染机制 | 当前版本（日期） | 语言栈 | 健康 |
|---|---|---|---|---|
| **Flutter** | 自绘 Impeller | ~3.50（docs 2026-08） | Dart + Rust（frb） | 活跃 |
| **Tauri 2** | WebView（WKWebView / Blink） | 2.12.7（2026-11-18） | TS/Web + Rust | 活跃 |
| **Compose Multiplatform** | 自绘 Skiko（Skia） | 1.12.2（2026-10-15） | Kotlin + Rust | 活跃 |
| **React Native** | 原生控件（Skia 可选） | 0.88.1（2026-10-27） | TS/JS + Rust | 活跃 |
| Lynx | 原生 / 自绘可选 | 4.2.0（2026-10-27） | ReactLynx（TS） | 活跃 |
| Dioxus | WebView / 实验 WGPU | 0.7.10（2026-07-30） | Rust | 活跃 |
| Slint | 自绘 | 1.19.1（2026-11-24） | Rust / .slint | 活跃 |
| Qt / QML | 自绘 RHI | 6.12 | QML/C++ + Rust（cxx-qt） | 活跃 |
| .NET MAUI | 原生控件 | net10 preview | C# | 活跃 |
| Capacitor | WebView | 8.6.3（2026-11-25） | Web + 原生插件 | 活跃 |

---

## 4. 逐候选详评

### 4.1 Flutter（推荐）

- **一致性**：Impeller 为 iOS 唯一引擎、Android API 29+ 默认（docs.flutter.dev/perf/impeller，对应 Flutter 3.50 / 2026-08-21，WebFetch 核实）。自绘同源管线，ui 层自绘天然满足①②；Cupertino/Material 默认存在但控件完全可控。
- **引擎 / 桥接**：`flutter_rust_bridge` **2.13.0**（2026-08-23，pub.dev 核实）活跃；Rust `async fn`→Dart `Future`、`StreamSink<T>`→Dart `Stream<T>`；有界 mpsc + 合帧在引擎侧实现，frb 负责传输；codegen 类型化边界。ServerBox 用 frb 2.13 做 SSH App（pubspec 核实）。
- **终端**：`xterm.dart` 上游**停滞**（pub.dev 4.0.0 / 2024-02-27；repo pushed 2025-06-19，111 open issues，核实）→ 需自维护 fork；ServerBox vendored fork（lollipopkit/xterm.dart，pushed 2026-11-12，核实）证明可行。Flutter 终端为原生 widget，IME 经 Flutter 文本输入系统，**比 WebView 结构性更可控**。
- **键盘 / 返回**：预测返回自 3.16 stable，`PopScope` 预判决 API 与 Cupertino 滑动返回同机制（docs.flutter.dev 核实）→ 满足⑦。
- **合规**：静态 bundle，Flutter 上架常规。
- **先例**：**ServerBox**（9076★，pushed 2026-11-26，Flutter + Rust + frb + xterm fork，核实）——同品类同栈活跃先例。
- **风险**：xterm fork 需自维护；引入 Dart 语言；包体增量。
- **语言 / 团队**：Dart 为新语言（项目原 TS/Rust）。

### 4.2 Tauri 2 移动端（条件备选）

- **一致性**：UI 同一套 Web 代码，但 iOS WKWebView（WebKit）vs Android System WebView（Chromium/Blink）引擎不同 + Android 碎片化（v2.tauri.app/reference/webview-versions）；文本渲染 / 键盘视口天然分叉，自绘 + 走查兜底但**引擎层差异无法完全消除** → ①「完全一致」承压。键盘视口分叉实证 tauri#7868 / #9907（open）。
- **引擎 / 桥接**：**理想**——后端即 Rust 同进程，直接依赖 russh + winssh-db，无桥接重写。Voltius Cargo.toml 核实：tauri 2 + russh 0.65.0（ring, rsa）+ russh-sftp 2.3 + tokio + rusqlite bundled + ssh-key 0.6，双端上架。IPC `Channel` 有序高吞吐、二进制 Raw→ArrayBuffer；**无内置发送端背压** → §3.3 有界队列 + 合帧 + rAF 节流应用层实现（无框架阻碍）；事件系统不适合高吞吐（#13405：3MB≈200ms）。tauri-specta 类型化。SeaORM 移动直接案例未查证（sqlx 官方插件 full 支持，推断可行，需实测编译）。
- **终端**：**硬伤**——xterm.js 官方仅承诺桌面 evergreen 浏览器，无移动支持声明；维护者称移动支持 "non-existent"、"not a priority"（#5377，核实 open）；触摸选择 #3727 open since 2022；中文 IME 多个 open 缺陷（#3600 / #6259 / #6009 核实 open；#5835 iOS 26 中文标点丢失、#6289 Android 17 IME 漏 DEL）→ **中文 IME（硬需求⑤）需大量应用层补丁，不能开箱即用**。fressh 已弃 xterm.js 转原生 Alacritty 渲染（核实）。扩展键栏自绘（先例均如此）。
- **键盘 / 返回**：预测返回修复 PR#16548 已 merged 但随 **2.13** 发布（当前 stable 2.12.7，核实）；无 JS 预测返回进度 API、iOS 无原生边缘返回 API → 需自定义 Kotlin/Swift 插件对齐⑦。软键盘 #7868 / #9907 open。
- **合规**：**已证**——三个 Tauri SSH/SFTP App 上架（itunes lookup 核实：Voltius v0.84.1 / Shell360 v0.2.8 / RSSH v1.0.8）；静态 bundle 不违反 2.5.2；需加密出口合规申报（ITSAppUsesNonExemptEncryption）。Xcode 26 链接问题 #15066（open，high priority；Apple 自 2026-04-28 强制 iOS 26 SDK）。
- **先例**：Voltius（最直接，同栈，"Early beta"，Android 仅 arm64）、Shell360（1161★）、RSSH。
- **风险**：xterm.js 移动 IME（硬需求）、WebView 引擎一致性、预测返回 / 键盘需原生插件、Xcode 26 工具链。
- **语言 / 团队**：保留 TS + Rust（最贴近现有技能）。

### 4.3 Compose Multiplatform（备选）

- **一致性**：Skiko 自绘 Skia（M132），iOS/Android 同管线 → 契合①；但 1.12 默认向平台习惯靠拢（iOS-styled selection handles、nav defaults，release notes）→ 需显式统一。
- **引擎 / 桥接**：Rust 互操作走 **Gobley**（uniffi KMP 绑定，活跃 fork，v0.3.7 / 2025-10，pinned uniffi 落后上游 0.32.x）或 Android JNI + iOS Kotlin/Native cinterop；成熟度中等，比 frb 多手工。async→suspend 有上游支持；背压 / 合帧自建。
- **终端**：**无成熟双端组件**——composetty（1★，pushed 2026-08-19，libghostty-vt，未发布 Maven，核实）萌芽；connectbot/termlib Android 专用；jediterm Swing 桌面。→ 终端大概率**自绘**（Compose Canvas/Skia + Rust VT 如 alacritty_terminal，fressh 验证的模式）或押注 composetty。中文 IME 经 Compose 文本框，iOS 历史问题持续修复（1.8 中文键盘中断、1.13 CJK 标点 caret），**终端级真机质量未查证**。
- **键盘 / 返回**：`PredictiveBackHandler` 自 1.8.0（release notes）→ 满足⑦。
- **合规**：静态 bundle，CMP 上架常规。
- **先例**：Sony / Bitkey / BiliBili / Wrike / Meituan（通用 App，非 SSH 终端；官方 case studies）；iOS 自 1.8.0 **Stable**（官方 FAQ："Android, iOS, and desktop are Stable and ready for production"）。
- **风险**：终端需自绘（最大缺口）、iOS 中文 IME 真机验证、Gobley 第三方成熟度、引入 Kotlin。
- **语言 / 团队**：Kotlin 为新语言。

### 4.4 React Native（不推荐）

- **一致性**：核心组件渲染平台原生件（`TextInput`→EditText / UITextField，官方文档）→ **与①天然冲突**；全自绘需 react-native-skia（v3.13.1 Graphite/Dawn，要求 RN≥0.79 + New Arch + React≥19，Android Vulkan 1.1，无 Vulkan 设备空白→回退 v2），但 Skia 是图形 canvas 非 widget 工具箱 → 文本输入 / IME / 无障碍 / 导航全自建，中文 IME 质量未查证。
- **引擎 / 桥接**：ubrn（uniffi-bindgen-react-native）0.31.0-8（2026-11-24）官方自称 "early development, not production" 但有上架用户（Whip 等）；Nitro Modules 替代。
- **终端**：**Whip**（155★，AGPL-3.0，上架，RN + russh，核实）xterm.js in WebView + **有界 Rust mailbox + 写完成信用背压绕过 JS 线程**（与 §3.3 同构，Pixel 9 Pro 帧延迟中位 ~15.84ms，iOS 未验证）；fressh 转原生 Alacritty（russh + alacritty_terminal + 渲染器单 .so，核实）。xterm.js 移动 IME 缺陷同样适用。
- **返回**：New Arch 唯一（0.82+ 全 New Arch，0.84 legacy 移除）。
- **裁决**：与一致性硬规则根本冲突，全自绘代价高且 IME 未证；不推荐。Whip 的背压桥接模式可借鉴（AGPL，不可抄码）。

### 4.5 其他候选（一句话裁决）

- **Lynx 4.2.0**：pixel-perfect 自绘渲染器可选（默认 native），TikTok/CapCut 生产；但 ReactLynx web 栈、无官方 Rust/uniffi 桥接与终端组件（未查证到）→ 排除。
- **Dioxus 0.7.10**：Rust 同语言集成最顺，但移动 UI = WebView（xterm.js IME 缺陷适用）或实验 WGPU；双端 WebView 引擎差异 → 排除（终端硬需求）。
- **Slint 1.19.1**：Rust 原生自绘，①④契合高；但 iOS "Initial support"（1.12 / 2025-06），2026 仍修 Metal/120Hz/UIScene 基础，无 VT 组件，iOS 成熟度标签 / 许可证未查证 → 观察。
- **Qt / QML 6.12**：scene graph 自绘 RHI 满足①，cxx-qt 0.10.0 活跃；但 LGPLv3 / 商业许可（Virtual Keyboard GPLv3）、移动部署 / 生态成本高 → 排除（许可 / 生态）。
- **.NET MAUI**：原生控件渲染（官方文档）→ 与①冲突，无成熟自绘 widget 生态，Rust 经 C# P/Invoke 间接 → 排除。
- **Capacitor 8/9**：WebView，xterm.js 移动 IME 缺陷适用，无成熟 Rust 桥接 → 排除。

---

## 5. 对比矩阵（硬规则 × 候选）

| 维度 | Flutter | Tauri | CMP | RN |
|---|---|---|---|---|
| ① 双端一致 | ✓✓ 自绘同源 | △ WebView 引擎分叉 | ✓ 自绘（需统一默认） | ✗ 原生件冲突 |
| ④ 引擎复用 | ✓ frb 健康 | ✓✓ 同进程直依赖 | △ Gobley/cinterop | △ ubrn 非生产 |
| ④ 桥接要求 | ✓ 应用层 | ✓ 应用层（Channel） | ✓ 应用层 | ✓ 应用层（Whip 模式） |
| ⑤ 终端组件 | ✓ xterm fork | ✗ xterm.js 移动不支持 | ✗ 需自绘 | △ WebView/原生 |
| ⑤ 中文 IME | ✓ Flutter 输入（可控） | ✗ 多个 open 缺陷 | △ 需真机验证 | ✗ 未证/缺陷 |
| ⑦ 预测返回 ↔ iOS | ✓ 3.16+ PopScope | △ 2.13 + 原生插件 | ✓ 1.8+ BackHandler | △ |
| ⑥ 合规先例 | ✓ 常规 | ✓✓ 3 个上架 SSH | ✓ 常规 | ✓ Whip 上架 |
| 语言栈 | Dart（新） | TS+Rust（贴近） | Kotlin（新） | TS+Rust（贴近） |
| 终端先例 | ServerBox 活跃 | Voltius/Shell360 | 无 SSH 终端 | Whip/fressh |

✓✓ 强 / ✓ 满足 / △ 有条件·需工作 / ✗ 硬伤

---

## 6. 推荐与理由

**推荐 Flutter（首选）**
- 一致性硬规则①②的最强契合（Impeller 自绘同源，无需对抗框架）。
- frb 2.13 健康 + ServerBox 活跃 SSH 先例（同品类同栈）。
- 终端经自维护 xterm fork 可控，中文 IME 走 Flutter 输入系统（比 WebView 结构性更稳）。
- 预测返回与 iOS 边缘返回同机制（PopScope）。
- 唯一实锤风险（xterm 上游停滞）已被 fork 先例化解。

**备选 Compose Multiplatform**（若团队偏 Kotlin / Rust 原生亲和）
- 自绘一致 + iOS Stable + 生产案例；Rust 亲和。
- 代价：终端需自绘（Canvas/Skia + alacritty_terminal）、iOS 中文 IME 真机验证、Gobley 成熟度。

**条件备选 Tauri 2**（若优先保留 TS+Rust 且接受终端改造）
- 引擎复用理想 + 合规已证（3 个上架）+ 语言最贴近。
- 前提：解决终端——要么大量补丁 xterm.js 移动 IME（维护者不优先，结构性风险），要么改原生终端渲染器插件（fressh 模式，工作量大，削弱 WebView 简洁性）；并接受 WebView 引擎一致性差异 + 自写预测返回 / 键盘原生插件。
- **若终端中文 IME 不能稳过 M0，则不满足硬需求⑤，应弃。**

**不推荐 React Native**（与一致性硬规则根本冲突）；其他候选见 §4.5 排除理由。

**交用户权衡的因素（非调研擅断）**
- **语言 / 团队**：Flutter 引入 Dart、CMP 引入 Kotlin；Tauri / RN 保留 TS+Rust。若团队强烈偏好 TS，Tauri 的终端改造代价 vs Flutter 的 Dart 学习成本需权衡。
- **终端路线是决策核心**：移动 SSH 的稳健终端是**原生渲染器**（非 WebView xterm.js）；Flutter 有现成 fork，CMP 需自建，Tauri 需改造。

---

## 7. M0 验证清单（选型定案后，真机）

**通用（所有候选）**
- [ ] 终端中文 IME 组合输入（含标点 / 候选词）+ 扩展键栏 Ctrl/Alt 粘滞
- [ ] yes 洪水 60s 帧率（目标不掉帧）；100MB 上传 / 下载
- [ ] 有界队列背压传回 TCP（洪水下内存有界）；每 UI 帧至多一次 data
- [ ] winssh-db 移动交叉编译 + 建库读写；.wspbak 明文 / 加密往返字节级一致
- [ ] Android 预测返回 ↔ iOS 边缘返回语义对齐
- [ ] 平板双栏 vs 手机单栏；内嵌字体双端渲染走查
- [ ] 杀后台 30s 回前台断线横幅 + 重连

**候选专属**
- Flutter：xterm fork 中文 IME / 触摸选择真机；frb Stream 背压；包体增量
- Tauri：xterm.js 移动 IME 补丁可行性（或原生渲染器原型）；Channel 移动吞吐基准；2.13 预测返回；Xcode 26 链接；SeaORM 移动编译
- CMP：终端自绘原型（Canvas + alacritty_terminal）；Gobley async→suspend 背压；iOS 中文 IME 真机

---

## 8. 未查证 / 存疑清单

1. CMP iOS 中文 IME 终端级真机质量、洪水帧率（无公开定量数据）。
2. RN 全 Skia 自绘下中文 IME 桥接质量。
3. SeaORM 移动直接运行案例（仅 sqlx 官方插件背书 + 推断；winssh-db 具体版本组合需实测编译）。
4. 移动 WebView Channel 吞吐 / yes 洪水帧率公开基准。
5. Slint iOS 成熟度标签 / 许可证；Lynx / Capacitor Rust 官方桥接。
6. Whip iOS 端终端性能（项目自述 "remains unverified"）。
7. App Store 被拒案例无法穷尽（WebSearch 不可用；GitHub issue 检索未见 2.5.2 / 4.2 被拒报告）。
8. russh-sftp 4.0.0 与 russh 0.65.x 兼容矩阵（Voltius 钉 2.3）。

---

## 9. 来源（核实渠道）

- **GitHub API（gh）**：仓库 pushed_at / releases / issues。
- **pub.dev JSON API**：xterm 4.0.0、flutter_rust_bridge 2.13.0、dartssh2 4.2.0。
- **crates.io JSON API**：russh 0.65.4、russh-sftp 4.0.0、russh-keys 0.49.2、tauri 2.12.7、sea-orm / sqlx / tokio。
- **itunes lookup API**：Voltius 6826655375、Shell360 6502880351、RSSH 6787936118。
- **WebFetch 官方文档**：docs.flutter.dev（impeller / predictive-back）、v2.tauri.app（prerequisites / calling-rust / webview-versions）、kotlinlang.org（CMP FAQ / case-studies）、reactnative.dev、Apple App Store Guidelines。
- **本地**：`../winssh-pro/crates/{winssh-db,winssh-backup}/Cargo.toml`。
- **关键 issue（核实 open）**：xterm.js #3600 / #6259 / #6009 / #5377 / #3727；tauri #15066 / #7868 / #9907 / #13405。
- **先例仓库**：ServerBox（lollipopkit/flutter_server_box）、Voltius（VoltiusApp/voltius）、Shell360（nashaofu/shell360）、RSSH（rssh-org/rssh）、Whip（kosumic/whip）、fressh（EthanShoeDev/fressh）、composetty（befrvnk/composetty）、Gobley（gobley/gobley）。
