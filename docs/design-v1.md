# WinSSH Pro App · V1 设计文档

| | |
|---|---|
| 版本 | v1.0（评审稿 · 双视觉系统：经典 Material 3 默认 + 液态玻璃可选，参考 FlClash） |
| 日期 | 2026-11-28 |
| 范围 | 第一版 App：基本 SSH + SFTP |
| 平台 | **仅 iOS / Android（手机 + 平板）**；桌面端已有 WinSSH Pro，不在 App 版范围 |
| 品牌 | **与桌面端同一产品、共用品牌资产**（`assets/` 源自 `../winssh-pro/assets/`，见 7.6） |
| 数据 | **与桌面端 `winssh-pro` 完全同格式**：同一 SQLite schema + 同一 `.wspbak` 备份容器（见第 6 章） |
| 一致性 | **iOS/Android 视觉与操作完全一致，平板同理**（硬规则，见 [CLAUDE.md](../CLAUDE.md) 与 7.0） |
| 技术 | **Flutter（纯 Dart）**：Dart UI + Impeller 自绘 · Dart 协议引擎（dartssh2 + sqlite3 + pointycastle）；与桌面端兼容靠格式契约，不复用 Rust 代码 |
| 视觉稿 | [visual-v1.html](visual-v1.html)（手机 + 平板，深/浅双外观 × 经典/玻璃双体系，悬浮圆角 dock） |
| 状态 | Flutter + 纯 Dart 定案（选型依据 [tech-selection-v1.md](tech-selection-v1.md)）；Rust 引擎已移除，Dart 引擎已实现（dartssh2 SSH/SFTP/传输 + sqlite3 + `.wspbak`），本地 sshd 集成测试通过；UI 层测试仍注入内存占位引擎 |

> **一句话方案**：全部界面用 Flutter（Dart + Impeller 自绘）按第 7 章设计系统实现（仅 iOS/Android，
> 手机优先、平板自适应），SSH/SFTP 协议引擎用**纯 Dart**（dartssh2），终端用 xterm.dart
> （自维护 fork）原生 VT 渲染（能力要求见 2.1 / 3.4），主机密钥 TOFU 校验；
> **数据层用 sqlite3 镜像桌面端同一 SQLite schema，备份用 pointycastle 重实现同一 `.wspbak`
> 容器字节格式，与桌面端备份/同步无缝互通**——兼容靠格式契约，不复用 Rust 代码。
> V1 只做「连得上、敲得爽、传得明白」三件事。

---

## 1. 产品定位与目标

### 1.1 定位

WinSSH Pro 的 App 版：面向开发者与运维人员的**移动端 SSH 客户端**。
与桌面端是**同一产品的不同形态**，共用品牌资产（logo / 应用图标 / 图标集，7.6），
延续 WinSSH Pro「专业、可靠、顺手」的工具定位。手机上是应急运维终端（服务器上出问题时，人在外面也能
连上去处理），平板上是日常轻量终端与文件传输工具。桌面场景由既有的 WinSSH Pro 覆盖，
App 版与桌面版分工明确、不做重复建设。**数据格式与桌面端完全一致**（同一 SQLite
schema、同一备份容器），用户在桌面攒下的主机、凭据、信任记录，备份导入 App 即可用，
反之亦然——这是 App 版相对独立客户端的核心优势。

### 1.2 V1 目标（按优先级）

1. **连得上**：密码 / 私钥两种认证（与桌面端一致），主机密钥指纹校验，断线可感知、可重连。
2. **敲得爽**：完整 VT 终端仿真、中文输入、手机键盘上方的功能键扩展栏（Esc/Ctrl/Tab/方向键）。
3. **传得明白**：SFTP 浏览、上传、下载、基本文件操作，传输进度可见、可取消、完成可分享。

### 1.3 平台策略

| 平台 | V1 定位 |
|---|---|
| iOS / Android（手机） | **主目标**，全部功能按触屏优先设计 |
| iPad / Android 平板 | 自适应布局（SplitView 双栏），功能与手机一致 |
| 桌面（macOS / Windows / Linux） | **不在范围**——桌面端已有 WinSSH Pro |
| Web / 终端 TUI | 不在范围 |

平台范围是产品决策（与桌面端分工）。Flutter 覆盖 iOS/Android 手机 + 平板，
Impeller 自绘渲染满足一致性硬规则（7.0），见第 3 章。

### 1.4 假设与待确认

- **已确认**：平台仅 iOS + Android（含平板）；桌面端由既有 WinSSH Pro 覆盖，App 版不做桌面。
- **已确认**：数据格式必须与桌面端 `../winssh-pro` 保持一致（为备份与同步互通）；
  dock 栏采用悬浮圆角设计（见 7.5）。
- **已确认**：winssh-app 与 winssh-pro 是同一产品的不同形态，**品牌资产共用**；
  已从桌面端复制 logo / 应用图标 / 图标集到本目录 `assets/`（7.6）。
- **已确认（硬规则）**：iOS 与 Android 必须保持一致的视觉与操作体验，不搞平台差异；
  iPad 与 Android 平板同理。手机与平板的区别只是形态（单栏 vs 双栏）。
  规范全文见 [CLAUDE.md](../CLAUDE.md)，设计落地见 7.0。
- 发布路径以 TestFlight / Play 内测起步。
- 最低系统版本按 Flutter 当前 stable 与 Impeller 覆盖确定（Android API 29+ 默认 Vulkan，旧设备 OpenGL 回退），M0 阶段确认。

---

## 2. V1 功能范围

### 2.1 P0 —— 必须有（V1 发布门槛）

**主机管理**
- 主机列表：按桌面端 `host_groups` 分组展示（组头计数、可折叠），协议筛选片，
  搜索（名称/地址/用户名/分组/标签），组内按最近连接排序
- 主机编辑：名称、地址、端口、用户名、认证方式（密码 / 私钥 / 每次询问）
- 密码保存、私钥导入（OpenSSH 格式：ed25519 / ECDSA / RSA，支持带口令的私钥）；
  凭据随主机存同一 SQLite 库（与桌面端同格式，保护策略见 6.3）
- 删除主机（二次确认，同时清理其保存的凭据字段）
- **数据备份**：导出 / 导入 `.wspbak`（与桌面端互认，支持 AES-256-GCM 密码加密，见 6.5）

**SSH 终端**
- 连接状态机：连接中 → 主机密钥确认 → 认证 → 就绪 / 失败，全程可见
- 主机密钥 TOFU：首次连接展示 SHA256 指纹确认；密钥变更红色警告（默认拒绝）
- 认证：密码、私钥（+口令）——与桌面端一致；keyboard-interactive（OTP/2FA）不在 V1 范围（见 5.3 收敛决策）
- 终端：xterm.dart（自维护 fork）原生 VT 组件（1000 行回滚、ANSI 16/256/24bit 色、光标、响铃；数据流要求见 3.4）
- 键盘扩展栏：Esc、Tab、Ctrl（粘滞）、Alt（粘滞）、方向键、常用符号、粘贴、收起键盘
- 窗口尺寸自适应（onResize → SSH window-change）
- 保活（keepalive）与断线检测；断线横幅 + 手动重连；回前台自动探活
- 会话输出复制（整屏/回滚文本）、粘贴
- 多会话并存：会话列表页切换，每个会话独立页面与连接

**SFTP**
- 远程文件浏览：列表（名称/大小/修改时间）、目录导航、面包屑、下拉刷新
- 上传：系统文件选择器 → 传输队列
- 下载：到 App 数据目录 → 完成通知 → 系统分享面板导出
- 文件操作：新建目录、重命名、删除（文件/目录，目录递归删除强确认）、详情（权限/属主/时间/符号链接）
- 传输页：进度、速度、取消、失败重试、已完成列表（分享/删除）
- 从终端页一键打开同一连接的 SFTP（复用 SSH 连接，独立 channel）

**设置**
- 外观：跟随系统 / 浅色 / 深色
- 终端：字号（10–20pt）、配色方案（移植桌面端 alacritty 主题表，设置全局 + 会话按主机覆盖，见 7.4）、回滚行数（500/1000/5000）、响铃触感开关
- 连接：保活间隔（关/15/30/60s）
- 安全：已知主机管理（查看/删除）、私钥管理（查看指纹/重命名/删除）
- 备份与同步：导出备份（分享面板）、导入备份（文件选择器，整库恢复 + 确认）
- 已下载文件管理（分享/删除）
- 关于：版本信息
- 多语言：简体中文 + 英文（跟随系统）

### 2.2 P1 —— 应该有（V1 内尽量做，可裁剪）

- 主机收藏（星标置顶）、复制主机配置、分组管理（新建/改名/删除/拖拽排序；
  分组展示与协议筛选已归 P0，桌面端 `host_groups` 数据 V1 即兼容导入）
- **WebDAV / S3 自动备份同步**（复用桌面端 `BackupConfig`，同键 `backup.config`，见 6.5）
- 主机列表长按菜单（连接、仅 SFTP、编辑、删除）
- SFTP 多选批量下载/删除；显示隐藏文件开关；排序（名称/大小/时间）
- 会话页「最近连接」历史（仅元数据）
- 传输完成系统通知（App 在后台时）
- 终端页字号快捷调节（双指捏合或菜单）

### 2.3 明确不做（V2+，见第 13 章）

端口转发、跳板机/ProxyJump、SSH agent、证书认证、Snippets/命令片段、远程文件编辑、
本地-远程双栏文件管理、增量同步与多设备合并（V1 备份为整库快照）、生物识别应用锁、
平板分屏终端、OTA 热更新（商店版禁用动态代码下发，见 9.5）。
（终端配色主题原列 V2，2026-11-28 提前落地：移植桌面端方案表，见 7.4。）
桌面端其余协议主机（FTP/S3/WebDAV/VNC/RDP/Telnet/串口/EasyTier）V1 只兼容存储、不提供连接。

---

## 3. 技术架构

### 3.1 总览

> **UI 框架已定：Flutter**（Dart + Impeller 自绘渲染；选型依据 [tech-selection-v1.md](tech-selection-v1.md)，
> 2026-11-27 评审定案）。Impeller 自绘同源满足 7.0 一致性硬规则；终端用 xterm.dart 自维护 fork
> （ServerBox 先例）。**协议引擎与数据层为纯 Dart**（Dart 优先硬规则，见 3.2 与第 6 章）；
> 与桌面端兼容靠格式契约（同一 schema + 同一 `.wspbak` 字节），不复用 Rust 代码。

```
┌────────────────────────────────────────────────────────────┐
│  UI 层（Flutter / Dart，Impeller 自绘，UI isolate）          │
│  ui/        设计系统层（全 App 唯一控件来源，第 7 章）        │
│  features/  hosts / terminal / sftp / transfers / …         │
│  state/     全局状态：会话表、传输表、设置                    │
│  engine/    引擎边界：api.dart 契约 + 实现（唯一入口）        │
├────────────────────────────────────────────────────────────┤
│  Flutter 框架 / OS 能力（缺项 ui 层自绘补齐）                │
│  终端渲染 · 导航栈/双栏 · 列表 · 弹层/Toast                  │
│  KV 存储 · 文件系统 · Picker/Share/Clipboard                │
│  键盘帧 / lifecycle / network / Haptics                     │
├────────────────────────────────────────────────────────────┤
│  Dart 引擎（专用后台 isolate，纯 Dart）                      │
│  SshSession   连接/认证/shell channel（dartssh2）            │
│  Sftp         目录与文件操作（dartssh2 SFTP，独立 channel）   │
│  Transfers    上传/下载任务引擎（每任务独立 channel）         │
│  Store        sqlite3（与桌面端同一 schema，Dart 镜像 DDL）   │
│  Backup       .wspbak 容器（pointycastle，与桌面同字节，6.5） │
│  Sync         WebDAV/S3（http 自实现，P1）                   │
│  ── 有界队列 + 合帧交付（要求见 3.3）──                      │
└────────────────────────────────────────────────────────────┘
```

### 3.2 为什么协议引擎与数据层用纯 Dart

1. **Dart 优先硬规则**：能用 Dart 实现的绝不用 Rust。早先「复用桌面 Rust crate」路线
   把数据兼容误读成代码复用，堆出 rust/ 引擎 + frb 桥接 + 交叉编译链，编译困难、环境要求高，
   已整体移除（否决理由见 tech-selection §4）。
2. **数据兼容是格式契约，不是代码复用**：同一 SQLite schema 与 `.wspbak` 字节格式，
   在 Dart 侧镜像同一份 DDL（sqlite3）与同一套容器读写（pointycastle）即可满足（第 6 章），
   无需把桌面 crate 编进 App。
3. **SSH 有成熟纯 Dart 实现**：dartssh2（纯 Dart，无原生依赖）覆盖密钥交换、认证、
   channel 多路复用、SFTP v3；不必自造传输层，也不必引第二语言。
4. **性能关键路径**：加解密与 IO 在专用后台 isolate，不占 UI isolate；洪水输出在
   引擎侧批处理合帧（3.4），UI 只消费合并后的文本。

| 包 | 用途 |
|---|---|
| `dartssh2` | 纯 Dart SSH2 客户端（密钥交换、认证、channel 多路复用、SFTP v3、端口转发） |
| `sqlite3` | dart:ffi 绑定 SQLite C 库（3.x 自带原生资产打包）：Dart 镜像桌面端**同一份建表语句与迁移**，数据格式天然一致 |
| `pointycastle` | 纯 Dart 加密：PBKDF2-HMAC-SHA256 + AES-256-GCM，重实现 `.wspbak` 容器（6.5） |
| `http` + `xml` + `crypto` | WebDAV/S3 四动作自实现（PROPFIND + SigV4 签名），P1 同步落点（6.5） |

桌面端 crate 是**格式事实来源**而非依赖：`winssh-db/src/lib.rs`（SCHEMA 13 / MIGRATIONS 36）
与 `winssh-backup/src/lib.rs`（容器字节）逐字对照镜像，锁版本随桌面 schema 演进同步（6.2 / 6.5）。
`winssh-domain` 依赖桌面 UI 框架 gpui_kit，本就不复用；App 侧类型按 DB 列自行镜像（6.2）。

UI ↔ 引擎边界是**纯 Dart 接口**（`lib/engine/api.dart`，唯一入口，契约见 3.5）：
异步调用 → `Future`、事件流 → `Stream`；引擎跑在专用后台 isolate，经消息通道与 UI isolate
通信，须满足 3.3 的硬性要求。无桥接 codegen、无第二语言。

### 3.3 UI ↔ 引擎数据流要求（isolate 消息通道 + 引擎侧语义）

dartssh2 的 socket 回调与加解密跑在引擎后台 isolate，而 UI 回调只能在 UI isolate 投递。
两 isolate 经 `SendPort`/`ReceivePort` 消息通道通信，下列语义在引擎侧实现：

- **下行**：连接/认证/write/resize/close 等经接口导出为 Dart `Future`，命令消息送引擎
  isolate await dartssh2，加解密与 IO 不占 UI isolate。
- **上行**：会话事件经**有界队列**投递（背压一路传回 TCP 窗口——dartssh2 socket 订阅
  pause/resume，绝不无界缓冲）；在 UI isolate 侧取出、合并后交付。
- **UTF-8 组帧**：跨包的多字节字符保留尾字节到下一批（`Utf8Decoder` 流式解码）；非法字节 → U+FFFD。
- **合帧是硬要求**：洪水输出下每个 UI 帧至多一次 data 交付（见 3.4）。

此形态（有界队列 + 事件泵 + 合帧交付）与早先 Rust 版同构，只是传输换成 Dart isolate 消息；
M0 真机验证（背压传回 TCP、合帧、xterm fork）。isolate 划分（每会话 vs 共享引擎 isolate）
M0 定，接口不变。

> 实现状态：当前 dartssh2 协议层与 UI 同 isolate（接口与事件语义已按本节落地，含 socket
> pause/resume 背压与 12ms 合帧）；独立引擎 isolate 的划分待 M0 真机性能验证后接入，
> 对外 `EngineApi` 契约不变。

### 3.4 终端数据流（性能关键路径）

```
SSH 服务器字节流
  → dartssh2 channel data（引擎 isolate）
  → 流式 UTF-8 解码（跨包保留半个码点；非法字节 → U+FFFD）
  → 8–16ms 窗口批处理合并（防止 yes/cat 大文件刷爆事件通道）
  → isolate 消息流 → Dart session.onData
  → xterm Terminal.write(text)（fork，原生 VT 仿真与渲染）

用户键入（含扩展栏合成键）
  → Terminal.onData({data}) → session.write(data) → UTF-8 字节 → SSH

终端尺寸变化 → Terminal.onResize({cols,rows}) → session.resize()
标题变化     → Terminal.onTitleChange → 会话页副标题
响铃         → Terminal.onBell → Haptics.notification("warning")
```

设计约束：
- **批处理是硬要求**：`data` 事件频率上限约 60–120 次/秒，单次 payload 无上限
  （引擎侧合并），保证 UI isolate 不被事件风暴打满。
- **密码套件偏好**：dartssh2 纯 Dart 的 AES-GCM 实测约 1.4MB/s，ChaCha20-Poly1305 /
  AES-CTR 约 32MB/s。客户端把 ChaCha20-Poly1305 置顶（AEAD），其次 AES-CTR（EtM），
  AES-GCM 仅作兼容兜底——否则与 OpenSSH 协商到 GCM 会把终端输出和大文件传输拖慢
  一个数量级（实现见 `dart_ssh_session.dart` 的 `_algorithms`）。
- 会话在引擎侧保留**最近 256KB 输出环形缓冲**：页面被弹出后重新进入时回放，
  解决「切走再切回丢屏」问题（页面在导航栈内保持挂载，但跨 tab 重开会话页
  是新实例）。
- `Terminal.write` 接受字符串，二进制输出（如 `cat` 二进制文件）按 U+FFFD 呈现，
  与主流终端行为一致，V1 接受。

### 3.5 引擎对外接口（Dart 契约）

> **事实来源是 `lib/engine/api.dart`（纯 Dart 接口，唯一边界）**，UI/state 层只依赖它。
> 以下 TS 记法为评审示意，与 api.dart 同构：异步调用 → `Future`；事件流 → `Stream`。
> 当前实现：`lib/engine/ssh|sftp|transfers/` 为真实 dartssh2 引擎（应用入口）；
> `lib/engine/stub/` 仅在 UI 测试/离线预览中经 `DartEngineApi.forTest()` 注入，
> 与真实引擎同接口，UI 层零改动。

```ts
// ── SSH 会话 ──────────────────────────────────────────────
type SessionState =
  | "connecting" | "hostkey" | "auth" | "ready"
  | "disconnected" | "failed";

interface ConnectOptions {
  host: string; port: number; username: string;
  keepaliveSecs: number; connectTimeoutMs: number;
}

class SshSession {
  /** 建立 TCP + 密钥交换；主机密钥状态经 "hostkey" 事件给出 */
  static connect(opts: ConnectOptions): Promise<SshSession>;
  readonly id: string;

  /** 主机密钥事件后调用：信任（写入 trusted_hosts 表）或拒绝（断开） */
  respondHostKey(trust: boolean): void;
  /** 认证：二选一，按 "auth" 事件给出的可用方法调用 */
  authPassword(password: string): Promise<void>;
  authKey(privateKeyPem: string, passphrase?: string): Promise<void>;

  /** shell channel（认证就绪后） */
  openShell(cols: number, rows: number): Promise<void>;
  write(data: string): void;
  resize(cols: number, rows: number): void;
  /** 重连：沿用同一 id 与配置，重新走状态机 */
  reconnect(): Promise<void>;
  disconnect(): void;
  /** 重开页面时回放最近输出（≤256KB） */
  backlog(): Promise<string>;
  dispose(): void;

  on(e: "hostkey", cb: (v: {
    status: "unknown" | "changed";
    keyType: string; fingerprintSha256: string;
  }) => void): () => void;
  on(e: "auth", cb: (v: {
    methods: ("password" | "publickey")[];
    failure?: string;          // 上一次尝试失败原因
  }) => void): () => void;
  on(e: "state", cb: (v: { state: SessionState; reason?: string }) => void): () => void;
  on(e: "data", cb: (v: { data: string }) => void): () => void;
  on(e: "exit", cb: (v: { code: number | null }) => void): () => void;
}

// ── SFTP（同一 SSH 连接上的独立 channel）────────────────────
interface RemoteEntry {
  name: string; kind: "file" | "dir" | "link" | "other";
  size: number; mtimeMs: number; mode: number;
  uid: number; gid: number; linkTarget?: string;
}

class Sftp {
  static open(sessionId: string): Promise<Sftp>;
  realPath(path: string): Promise<string>;
  list(path: string): Promise<RemoteEntry[]>;
  stat(path: string): Promise<RemoteEntry>;
  mkdir(path: string): Promise<void>;
  rename(from: string, to: string): Promise<void>;
  remove(path: string): Promise<void>;
  removeDir(path: string, recursive: boolean): Promise<void>;
  close(): void; dispose(): void;
}

// ── 传输引擎（全局；每任务独立 SFTP channel，避免阻塞浏览）──
interface TransferProgress {
  id: string; direction: "up" | "down";
  sessionId: string; remotePath: string; localPath: string;
  done: number; total: number; bytesPerSec: number;
  state: "queued" | "running" | "done" | "failed" | "cancelled";
  error?: string;
}

const Transfers: {
  /** 下载：引擎直写本地路径，不经 UI isolate */
  download(sessionId: string, remotePath: string, localPath: string): Promise<string>;
  /** 上传两段式（占位接口）：分块暂存 → commit 走 SFTP；Dart 引擎 M3 收敛为直读暂存文件 */
  uploadStage(sessionId: string, remotePath: string, totalSize: number): Promise<string>;
  uploadChunk(stageId: string, dataBase64: string): Promise<void>;
  uploadCommit(stageId: string): Promise<string>;   // → transferId
  uploadAbort(stageId: string): void;
  cancel(transferId: string): void;
  retry(transferId: string): Promise<string>;
  list(): Promise<TransferProgress[]>;
  on(e: "progress" | "done", cb: (v: TransferProgress) => void): () => void;
};

// ── 数据层（sqlite3 镜像桌面端同一 SQLite schema，见第 6 章）──
// 列名与桌面端 hosts / credentials / trusted_hosts / settings 表逐字一致。
interface HostRow {
  id: string; groupId: number; name: string;
  user: string; hostname: string; port: number;
  kind: "ssh" | "sftp" | string;      // 其余协议只读兼容（2.3）
  authMethod: "password" | "key" | "agent";
  promptEveryTime: boolean;           // App 侧标记（app.prompt_hosts，见 6.2）
  password: string;                  // 凭据随库（6.3），UI 侧不缓存不落日志
  keyContent: string;                // 私钥 PEM 本体（桌面端语义：存内容不存路径）
  keyPassphrase: string;
  tags: string[]; sortOrder: number;
  // forwards/proxy/各协议 settings 等 JSON 列：App 原样透传，不解析不丢弃
}

const Hosts: {
  list(): Promise<HostRow[]>;
  create(draft: Omit<HostRow, "id">): Promise<HostRow>;
  update(row: HostRow): Promise<void>;
  remove(id: string): Promise<void>;           // 级联删行内凭据字段
  groups(): Promise<{ id: number; name: string; sortOrder: number }[]>;
};

const Credentials: {                            // 桌面端「保险箱」credentials 表
  list(): Promise<{ id: string; name: string;
    kind: "password" | "private_key" | "token"; fingerprint: string }[]>;
  /** 导入并校验私钥；写入 credentials 表（PEM 本体 + 指纹 + 算法） */
  importKey(name: string, pem: string, passphrase?: string): Promise<{
    id: string; algorithm: string; fingerprint: string; encrypted: boolean;
  }>;
  remove(id: string): Promise<void>;            // 不影响 hosts（桌面端语义：无外键）
};

const TrustedHosts: {                           // 桌面端 trusted_hosts 表
  list(): Promise<{ hostname: string; port: number; keyType: string;
    fingerprint: string; createdAt: string; lastSeen: string }[]>;
  remove(hostname: string, port: number): Promise<void>;
};

const Settings: {                               // settings 键值表（值一律字符串/JSON）
  get(key: string): Promise<string | null>;     // 沿用桌面端键：terminal.font 等
  set(key: string, value: string): Promise<void>;
};

// ── 备份（pointycastle 重实现 .wspbak 容器，与桌面同字节，见 6.5）────
const Backup: {
  /** VACUUM INTO 一致性快照 → .wspbak（password 非空则 AES-256-GCM） */
  export(password?: string): Promise<{ path: string; size: number }>;
  /** 校验魔数/版本/解密 → 预览摘要（主机数等），不落库 */
  inspect(path: string, password?: string): Promise<{
    hosts: number; credentials: number; trustedHosts: number; encrypted: boolean;
  }>;
  /** 整库恢复：旧库加时间戳后缀保留（与桌面端一致），确认后替换 */
  restore(path: string, password?: string): Promise<void>;
};

```

**数据量约束**（设计决策）：
- 单文件**不限大小**：流式读盘按 768KB 分块写暂存（8.2），整文件不进内存；磁盘不足写盘失败 → 任务 failed。
- 下载完全在引擎 isolate 落盘（App 数据目录下），UI 只收进度事件，无跨 isolate 大流量。
- 进度事件节流 ≤4 次/秒/任务。
- **上传简化（M3）**：base64 分块过桥（uploadStage/Chunk/Commit）是 frb 时代的背压 workaround；
  Dart 引擎落地时收敛为引擎直读本地暂存文件流式上传（`upload(sessionId, remotePath, localPath)`），
  去掉分块过桥——占位接口届时同步简化。暂存仍保留（Picker 在 iOS 给字节不给路径）。

### 3.6 目录结构（Flutter 工程）

```
winssh-app/
├── assets/                  品牌 logo SVG、应用图标、终端字体（品牌单源，7.6）
├── docs/                    design-v1.md / visual-v1.html / tech-selection-v1.md
├── lib/
│   ├── ui/                  设计系统层（第 7 章组件清单，全 App 唯一控件来源）
│   ├── state/               hosts / sessions / transfers / settings
│   ├── features/            hosts / terminal / sftp / transfers / settings
│   ├── db/                  sqlite3 数据层（与桌面端同 schema）
│   ├── shell/               compact/regular 两套壳与路由（Navigator / Router）
│   ├── l10n/                zh-Hans / en 文案
│   └── engine/              引擎边界（纯 Dart，唯一入口）
│       ├── api.dart         接口契约 + 数据模型（§3.5）
│       ├── registry.dart    入口注册（返回真实 Dart 引擎）
│       ├── ssh/             dartssh2 会话：TOFU / 认证 / shell / 背压
│       ├── sftp/            dartssh2 SFTP 通道
│       ├── transfers/       传输引擎（上传暂存 + 下载流式）
│       ├── stub/            内存占位实现（仅 UI 测试经 forTest 注入）
│       └── *.dart           dart_engine 聚合入口 / .wspbak 备份 / WebDAV/S3 同步
├── third_party/xterm/       xterm.dart 自维护 fork（ServerBox 式 vendored，见 R12）
└── test/                    flutter test（widget/单元/引擎，全部 Dart）
```

「ui 层唯一控件来源、engine 唯一引擎入口」两条原则；入口 main.dart mount Root。
无 Rust crate、无 frb codegen、无交叉编译脚本——构建只需 Flutter SDK。

---

## 4. 信息架构与导航

### 4.1 两套壳，一套页面

导航栈用 Flutter Navigator / Router（预测返回经 `PopScope`，iOS 边缘返回经 Cupertino 路由），
页面在栈内保持挂载与状态。**一致性硬规则（7.0）**：两端导航语义必须对齐
（返回手势/返回键行为一致）；双栏（SplitView）若两端行为/观感有分叉（iPad 系统分栏
控制器 vs Android 双栏），由 ui 层自绘统一双栏（同一宽度断点与拖拽逻辑），M0 验证。

**紧凑壳（手机、平板窄分屏）** —— 宽度断点判定 compact（MediaQuery）：

```
FloatingDock（FlClash 壳层 + 几何移植，见 7.5）
├─ 主机   导航栈: hosts → host-edit / session → sftp → transfers
├─ 会话   导航栈: sessions → session → sftp → transfers
└─ 设置   导航栈: settings → known-hosts / keys / backup / downloads / about
```

**常规壳（iPad、Android 平板横屏）**：

```
SplitView
├─ 侧栏（固定）      搜索 + 主机列表；底部入口：会话 / 传输 / 设置
└─ 内容栏导航栈   session / sftp / host-edit / transfers / settings…
```

- 常规壳下 FloatingDock 隐藏，侧栏入口用 `ui/SidebarItem` 呈现；
  平板终端多会话标签（P1）。
- **侧栏收起（2026-11-28，FlClash `NavigationSidebar` 同交互）**：侧栏顶部收起按钮
  （`AppIcons.sidebarLeft / sidebarRight` → Cupertino `sidebar_left / sidebar_right`）
  在 320pt 展开 ↔ 48pt icon rail 间切换（FlClash `_expandedWidth / _compactWidth`
  同值）；250ms easeOutCubic 宽度过渡，标签/徽章淡出（opacity = (p−0.4)/0.6 clamp），
  行按展开宽排布后裁切、图标位置不动（FlClash OverflowBox 同手法）；rail 态入口
  标签改 tooltip；搜索框与主机列表 rail 态隐藏且不可点；状态持久化
  `app.sidebar_collapsed`（'1'/'0'，随备份往返、桌面端原样保留）；双视觉体系同行为。
- FloatingDock 悬浮于内容之上（内容底部留白避免遮挡），三页各自的导航栈根页显示，
  push 二级页后隐藏；切换 tab 用 Haptics.selection()。
- 传输页从 SFTP 工具栏（带进行中角标）与会话页工具栏进入；不占一级 tab，
  保持「基本版」的克制。

### 4.2 路由表（设计草案）

```ts
type Route =
  | { t: "hosts" }
  | { t: "host-edit"; id?: string }          // 无 id = 新建
  | { t: "sessions" }
  | { t: "session"; sessionId: string }      // 终端页（可绑定已有会话）
  | { t: "sftp"; sessionId: string; path?: string }
  | { t: "transfers" }
  | { t: "settings" }
  | { t: "known-hosts" } | { t: "keys" } | { t: "backup" }
  | { t: "downloads" } | { t: "about" };
```

### 4.3 会话与页面的关系（重要设计决策）

- **会话是全局对象**（Dart `SshSession` + UI store 条目），页面只是会话的视图。
- 从主机列表点按 → 创建会话 → 在当前栈 push 终端页。
- 返回（手势/返回键）**只离开页面，不断开连接**；会话仍在「会话」tab 可见。
- 从会话 tab 重开 → push 新终端页实例 → `session.backlog()` 回放最近输出。
- 显式断开只在：终端页菜单「断开」、会话列表滑动「断开」、认证失败放弃。
- 同一主机允许多个会话（各自独立连接），V1 不做数量上限（dartssh2 轻量）。

---

## 5. 屏幕与交互设计

> 线框为手机紧凑布局（左侧竖线为屏幕边界，非等宽对齐图）。
> 所有控件来自 `src/ui/`（第 7 章），此处只描述组合与行为。

### 5.1 主机列表（hosts）

```
┌─────────────────────────────────
│  主机                      [+]
│  [ 搜索名称 / 地址 / 用户 / 分组… ]
│  (全部 16) (SSH) (S3) (WebDAV) (RDP) →
│  ───────────────────────────────
│  ▾  生产环境                    5
│    [SSH] ★ prod-web-01
│          root@10.0.0.8:22 · 私钥
│          昨天 22:41
│    [SSH] staging-db
│          deploy@stg.example.com:22 · 密码
│          3 天前
│    [S3]  OSS            桌面端专用
│          https://oss-cn-…
│  ▾  公司                        8
│      （组内主机同构，略）
│  ▸  OSS                         1
│  ▸  hyper-v                     2
│  ───────────────────────────────
│    （空态）
│    还没有主机
│    点右上角 + 添加第一台服务器
└─────────────────────────────────
```

- **分类来源**：`host_groups`（name / sort_order）与 `hosts.group_id`，与桌面端同一张表；
  跨组顺序 = 分组 sort_order，组内顺序 = 收藏置顶 → 最近连接倒序 → `hosts.sort_order` → 名称。
- **组头**：折叠箭头 + 文件夹图标 + 分组名 + 组内当前可见主机数，整行 ≥44pt 点按开合。
  搜索时强制全部展开（清空搜索后恢复用户自己的开合状态）；新建主机后自动展开目标分组。
- **组头吸顶**（2026-11-28）：组内滚动时组头固定在列表顶端（搜索框与筛选片之下），
  有行内容从下方滚过时底边显示 1px `border` 分隔线；滑到下一组时上一组组头随组滚出，
  下一组组头接管吸顶位置，折叠点按在吸顶态同样生效。手机与平板侧栏同一行为
  （`SliverMainAxisGroup` + pinned `SliverPersistentHeader`，双端自绘、非平台原生控件）。
- **默认展开**（2026-11-28 定案）：手机内容区空间充足，首屏直接看到主机；
  桌面端侧栏因空间受限默认收起，是形态差异，不是交互分叉。
- **筛选片**：`全部`（计数 = 当前搜索命中的主机数，不受协议筛选影响，与桌面端一致）
  + 数据里真实出现过的 `HostKind`，按 `HostKind.all` 顺序、横向滚动；
  选中某协议后只留该协议，第一层仍是分组；选中的协议消失（删/改主机）自动回「全部」。
- **搜索**：名称 / 地址 / 用户名 / 分组名 / 标签，不区分大小写；支持 `tag:x`、`tag：x`、
  `#x` 显式按标签过滤。搜索或协议筛选时隐藏空分组；未筛选时空分组保留（与桌面端一致）。
- **行**：协议徽标（SSH / SFTP / S3 / DAV / RDP…）+ 名称（主）+
  `user@host:port · 认证方式`（次；S3 / WebDAV / 串口 / EasyTier 按桌面端口径
  直接显示端点 URL / 设备路径 / 网络名）+ 最近连接时间（弱）；非 ssh/sftp 主机加
  「桌面端专用」徽标，点按不连接。点按 ssh/sftp → 连接并 push 终端页；
  长按 → 菜单（连接 / 仅 SFTP / 收藏 / 编辑 / 复制 / 删除），iOS 滑动尾随「编辑」「删除」。
- 空态、搜索无结果态分别给文案与动作；[+] → push 主机编辑器。
- 平板侧栏复用同一个 `HostBrowser`（dense 形态）：同一分组头、筛选片、协议徽标与长按菜单，
  仅内缩/信息密度随形态调整。

> **收藏存储口径（2026-11-27）**：桌面端无主机级星标列（`hosts.favorites` 是 SFTP
> 收藏夹的远端目录 JSON，不可挪用）。主机收藏为 App 侧元数据，存 settings 键
> `app.starred_hosts`（host id 的 JSON 数组，沿用 `app.prompt_hosts` 口径）：随备份
> 往返、桌面端原样保留未知键。收藏**在所属分组内**置顶，其余按最近连接倒序。

> **分组管理口径（2026-11-28）**：本轮 P0 只做既有 `host_groups` 的展示、折叠与协议筛选；
> 新建/改名/删除/拖拽排序仍为 P1。App 内新建主机沿用默认分组（id=1，与桌面端
> `ensure_default_group()` 同语义）；桌面端导入的分组与组内 sort_order 原样保留。

### 5.2 主机编辑器（host-edit）

```
┌─────────────────────────────────
│  ‹ 返回        新建主机    [保存]
│  ───────────────────────────────
│  名称（可选）
│  [ prod-web-01                ]
│  地址 *
│  [ 10.0.0.8                   ]
│  端口            用户名 *
│  [ 22    ]       [ root       ]
│  ───────────────────────────────
│  认证方式
│  ( 密码 | 私钥 | 每次询问 )     ← SegmentedControl
│
│  ▸ 密码分支：
│    密码
│    [ ••••••••••        ] [显示]
│    [x] 保存密码
│
│  ▸ 私钥分支：
│    私钥
│    [ id_ed25519 · ED25519  ▾ ]  ← Select（已导入密钥）
│    [ 导入私钥… ]                ← Picker.pickFiles
│    口令（若私钥加密）
│    [ ••••••••••        ]
│    [x] 记住口令
│  ───────────────────────────────
│  [ 删除此主机 ]（编辑态，danger）
└─────────────────────────────────
```

- 校验：地址非空；端口 1–65535；用户名非空。错误内联在字段下（Field 的 error 态）。
- 「每次询问」= 不保存任何凭据，连接时现场输入（认证卡片，见 5.3）。
- 导入私钥：Picker 选文件 → 读文本 → `Credentials.importKey` 校验解析；失败给明确原因
  （格式不支持 / 已加密需口令）。导入成功后自动选中（PEM 内容随主机行保存，桌面端语义）。
- 保存即写 SQLite `hosts` 行（含凭据字段，6.3），Toast「已保存」。
- 删除：AlertDialog 确认，文案注明「同时删除保存的密码/口令」；`trusted_hosts` 记录**保留**
  （安全考虑：不因删主机而遗忘密钥警告）；保险箱 `credentials` 条目不受影响（无外键）。

### 5.3 连接与认证（终端页内的状态流）

终端页是一个状态机容器，连接过程**不阻塞页面**，各状态在终端区域内联呈现：

```
connecting ──→ hostkey(unknown) ──→ 信任 ──→ auth ──→ ready
     │              │ changed → 红色警告（默认拒绝）
     │              └ 拒绝 → failed
     ├─→ hostkey(trusted) 静默通过
     └─→ auth：
          ├ profile 有保存凭据 → 自动尝试（密码或私钥）
          ├ 无凭据 / 自动失败 → 内联认证卡片
          └ 全部失败 → failed（原因 + 重试）
```

**认证卡片**（终端区域内居中卡片，非全屏弹窗）：

```
┌─────────────────────────────────
│  root@10.0.0.8
│  服务器要求认证
│  ┌───────────────────────────┐
│  │ 密码                      │
│  │ [ ••••••••••••     ]      │
│  │ [x] 保存密码              │
│  │        [ 连接 ]           │
│  └───────────────────────────┘
│  上次失败：密码错误（仅失败后显示）
└─────────────────────────────────
```

- 私钥口令：同上单框卡片。

> **认证方式收敛决策（2026-11-27）**：与桌面端 winssh-pro 对齐，V1 仅密码 / 私钥
> 两种认证。keyboard-interactive（服务器驱动问答，OTP/2FA）移出 V1 范围——
> 仅 k-i 的服务器在 none 探路阶段明确失败（Failed，原因注明不支持）；引擎/UI 的
> k-i 实现已随之移除（桥接 respondInteractive / Interactive 事件 / 问答卡片均撤除）。
- 认证成功后卡片消失，`openShell` → 终端就绪，Haptics.notification("success")（轻）。

**主机密钥确认**（Dialog，role=alertdialog）：

```
┌─────────────────────────────────
│  首次连接此服务器
│  10.0.0.8:22 的主机密钥尚未记录。
│  请与你已知的指纹核对后再信任。
│
│  ED25519
│  SHA256:xK9…（等宽字体，可复制）
│
│  [ 取消 ]        [ 信任并继续 ]
└─────────────────────────────────
```

**密钥变更**（高危，红色 destructive 主题）：标题「主机密钥已变更！」，正文警示
可能中间人攻击，默认按钮「取消」；「仍然连接」为次级危险按钮，点按后更新记录。

### 5.4 终端页（session）—— 核心屏幕

```
┌─────────────────────────────────
│  ‹  prod-web-01        [⌨] [⋯]
│     root@10.0.0.8 · 已连接
│  ───────────────────────────────
│  Last login: Tue Nov 25 …
│  root@prod-web-01:~# systemctl
│  status nginx
│  ● nginx.service - …
│     Active: active (running)…
│  root@prod-web-01:~# ▊
│
│  （终端 surface：默认恒深，可选配色，见 7.4）
│
│  ───────────────────────────────
│  [Esc][Tab][Ctrl][Alt] [←][↓][↑][→]
│  [ | ][ ~ ][ - ][ / ][ 粘贴 ]  [⌄]   ← 键盘扩展栏
│  ───────────────────────────────
│  （系统软键盘）
└─────────────────────────────────
```

**头部**：标题 = 主机名（`onTitleChange` 更新副标题）；状态点（绿=就绪 / 灰=断开 /
黄=连接中）；[⌨] 聚焦终端唤起键盘（终端组件聚焦）；[⋯] 菜单：
打开 SFTP、断开 / 重连、复制全部输出、字号、终端配色、会话信息。
「终端配色」弹层与设置页共用（7.4）：首档「跟随全局」，点选即生效并写回
`hosts.terminal_scheme`（桌面端会话面板同语义：先本会话生效再落库）。

**键盘扩展栏**（移动端核心体验，详见附录 A）：
- 位置：软键盘正上方。iOS 用 `InputAccessoryView`（系统级随键盘移动）；
  Android/其余用 `keyboardFrame()` 响应式定位。键盘收起时扩展栏贴底或隐藏（设置项，V1 隐藏）。
- 按键：Esc、Tab、Ctrl、Alt、←↓↑→、`|` `~` `-` `/`、粘贴、收起键盘。横向可滚动容纳更多符号（P1）。
- **Ctrl/Alt 粘滞**：点按进入「待组合」高亮态，下一个字符合成控制序列后自动复位；
  再点一次取消。Ctrl+C → ETX，Ctrl+D → EOT，Alt+x → ESC 前缀。
- 方向键长按连发；所有按键 Haptics.selection()。
- 扩展栏本身不抢终端焦点：点按键后键盘保持打开。

**生命周期与网络**：
- `lifecycle()` → background：不做假保活；连接交给系统（iOS 会冻结 socket）。
- 回前台（active）：立即探活（keepalive 探针）；死链 → 顶部横幅「连接已断开」+ [重连]。
- `network()` 离线：横幅「网络不可用」，恢复在线后自动探活。
- 重连 = 新连接沿用会话 id 与配置，重走状态机；成功后 Toast「已重连」，
  旧输出保留在屏（引擎 backlog 不清空）。
- 断线期间键入：忽略并轻提示（不缓存 keystroke，避免重连后误执行）。

**复制/粘贴**：菜单「复制全部输出」→ 终端组件全文 → Clipboard；
扩展栏「粘贴」→ `Clipboard.readText()` → `session.write`（bracketed paste 由
Terminal 组件处理）。终端内文本选择取决于组件能力，M0 验证（风险 R2）。

### 5.5 SFTP 文件浏览器（sftp）

```
┌─────────────────────────────────
│  ‹ prod-web-01   [⇅传输②] [⋯]
│  / home / deploy / app ▸        ← 面包屑（横向滚动）
│  ───────────────────────────────
│  📁 ..（返回上级，首行固定）
│  📁 releases            11-20
│  📁 shared              10-02
│  📄 current → releases/42  链接
│  📄 .env            2.1 KB 11-25
│  📄 deploy.log      84 MB  今天
│  ───────────────────────────────
│  （加载中：Skeleton 行 ×8）
│  （空目录：空态文案）
│  （失败：错误 + [重试]）
│                          [ + ]  ← 悬浮：上传文件/新建目录
└─────────────────────────────────
```

- 行：类型图标（Cupertino：folder / doc / link）+ 名称（主）+ 大小·修改时间（次）；
  目录不显示大小；符号链接显示 `→ 目标`（P1）。
- 点按目录 → **原地进入**（不 push 新页）：面包屑更新，列表替换，页内维护路径历史；
  系统返回键/手势 = 回上级目录（`NavPage.onBackPress` / BackHandler 拦截），
  到根目录再返回才弹出页面。
- 点按文件 → 详情 Sheet（见下）；P1 多选模式：工具栏「选择」→ 勾选 → 批量下载/删除。
- 长按 → 上下文菜单：下载、重命名、删除、详情、复制路径。
- 下拉刷新（List.onRefresh）；排序与隐藏文件在 [⋯] 菜单（P1）。
- [+]/上传：`Picker.pickFiles`（multiple，不限单文件大小）→ 逐文件
  `Transfers.uploadStage/Chunk/Commit` → Toast「已加入传输」；
  上传完成时目标目录为当前目录 → 自动刷新列表。
- 新建目录：Dialog + Input，校验非空、不含 `/`、不与现有条目重名。
- 重命名：Dialog + Input（预填原名，选中主干名）。
- 删除：AlertDialog；目录递归删除时文案「将删除目录及其全部内容，无法恢复」，
  确认按钮 destructive。
- 详情 Sheet：全路径（可复制）、大小、权限（`rwxr-xr-x` + 八进制）、属主 uid/gid、
  修改时间、链接目标；底部动作：下载 / 重命名 / 删除。
- 传输角标：工具栏 [⇅] 上显示进行中数量；点按 push 传输页。

### 5.6 传输页（transfers）

```
┌─────────────────────────────────
│  ‹ 返回          传输    [清空]
│  ───────────────────────────────
│  ↓ deploy.log        prod-web-01
│    ████████░░░░  62%  52/84 MB
│    6.2 MB/s · 剩余 5s      [取消]
│  ───────────────────────────────
│  ↑ backup.tar.gz     staging-db
│    排队中…                 [取消]
│  ───────────────────────────────
│  ✓ config.yml      prod-web-01
│    已完成 · 2.1 KB   [分享][删除]
│  ───────────────────────────────
│  ✗ big.iso         prod-web-01
│    失败：连接中断       [重试]
└─────────────────────────────────
```

- 并发：同一连接最多 2 个并行传输，其余排队（设计常量，可调）。
- 进度行：方向图标、文件名、主机、Progress 条、百分比、已传/总量、速度、剩余时间。
- 完成（下载）：[分享] → `Share.show({files:[localPath]})`；[删除] → 只删传输记录，不删本地文件（文件删除在存储页 §5.8）。
- 失败：原因文案 + [重试]（重新入队）。
- App 在后台时完成 → 系统通知（P1，`Notifications`，需用户授权）。
- 历史仅存元数据（KV），文件本体在 `dataDir/downloads/`；「清空」只清记录不删文件。

### 5.7 会话页（sessions）

```
┌─────────────────────────────────
│  会话
│  ───────────────────────────────
│  ● prod-web-01   root · 12 分钟
│    已连接                  [断开]
│  ● staging-db    deploy · 3 分钟
│    已连接                  [断开]
│  ○ old-server   已断开 · 昨天
│    [重连]
│  ───────────────────────────────
│  （空态）没有进行中的会话
│  去「主机」tab 连接一台服务器
└─────────────────────────────────
```

- 活跃会话置顶（状态点实时），断开的会话保留条目供重连/查看 backlog，
  显式「关闭」移除条目并 dispose 引擎会话。
- P1：最近连接历史（来自 KV 元数据，点按 = 新建会话）。

### 5.8 设置页（settings）

分组列表（ui 层自绘的统一分组样式，iOS/Android 同一观感，非平台原生分组控件）：

- **外观**：跟随系统 / 浅色 / 深色（SegmentedControl 或 Select）；
  **视觉风格**：经典 / 液态玻璃（Select，默认经典，即时生效，见 7.7）
- **终端**：字号（Slider 10–20，实时预览一行样例）、配色方案（→ 可搜索弹层，
  首档「默认（VS Code 深色）」，深色/浅色分组，点选即生效，落 `terminal.scheme`，见 7.4）、
  回滚行数（Select）、响铃触感（Switch）
- **连接**：保活间隔（Select：关/15/30/60s）
- **安全**：已知主机（→ 列表页：host:port、类型、指纹、信任时间；滑动删除）；
  私钥（→ 列表页：名称、类型、指纹；重命名/删除）
- **备份与同步**：导出备份（可选密码加密 → 分享面板）、导入备份（Picker → 预览摘要 →
  确认整库恢复）；WebDAV / S3 自动备份（P1，与桌面端同配置字段）
- **存储**：已下载文件（→ 列表：名称、大小、时间、来源主机；分享/删除；总占用）
- **关于**：版本（`appInfo()`）、开源许可、反馈（openUrl）

### 5.9 全局反馈规范

| 事件 | 反馈 |
|---|---|
| 保存/复制/加入传输等即时动作 | Toast（短，不打断） |
| 连接成功 / 断线 / 传输完成 | 会话页内状态变化 + 轻触感；后台传输完成 → 通知（P1） |
| 删除、密钥变更、断开进行中传输 | AlertDialog（destructive 明确） |
| 表单校验 | 字段内联错误，不用 Toast |
| 网络离线 | 相关页面顶部横幅，恢复自动消失 |
| 加载中 | 首屏 Skeleton；刷新保留旧内容 + 刷新指示；按钮 loading 态 |

---

## 6. 数据与存储设计

> **第一原则：数据格式与桌面端 `winssh-pro` 完全一致**（已确认的产品约束，为备份与同步互通）。
> 桌面端数据层是 SQLite（SeaORM/sqlx，`winssh-db` crate，库文件 `winssh-pro/winssh-pro.db`），
> 备份是 `.wspbak` 容器包裹 SQLite 快照（`winssh-backup` crate）。
> App **用 sqlite3 镜像同一 schema、用 pointycastle 重实现同一 `.wspbak` 容器字节**（见 6.5），
> 不另造 JSON/KV 存储格式，也不复用桌面 Rust 代码（兼容靠格式契约，Dart 优先硬规则）。

### 6.1 存储分层

| 层 | 介质 | 内容 | 约束 |
|---|---|---|---|
| 主存储 | SQLite `dataDir/winssh-pro.db`（sqlite3 镜像 DDL） | 主机、分组、凭据、信任记录、设置 | **与桌面端同一 schema 与迁移**；引擎 isolate 独占读写 |
| UI 本地态 | Flutter KV（shared_preferences） | 表单草稿、列表展开态等瞬态 | 不进备份，不存业务数据与秘密 |
| 下载文件 | `dataDir/downloads/<hostId>/<remotePath>` | 文件本体 | 设置页可清理 |
| 上传暂存 | `dataDir/staging/<stageId>` | 分块暂存 | commit/abort 后即删 |
| 会话输出 | 引擎内存环形缓冲 256KB/会话 | 最近终端输出 | 不持久化（V1） |

### 6.2 Schema 对齐（以桌面端为准）

桌面端共 13 张表（`SCHEMA` + `MIGRATIONS`，`CREATE TABLE IF NOT EXISTS` 幂等建表）。
V1 App 读写其中 5 张，**其余表原样保留、不删不改**，备份往返不丢数据：

| 表 | V1 App 行为 |
|---|---|
| `host_groups` | 读 + 默认分组；分组管理 P1 |
| `hosts` | 完整 CRUD；仅 `kind=ssh/sftp` 可打开连接，其余 kind 只读兼容（2.3） |
| `credentials` | 保险箱：私钥导入/管理（与 hosts 无外键，桌面端语义） |
| `trusted_hosts` | TOFU 记录（6.4） |
| `settings` | 键值设置（沿用桌面端键名） |
| `snippets` / `command_history` / `ai_*` / `clash_subscriptions` | 不读不写，原样保留 |

`hosts` 关键列（与桌面端逐字一致，括号为默认值）：

```
id TEXT PK · group_id INTEGER FK→host_groups · name · user · hostname · port(22)
platform('') · sort_order(0) · kind('ssh') · auth_method('password')
password('') · key_content('') · key_passphrase('') · jump_host_id(NULL)
monitor_interval_secs(3) · status_interval_secs(8)
forwards('') · tags('') · proxy('') · vnc/rdp/serial/easytier/s3/ftp/webdav_settings('')
shell_integration(0) · favorites('') · sftp_settings('') · terminal_scheme('')
```

- **枚举字符串口径**：`kind` = ssh/sftp/ftp/s3/webdav/vnc/rdp/telnet/serial/easytier；
  `auth_method` = password/key/agent（读回按小写匹配，容忍历史写法——沿用桌面端解析函数）。
- **「每次询问」是 App 侧扩展，不新增枚举值**：`auth_method` 仍为 password/key、
  凭据字段留空，另在 settings 记 `app.prompt_hosts`（host id 的 JSON 数组）。
  桌面端读到的就是「没存凭据」，行为兼容。
- **JSON 列**（tags/forwards/proxy/各 `*_settings`/favorites）：空串 = 出厂档；
  App 不解析的列**原样透传，绝不置空覆盖**。
- **凭据随主机存行内**（桌面端语义：存内容不存路径/引用，配置同步到任何设备都自完备）；
  `credentials` 表是独立保险箱（kind = password/private_key/token），删凭据不牵动主机。
- 时间字符串 `YYYY-MM-DD HH:MM:SS`（credentials/trusted_hosts），与桌面端一致。

`settings` 键值（值一律字符串，结构化自编码 JSON）：沿用桌面端已有键
`terminal.font` / `terminal.scheme`（终端配色方案 id 一个词，空串 = 默认档；
主机级覆盖在 `hosts.terminal_scheme` 列，见 7.4）/ `terminal.cursor_blink` / `ui.theme` / `ui.font` /
`proxy.global` / `backup.config` 等；App 专属键一律 **`app.` 前缀**
（`app.keepalive_secs`、`app.scrollback`、`app.bell_haptics`、`app.prompt_hosts`…），
未知键原样保留。UI 侧类型镜像 DB 列（3.5 的 `HostRow` 等）；
**不复用 `winssh-domain`**（它依赖桌面 UI 框架 gpui_kit）。

### 6.3 凭据存储与保护（格式一致性优先的取舍）

桌面端当前将凭据以明文列存库（源码注释明确：生产应迁系统钥匙串/加密存储）。
App **同库同列**，不把凭据单独搬进钥匙串——否则备份缺凭据，同步恢复的主机连不上，
违背格式一致的产品约束。补偿性保护（App 侧）：

| 平台 | 措施 |
|---|---|
| iOS | App 沙箱 + Data Protection（CompleteUntilFirstUserAuthentication）；DB 目录排除 iCloud/iTunes 备份 |
| Android | 应用私有目录（无需存储权限）；`allowBackup=false` 排除系统备份；磁盘加密由系统提供 |
| 双端 | 日志/崩溃报告永不出现秘密；密码框默认掩码；导出备份建议加密（6.5） |

桌面端未来迁移加密存储时，**两端同步升级格式**（`.wspbak` 版本位已预留），App 不单方面先行。
生物识别应用锁 V2。

### 6.4 信任主机（`trusted_hosts` 表）

- 匹配键 `hostname:port` 联合唯一（与桌面端一致；不做别名合并）。
- 首次连接（无记录）：TOFU 确认后写行（`key_type`、`fingerprint` SHA256:…、`created_at`）。
- 密钥变更：默认拒绝、红色警告；用户显式选择才更新记录；每次成功连接刷新 `last_seen`。
- 设置页可删单条（删后下次连接重新 TOFU）。记录随备份与桌面端共享。

### 6.5 备份与同步（`.wspbak`，与桌面端同格式）

容器格式（与桌面端 `winssh-backup` 字节级一致）：

```
偏移  长度  内容
0     6    魔数 "WSPBAK"
6     1    版本 = 1
7     1    标志：0 = 明文裸备份 / 1 = AES-256-GCM
8     …    明文：SQLite 快照本体
           加密：salt(16) + nonce(12) + 密文（含 16B GCM tag）
           密钥派生：PBKDF2-SHA256，100,000 轮，32B 密钥
```

- **Dart 重实现（格式事实来源 = 桌面 `winssh-backup/src/lib.rs`）**：pointycastle 重实现
  `encrypt_backup` / `decrypt_backup` 的字节逻辑——PBKDF2-HMAC-SHA256（100,000 轮，32B 密钥）
  + AES-256-GCM（salt16 / nonce12 / tag16），密码 trim、空密码走裸备份；解密兼容裸 SQLite
  （`SQLite format 3\0` 魔数）。与桌面端逐字节互解（CI 互操作夹具，§11）；桌面 crate 演进时
  对照同步（R3）。不复用 Rust 代码、不引加密原生依赖。
- 快照：`VACUUM INTO` 一致性只读快照（兜底 `wal_checkpoint(TRUNCATE)` 后读文件），与桌面端同。
- 文件名 `winssh_backup_YYYYMMDD_HHMMSS.wspbak`；导入兼容裸 SQLite 文件（桌面端同款兼容）。
- **V1（P0）手动备份**：导出 → 系统分享面板；导入 → Picker → `Backup.inspect` 预览
  （主机数/是否加密）→ AlertDialog 确认 → **整库恢复**（旧库加时间戳后缀保留，桌面端同语义）。
- **P1 自动同步**：WebDAV / S3 定时备份，复用桌面端 `BackupConfig`（settings 键 `backup.config`，
  协议/频率/保留份数/加密开关同字段）；App 不做后台常驻，回前台/到期触发。
- 冲突策略：V1 整库覆盖（用户确认），不做字段级合并；增量同步与多设备合并 V2。
- 前向兼容：未知表/列/设置键原样保留；备份 schema 新于 App 支持 → 拒绝导入并提示升级，
  不做破坏性写入。

---

## 7. 视觉设计系统

> 工程要求：**先建 ui 层再写页面**；
> token 先于字面值；图标经 `AppIcons` → Cupertino 映射（禁止字符/emoji 当图标）。
> **「平台习惯优先」的通行惯例被产品硬规则覆盖**：本产品要求双端一致（7.0），
> 凡平台观感分叉的系统控件一律 ui 层自绘统一件。

### 7.0 跨平台一致性（硬规则，全文见 CLAUDE.md）

1. iOS 与 Android **同一套 token、同一套 ui 组件、同一布局/导航/手势/动效**，
   不做 Material 3 / iOS 双轨设计。iPad 与 Android 平板同理。
2. 手机 vs 平板**只是形态差异**：紧凑单栏（FloatingDock）vs 常规双栏（统一侧栏），
   组件与 token 完全同源。
3. 落地手段：
   - 系统控件两端不一致的（TabBar / SegmentedControl / Switch / Select 弹层 /
     分组列表 / SplitView 行为）→ 统一用 `liquid_glass_widgets` 玻璃基件（双端同源
     Impeller 渲染），ui 层包裹对齐行为/焦点/无障碍；纯内容件自绘 solid。
   - UI 字体 = 系统字体（iOS SF Pro / Android Roboto，CJK 系统回退）——唯一接受的
     字体级平台差异（2026-11-28 定案）；终端 = 内嵌 JetBrains Mono（OFL）。
   - 图标统一 Cupertino 图标字体（随 Flutter SDK 内嵌，双端同源渲染），
     经 `ui/icon.dart` 单点映射。
4. 允许的差异 = App 无法干预的 OS 层（状态栏、系统软键盘、系统分享面板、
   权限弹窗，设计稿注明「OS 层」）+ 系统字体字形。
5. 验收含双端对照走查（11.1）。

### 7.1 视觉语言（双视觉体系，2026-11-28 修订）

**两套视觉体系，同一布局 / 导航 / 手势 / 动效语义**（参考
[FlClash](https://github.com/Vialibrex/FlClash) 的 Material 默认 + 可选 liquid glass
先例：其 `LiquidGlassMode.none / standard / ultra` 三档设置）：

- **体系 A「经典」（默认）**：FlClash 风格 **Material 3**。M3 色彩系统（tonal surface
  层级 + container 容器色）、全实色面、大圆角卡片（16）、stadium 全圆角按钮、
  tonal 胶囊选中指示器。主色为中性 M3 蓝（light `#0061A4` / dark `#9ECAFF`），
  **不注入品牌色与自定义字形**；双端同一 ui 层自绘渲染（不做平台原生 Material /
  Cupertino 分叉，7.0 硬规则不变）。
- **体系 B「液态玻璃」（可选）**：`liquid_glass_widgets` 库默认观感**原样保留**
  （`const GlassThemeData()` = ios27 默认光学）：iOS 系统色（systemBlue /
  systemGroupedBackground / label / separator）、Cupertino 图标、系统字体。

两体系共同约束：品牌基因（深空海军蓝 + 电光青蓝紫渐变 + 陶瓷白，来自共用 logo，7.6）
只出现在品牌资产位（logo / 启动图 / 关于页）；UI 系统字体；图标经 `AppIcons` →
Cupertino 单点映射；绿色专用于「已连接/成功」状态语义；终端面默认恒深、可选配色（7.4）。
安静、精确、密度适中——工具感，不表演。体系切换与架构见 7.7；token 见 7.2；
组件映射见 7.5。

**体系 B 材质语言：Liquid Glass。** Glass 组件不注入自定义 color/shape/textStyle
覆盖（accent = Cupertino 系统蓝，开关 ON = 系统绿），遵循「玻璃是托盘，不是包装」
（glass is a platter, not a wrapper）：

- **玻璃 platter（折射玻璃）**仅用于导航与悬浮 chrome：页头 `GlassAppBar`、底部
  `GlassTabBar.bottom`、对话框 `GlassDialog`、弹层 `GlassModalSheet`、锚定菜单
  `showGlassContextMenu`、短反馈 `GlassToast`、悬浮 `GlassIconButton`。Impeller
  多通着色器（色散 / 折射 / 高光），web 回退单通 standard 档，双端同一形态。
- **实色内容面（`GlassSurfaceStyle.solid`）**用于一切可读内容：卡片
  `GlassContainer.card`、分组 `GlassGroupedSection`、列表行 `GlassListTile`、输入井
  `GlassTextField`、选择井 `GlassPicker`、按钮、徽章。实色面内的开关 / 分段 / 滑块
  （`GlassSwitch` / `GlassSegmentedControl` / `GlassSlider`）玻璃为**瞬态**（仅拨动时），
  符合原生 iOS Settings 形态，零常驻着色器开销。
- **绝不**在折射玻璃内嵌套折射玻璃（双重折射失真 + GPU fill-rate 浪费）；实色面内
  控件经 `InheritedGlassSurfaceStyle` 自动继承 solid。
- 终端面实色（默认恒深；挑定配色方案后随方案底色，7.4），不参与玻璃材质；KeyBar 恒深。
- 初始化：`LiquidGlassWidgets.initialize()` 预热着色器避免首帧白闪；
  `LiquidGlassWidgets.wrap` 在 `WinSshApp.build` 内提供 `GlassTheme` 与明暗桥接
  （`brightnessResolver = Theme.maybeBrightnessOf`），玻璃明暗跟随 App 主题而非仅 OS。
- ui 层各包裹件（`AppButton` / `AppTextField` / `AppPage` …）保持公有 API 不变，
  内核按体系分支（7.7），页面零改动即继承所选体系观感。

### 7.2 主题 token（落地为 Flutter ThemeData / ThemeExtension）

**体系 B「液态玻璃」token（iOS 系统色，现状保留）**：

| Token | Light | Dark | 用途 |
|---|---|---|---|
| background | `#F2F2F7` | `#000000` | App 底色（systemGroupedBackground） |
| foreground | `#000000` | `#FFFFFF` | 主文本（label） |
| card | `#FFFFFF` | `#1C1C1E` | 卡片/分组面（secondarySystemGroupedBackground） |
| popover | `#FFFFFF` | `#2C2C2E` | 弹层/菜单 |
| primary | `#007AFF` | `#0A84FF` | 主按钮/选中（systemBlue） |
| primary-foreground | `#FFFFFF` | `#FFFFFF` | 主按钮文本 |
| secondary | `#E5E5EA` | `#2C2C2E` | 次按钮（systemGray5） |
| muted | `#F2F2F7` | `#1C1C1E` | 弱面（systemGray6） |
| muted-foreground | `#3C3C4399` | `#EBEBF599` | 次级文本（secondaryLabel） |
| accent | `#007AFF1A` | `#0A84FF26` | hover/高亮行（systemBlue 浅染） |
| destructive | `#FF3B30` | `#FF453A` | 危险/错误（systemRed） |
| border | `#3C3C4349` | `#54545899` | 分隔线（separator） |
| input | `#3C3C4349` | `#54545899` | 输入框边 |
| ring | `#007AFF` | `#0A84FF` | 焦点环 |
| **success**（自定义） | `#34C759` | `#30D158` | 已连接/完成（systemGreen） |
| **warning**（自定义） | `#FF9500` | `#FF9F0A` | 连接中/排队（systemOrange） |
| **terminal-bg**（自定义） | `#000000` | `#000000` | 终端面默认底色（恒深纯黑；挑定方案后随方案，见 7.4） |
| **terminal-fg**（自定义） | `#E5E5E5` | `#E5E5E5` | 终端默认前景 |
| radius | `8px` | 同 | 圆角（桌面端 6px，移动端触控放宽一档） |
| font-sans | 系统字体（SF Pro / Roboto，CJK 系统回退） | 同 | UI 原生默认；唯一字体级平台差异 |
| font-mono | JetBrains Mono（内嵌，CJK 系统回退） | 同 | 终端与等宽数据 |

**体系 A「经典」token（默认，M3 色彩系统；字段名与玻璃体系完全相同，页面经 token 自动继承）**：

| Token | Light | Dark | 用途（M3 角色） |
|---|---|---|---|
| background | `#F8F9FF` | `#111318` | App 底色（surface） |
| foreground | `#191C20` | `#E1E2E9` | 主文本（onSurface） |
| card | `#FFFFFF` | `#1D2024` | 卡片/分组面（surfaceContainerLowest / surfaceContainer） |
| popover | `#E6E8EE` | `#272A2F` | 弹层/菜单（surfaceContainerHigh） |
| primary | `#0061A4` | `#9ECAFF` | 主按钮/选中（M3 蓝，非品牌色） |
| primary-foreground | `#FFFFFF` | `#003258` | 主按钮文本（onPrimary） |
| secondary | `#D7E3F7` | `#3B4858` | tonal 次按钮/选中面（secondaryContainer） |
| muted | `#E1E2E9` | `#32353A` | 弱面/搜索井（surfaceContainerHighest） |
| muted-foreground | `#43474E` | `#C3C7CF` | 次级文本（onSurfaceVariant） |
| accent | `#D7E3F7` | `#3B4858` | 选中行 tonal 底（= secondaryContainer） |
| destructive | `#BA1A1A` | `#FFB4AB` | 危险/错误（error） |
| destructive-foreground | `#FFFFFF` | `#690005` | 危险按钮文本（onError） |
| border | `#C3C7CF` | `#43474E` | 分隔线（outlineVariant） |
| input | `#73777F` | `#8D9199` | 输入框边（outline） |
| ring | `#0061A4` | `#9ECAFF` | 焦点环（primary） |
| success | `#386A20` | `#9DD67D` | 已连接/完成（M3 绿） |
| warning | `#8B5000` | `#FFB870` | 连接中/排队（M3 琥珀） |
| terminal-bg / terminal-fg | `#000000` / `#E5E5E5` | 同 | 终端面默认恒深（7.4），两体系同值 |

**新增 container / surface 层级 token**（两体系都定义；经典体系取 M3 值，玻璃体系取现有值映射，见 7.7）：

| Token | 经典 Light | 经典 Dark | 用途 |
|---|---|---|---|
| primary-container | `#D1E4FF` | `#00497D` | 主色容器（FAB / 强调面） |
| on-primary-container | `#001D36` | `#D1E4FF` | 主色容器上的文本/图标 |
| secondary-container | `#D7E3F7` | `#3B4858` | 侧栏 rail 指示器 / 选中分段 |
| on-secondary-container | `#101C2B` | `#D7E3F7` | 指示器上的图标 |
| surface-container-low | `#F2F3FA` | `#191C20` | 底部弹层（sheet）面 |
| surface-container | `#ECEDF4` | `#1D2024` | M3 通用 tonal 层级面 |
| surface-container-high | `#E6E8EE` | `#272A2F` | 悬浮 dock 面 / 菜单 / 对话框面 |
| surface-container-highest | `#E1E2E9` | `#32353A` | dock tonal 胶囊 / 输入井 / 搜索井 |
| success-container | `#B7F397` | `#205107` | 状态徽章底 |
| on-success-container | `#042100` | `#B7F397` | 状态徽章文本 |
| warning-container | `#FFDCBE` | `#6A3C00` | 警示徽章底 |
| on-warning-container | `#2D1600` | `#FFDCBE` | 警示徽章文本 |
| destructive-container | `#FFDAD6` | `#93000A` | 错误徽章底 |
| on-destructive-container | `#410002` | `#FFDAD6` | 错误徽章文本 |
| inverse-surface | `#2E3035` | `#E1E2E9` | snackbar 面 |
| inverse-on-surface | `#F0F0F7` | `#2E3035` | snackbar 文本 |

- 全部颜色只允许出现在 token 定义里；页面一律引用主题 token（ThemeExtension），不写字面值。
- 深浅两套完整定义，默认跟随系统外观；设置页可强制。明暗与视觉体系正交（2×2，见 7.7）。
- 圆角 token 扩展：`AppRadius` 新增 `xl = 20` / `xxl = 28`。经典体系：卡片/分组 16（lg）、
  按钮/搜索井/dock 全圆角（full）、对话框/弹层 28（xxl）、FAB 16（lg）、输入框 8（md）、
  筛选片 8（md）。玻璃体系圆角不变。

### 7.3 字号 / 密度 / 图标 / 动效

| 项 | 规范 |
|---|---|
| 字号阶 | 11（caption）/ 13（secondary）/ 15（body）/ 17（title）/ 22（large title） |
| 终端字号 | 默认 13pt，行高 18pt，设置 10–20pt |
| 触控目标 | ≥44pt；列表行高 56–64pt（手机）/ 48–56pt（平板） |
| 间距阶 | 4 / 8 / 12 / 16 / 24 / 32 |
| 图标 | Cupertino 图标字体，16 / 20 / 24 三档，`ui/Icon` 单点映射统一着色 |
| 动效 | 导航/弹层用玻璃库原生弹簧（GlassModalSheet / GlassDialog / GlassMenu morph）；列表增删 150–200ms；状态点颜色渐变 200ms；dock 胶囊为 GlassTabBar 原生 jelly 物理（行进拉伸 + 落地挤压）+ lifted lens 光学；tab 内容切换 200ms（easeOutCubic，内容随方向淡入 + 3% 宽度平移）；进度条 GlassProgressIndicator；`reduceMotion` 时全部直切 |

> 动效按体系分支：上表为玻璃体系。**经典体系无玻璃弹簧 / jelly / 折射**，导航/弹层/
> dock 指示器统一走 `AppMotion`（150/200ms，easeOutCubic），进度条为 M3 线性/圆形
> 指示器；`reduceMotion` 同样全部直切。

### 7.4 终端配色：默认恒深 + 可选方案（2026-11-28 修订）

**默认档（未挑方案）**：ANSI 16 色用 VS Code Dark+ 调色板，按深底设计；
终端 surface **两种外观下都用 terminal-bg（近黑）**，App 其余部分正常深浅切换，
终端页状态栏内容强制浅色。这是主流移动 SSH 客户端的通行做法，保留原「恒深色」决策。

**可选方案（移植桌面端）**：方案表与桌面端 `winssh-terminal` 同一份 ——
alacritty/alacritty-theme（Apache-2.0）174 套，vendored 于 `third_party/alacritty_themes/`，
`tool/gen_terminal_schemes.dart` 按桌面端 `build.rs` 同规则生成静态 Dart 表
（`lib/ui/terminal_schemes.g.dart`：缺档回 alacritty 默认、高亮黑=底色/选区洗色
分不开的整题剔除、深色在前浅色在后按名排序）。**落库存方案 id 一个词**，不存色表：

| 层 | 键 | 空串语义 |
|---|---|---|
| 全局（设置页「终端配色」） | `settings` 表 `terminal.scheme`（桌面端同键） | 默认档（VS Code Dark+ 恒深） |
| 主机覆盖（会话 [⋯]「终端配色」） | `hosts.terminal_scheme` 列（桌面端同列） | 跟随全局 |

取色链与桌面端 `AnsiPalette::for_host` 一致：主机挑的优先 → 全局 → 默认档。
认不出的 id 一律当空串（桌面端 decode 同语义）；旧 id `one_dark_pro` 别名指 `one_dark`。
**平台差异仅默认档**：桌面端空串 = 跟随界面主题（Dark+/Light+ 随外观切），
移动端空串恒深（上表）；具体方案 id 两端同表同义。

挑定方案后终端整面（页头 / 状态栏 / 系统导航栏 / 终端网格）跟随方案底色与前景，
界面明暗不参与 —— 挑了 Dracula 就恒是 Dracula；浅色方案（如 GitHub Light）下
状态栏内容转深。选中洗色与搜索高亮是界面提示而非程序输出，不随方案走（token 派生，
桌面端同决策）。KeyBar 仍恒深。

**选择器**（设置页与会话共用弹层）：可搜索（名字或 id），首档「跟随」
（设置页「默认（VS Code 深色）」/ 会话「跟随全局」），其余按深色/浅色分组；
行 = 底色「Aa」小样 + 名字 + 铺在底色上的 16 色小条 + 选中勾。
点选即生效（移动端弹层惯例，同字号滑杆），弹层不收起；会话里弹层上方露出的终端实时换色。

### 7.5 ui 层组件清单（自绘 / 包 Flutter 基件）

> ui 包裹件保持公有 API，内核按体系分支（7.7）：玻璃体系基于 `liquid_glass_widgets`
> （Impeller 下双端渲染同源），导航/悬浮 chrome 用折射玻璃 platter，可读内容用
> `GlassSurfaceStyle.solid` 实色面；经典体系全部自绘 solid（M3 观感，token 驱动）。
> 少数纯内容件（Badge/StatusDot/Checkbox/KeyBar/Breadcrumb/SidebarItem）两体系均自绘。

| ui 组件 | 玻璃体系实现 | 经典体系实现（默认） | 变体/状态 |
|---|---|---|---|
| Button / IconButton | GlassButton.custom / GlassIconButton（库默认样式） | 自绘 M3 filled / tonal / outlined / text（stadium 全圆角 + 状态层） | primary=filled / secondary=tonal / ghost·outline=text·outlined / danger=error；sm / md；loading / disabled |
| Input / Field | GlassTextField（solid 输入井） | 自绘 M3 outlined 输入框（8 圆角、outline 边、焦点 primary 2px） | label + 控件 + 说明 + error；secure（密码） |
| Select | GlassPicker（solid）+ GlassModalSheet | M3 bottom sheet + 单选列表（自绘） | 手机 sheet |
| SegmentedControl | GlassSegmentedControl（瞬态玻璃指示器） | 自绘 M3 segmented button（full 圆角、outline 边、选中 secondaryContainer） | 胶囊分段 + 选中滑块 |
| Switch / Checkbox | GlassSwitch；Checkbox 自绘 solid | 自绘 M3 switch（ON = primary，拇指放大）/ M3 checkbox | 玻璃 ON = 系统绿（库默认）；经典 ON = primary |
| Menu / ContextMenu | showGlassContextMenu（GlassContextMenuAction） | 自绘 M3 menu（surfaceContainerHigh、12 圆角） | 长按 / 工具栏 ⋯ |
| Dialog / Sheet | GlassDialog.show；自定义内容 GlassContainer.card(solid)；GlassModalSheet | 自绘 M3 alert dialog（28 圆角、右对齐 text 按钮）/ M3 bottom sheet（28 顶圆角 + drag handle） | alertdialog role、destructive 按钮 |
| Toast | GlassToast | 自绘 M3 snackbar（inverseSurface、8 圆角） | success / error / info |
| ListItem / Row | GlassListTile | 自绘 solid（同结构，token 换色） | 主文本 + 次文本 + 尾随件；selected / swipe |
| FilterChip | 自绘 solid | 自绘 M3 filter chip（8 圆角、outline 边、选中 secondaryContainer + 勾） | 横向滚动；玻璃 selected = accent 底 + primary 描边/文字 |
| GroupHeader | 自绘 solid | 同（token 换色） | 折叠箭头 + 文件夹 + 分组名 + 计数；整行 44pt 点按；列表内 pinned 吸顶，吸顶态底边 1px `border` |
| ProtocolTile | 自绘 solid | 同（token 换色） | 28pt 协议缩写方块（SSH / SFTP / S3 / DAV / RDP…），随主机行 |
| Surface / Card | GlassContainer.card / GlassGroupedSection（solid） | 自绘 solid 16 圆角卡片 | card token |
| Badge / StatusDot | 自绘 solid | 自绘（徽章用 container 色对） | success / warning / muted / destructive |
| Empty / Skeleton / Spinner | 自绘；Spinner = GlassProgressIndicator.circular | 自绘；Spinner = M3 CircularProgressIndicator | 空态 / 加载 |
| Progress | GlassProgressIndicator.linear | 自绘 M3 线性（4pt 轨道、full 圆角） | 传输条 |
| Icon | Cupertino IconData | 同 | `AppIcons` 名字单点映射 |
| KeyBar / KeyCap | 自绘（终端扩展栏专用，恒深色，行为自持） | 同 | 粘滞高亮态 |
| Breadcrumb | 滚动容器 + Button | 同 | 路径段 |
| SidebarItem | 自绘 solid | 自绘 M3 rail 项（tonal 胶囊选中） | regular 壳侧栏 |
| **AppPage** | GlassScaffold + GlassAppBar | 自绘 solid 页头（surface 底、无模糊） | 页头；z-order / 安全区 / 滚动边缘淡出 |
| **FloatingDock** | GlassTabBar.bottom platter（liquid_glass_widgets） | M3 悬浮导航栏 platter（同几何，见下） | FlClash 壳层 + 几何；玻璃=库默认指示器，经典=tonal 胶囊 |

**FloatingDock 壳层与几何（FlClash 移植，两体系共用）**：
- 来源：FlClash home shell（`lib/pages/home.dart`）+ 上游 prism_ui `NavigationDock`
  （chen08209/prism_ui，FlClash 子模块 pin `cae9a43`）。**几何常量原样移植**：
  barHeight 62、左右内缩 21、底缘 max(21, 安全区)、顶部阴影余量 8、bar 内 padding 4；
  <5 项居中限宽 项数×86+16（三项 = 274），≥5 项限宽 398（440−42，最宽 iPhone 行）；
  图标 28 / 标签 10 / 间隙 1。上游为事实来源，数值改动先对照 FlClash。
- 壳层 = FlClash home shell：body 满铺 Stack 底层、dock 叠放底缘；**dock 周边与底部
  安全区透明**——不预留实色色带，内容可滚到 dock 下方；resting 净空 =
  62 + 底缘留白（`NavigationDock.insetOf` 同式），经 `DockInsetScope`
  （FlClash `BottomInsetScope` 同语义）注入，tab 根页滚动 padding 读取；
  push 二级页 / 常规壳读 0，padding 不变。
- body 移除左/右/底 MediaQuery padding（FlClash `_BodyPadding`），安全区留白改由
  dock 几何与滚动净空承担；键盘弹起 dock 隐藏时净空归 0。
- 投影：iOS 式软宽投影（黑 8%×强度 blur 24 offset(0,8) + 4%×强度 blur 3 offset(0,1)，
  暗色强度 ×3），非 Material elevation；经典 platter 无描边。
- 显隐规则不变：仅三个根页显示；push 二级页隐藏（随导航栈联动）；键盘弹起隐藏；不随滚动隐藏。
- tab 内容切换（淡入 + 3% 宽度平移 200ms）、IndexedStack 保各栈状态（终端会话不中断）、
  `reduceMotion` 直切，两体系完全一致。

**FloatingDock 玻璃体系 platter**（`GlassTabBar.bottom`）：
- padding 归零、barHeight 62 后套上述同一外框几何；折射玻璃 platter（premium 多通
  着色器，web standard 回退），明暗跟随 App 主题；外包透明 Material 兜底 DefaultTextStyle。
- 指示器与选中/未选中前景色**全部交库默认**（不传 indicatorColor / selected* /
  unselected*）；原生 iOS 26/27 jelly 物理（行进拉伸 + 落地挤压）+ lifted lens 光学；
  选中态标签 blend 双挂载；点按 Haptics.selection()。

**FloatingDock 经典体系 platter**（默认，M3 悬浮导航栏，与玻璃体系同几何）：
- 实色面 `surface-container-high`（FlClash `SurfaceLevel.floating` 同映射），全圆角、
  无折射 / 模糊 / 描边；软宽投影见上。
- 选中指示器为**满格 lens**（上游 `_DockLayout` / `_Lens` 移植，自绘 `AppDockBar`）：
  `surface-container-highest`（FlClash `floating.next`），高 = bar 内高（62−8）、
  宽 = 单元格 + 重叠量（≤3 项等分：(内宽+8×(n−1))/n，三项 274 bar → 94×54），
  覆盖图标与标签；≥4 项按上游标题宽比例 / 重叠规则排布。
- lens 位移走弹簧（上游 `_travelSpring` 400ms bounce 0.15）+ jelly 行进拉伸 /
  落地挤压（`_jellySpring`）；选中前景在 lens 扫过处**逐段**着 `primary`
  （上游 `_LensTint` 同效果，ClipRect 双份内容实现），未选中 `muted-foreground`；
  `reduceMotion` 直切；点按 HapticFeedback.selectionClick()。
- 上游的按压 lift / hover 磁吸 / 拖拽甩动 / 触摸辉光未移植（静态观感与位移已同源）。

另建 **ui Gallery 调试页**（开发构建入口）：全组件 × 全变体 × 深浅色 × 双视觉体系，评审用。

### 7.6 品牌资产（与桌面端共用）

| 资产 | 来源 | 用途 |
|---|---|---|
| `assets/logo.svg` / `logo-slim.svg` | 复制自 `../winssh-pro/assets/` | 关于页/启动图/空态品牌位；slim 版用于小尺寸 |
| `assets/app-icon.png`（上游另有 .icns/.ico） | 同上 | 应用图标（iOS/Android 按平台裁切规范导出） |
| `assets/icons/`（Lucide 派生 + logo） | 同上 | 保留作上游同步资产；App 控件图标已改 Cupertino，不再加载 |

- **上游为事实来源**：品牌更新从 `../winssh-pro/assets/` 同步，不得自行改绘。
- logo 基因：深空海军蓝底 + 青→蓝→紫霓虹渐变 + 陶瓷白（仅品牌资产位，UI token 已改 iOS 系统色）。
- 应用名沿用「WinSSH Pro」；App 图标与桌面端同一图形，仅按移动平台圆角/蒙版规范导出。

### 7.7 双视觉系统架构与切换

**设置与持久化**：
- 新增设置键 `app.visual_style`，取值 `classic`（默认）/ `glass`。`app.*` 前缀为移动端
  专属键（§6.2 约定）；桌面端按格式契约对未知键**原样保留**，备份往返不丢。
- 与 `ui.theme`（跟随系统 / 浅色 / 深色）**正交**，共 2×2 四种组合；两者均即时生效。
- 无存储键 → `classic`。既有安装升级后默认落到经典体系（此前无该键），可在设置切回玻璃。

**token 层**：
- `AppTokens` 扩为两体系超集：新增 7.2 的 container / surface 层级字段；玻璃体系为这些
  字段填现有值映射（primary-container→accent、on-primary-container→primary、
  secondary-container→secondary、on-secondary-container→foreground、
  surface-container-low→card、surface-container→secondary、surface-container-high→popover、
  surface-container-highest→secondary、success/warning/destructive-container→对应色 18% 透明、
  on-*-container→对应实色、inverse-surface→foreground、inverse-on-surface→background），
  保证既有页面在玻璃体系下观感不变。
- 页面仍只引用 token，不感知体系；体系只影响 token 取值与 ui 件内核分支。

**体系判定与 ui 分支**：
- `AppVisualStyle.of(context)`（ThemeExtension / InheritedWidget）暴露当前体系；
  根 widget 监听 `SettingsController.visualStyle`（GetX obs）重建主题。
- ui 包裹件公有 API 不变，内部按体系分支：玻璃→现有 `Glass*` 基件；经典→自绘 M3 solid
  组件（7.5 表）。shell（FloatingDock / 侧栏 / AppPage 页头）同样分支。
- 经典体系不依赖 `liquid_glass_widgets` 渲染路径；玻璃初始化/预热仅在玻璃体系启用时执行。

**不随体系变化**：布局 / 导航 / 手势语义、字号阶、间距阶、图标单点映射、终端默认恒深与
默认 ANSI 调色板（可选配色方案两体系同表，7.4）、KeyBar、品牌资产位。

**实现顺序建议**：token 超集 → AppVisualStyle 注入与设置键 → ui 件经典分支 →
shell/dock 分支 → 设置页「视觉风格」行（含 l10n）→ Gallery 加体系维度 → 双端 × 双体系走查。

---

## 8. 关键流程（时序）

### 8.1 连接

```
用户点主机行
 → UI: 创建 SessionEntry，push 终端页（state=connecting）
 → 引擎: SshSession.connect（TCP + KEX，dartssh2）
 → 事件 hostkey：
     trusted → 静默继续
     unknown/changed → UI 弹确认 → respondHostKey(true/false)
 → 事件 auth{methods}：
     hosts 行有凭据 → authPassword/authKey（凭据随库，6.3）
     否则 → 认证卡片 → 用户提交
 → 事件 state=ready → openShell(cols,rows)（Terminal 首帧 onResize 给出）
 → 事件 data 流 → Terminal.write
```

### 8.2 上传

```
[+] → Picker.pickFiles（不限单文件大小）
 → Transfers.uploadStage(sessionId, remotePath, size) → stageId
 → 循环：文件切片 768KB → base64 → uploadChunk（await 背压）
 → uploadCommit → transferId（引擎暂存文件 → 独立 SFTP channel 流式上传）
 → 事件 progress（≤4/s）→ 传输页/角标
 → 事件 done → Toast + Haptics；后台 → 通知（P1）
```

### 8.3 下载

```
文件菜单 [下载] → Transfers.download(sessionId, remote, dataDir/downloads/…)
 → 引擎独立 channel 流式写盘 → progress 事件
 → done → 传输页 [分享] → Share.show({files}) → 系统面板（存到 Files/发给他人）
```

### 8.4 断线感知与重连

```
keepalive 超时 / socket 错误 / 回前台探活失败
 → 事件 state=disconnected{reason}
 → 终端页横幅 [重连]（输出保留）
 → reconnect() → 重走 8.1（已存凭据自动，主机密钥已信任则无感）
```

---

## 9. 安全与隐私

1. **凭据**：与桌面端同库存列（6.3，格式一致性优先）；保护靠 OS 沙箱 + 文件级加密 +
   排除系统备份；KV/日志/崩溃报告永不出现秘密；认证卡片密码框默认掩码；
   剪贴板复制密码不做（只允许复制指纹/路径/输出）。
2. **主机密钥**：TOFU + 变更强警告（6.4），指纹 SHA256 展示。
3. **传输**：仅 SSH/SFTP（无明文协议）；不实现「忽略主机密钥」选项。
4. **日志**：引擎侧日志脱敏（密码/PEM 不落日志）；终端输出不持久化。
5. **商店合规**：App Store 2.5.2 禁止下发可执行代码——商店构建**禁用 OTA/动态加载**；
   Flutter UI 与 Dart 引擎均为 AOT 编译原生代码，无动态代码下发。
6. **权限最小化**：不申请相机/位置/通讯录；通知权限仅在用户开启「后台完成通知」时请求；
   文件选择走系统 Picker（无需存储权限）。
7. **私钥**：支持加密 PEM；口令可保存（随库）；删除密钥级联清理口令。
8. **备份**：明文 `.wspbak` 含全部凭据——导出时默认引导设置加密密码（AES-256-GCM，
   6.5）；分享面板文案提示「备份含敏感凭据」；导入前预览 + 确认，旧库保留可回退。

---

## 10. 错误处理与边界情况

| 场景 | 处理 |
|---|---|
| DNS 失败 / 拒绝连接 / 超时 | failed 态 + 具体原因文案（ENOTFOUND/ECONNREFUSED/ETIMEDOUT 映射人话）+ [重试] |
| 认证失败 | 认证卡片内联错误，保留输入焦点；连续失败不锁定（服务器策略为准） |
| 私钥格式不支持 / 口令错误 | 导入时/连接时明确区分提示 |
| SFTP 权限不足（EACCES） | 行内错误 Toast「无权限」，列表保持可用 |
| SFTP 目录不存在（ENOENT，被外部删除） | 回退上级 + Toast |
| 传输中会话断开 | 任务 failed「连接中断」，[重试] 复用重连后的会话 |
| 上传磁盘不足 | 写盘失败 → 任务 failed |
| 文件名冲突（下载） | 自动追加 ` (1)` 序号 |
| 同名远程文件（上传） | V1 直接覆盖前 AlertDialog 确认 |
| 终端输出洪水（yes / 大文件 cat） | 引擎批处理（3.4）；UI 不掉帧；回滚按设置截断 |
| 中文/emoji 输入 | xterm fork IME 路径（Flutter 文本输入），M0 验证（R2） |
| 多字节 UTF-8 跨包 | 引擎流式解码保留半码点（3.4） |
| 系统深色切换 | token 原生跟随，无重渲染闪烁 |
| 键盘遮挡终端 | 键盘帧响应式布局，终端可视区随键盘收缩并触发 resize |
| Android 返回键 | 优先级：弹层 > SFTP 上级目录 > 导航栈 > 退出（BackHandler 约定） |
| 删除进行中传输的目标主机 | 先取消任务再删主机（确认文案注明） |
| 导入背包含 App 不支持的协议主机 | 只读保留（列表标注「桌面端专用」），导出时原样带回 |
| 备份 schema 新于 App 支持版本 | 拒绝导入 + 提示升级 App；不做破坏性写入 |
| 加密备份密码错误 | GCM 校验失败 → 「密码错误或文件已损坏」（与桌面端同文案口径） |

---

## 11. 测试与验收

### 11.1 测试分层

| 层 | 工具 | 覆盖 |
|---|---|---|
| UI 单元/交互 | `flutter test`（widget/单元） | 路由、主机 CRUD、表单校验、认证状态机、传输列表；**在 engine 边界注入内存占位引擎（MockEngineApi）**，无需真服务器 |
| Dart 引擎 | `flutter test`（引擎 isolate 内） | `test/ssh_integration_test.dart` 对本地 sshd（Docker 夹具，`test/fixtures/ssh/`）跑协议层：两种认证、TOFU（未知/变更/拒绝）、channel 复用、大文件上传下载与取消、断线；**备份互操作：用桌面端生成的 `.wspbak`（明文/加密）做导入夹具，App 导出物回灌桌面端测试** |
| 桥接压力 | 手动 + 脚本 | `yes` 洪水、100MB 上传/下载、弱网（Network Link Conditioner） |
| 设备矩阵 | 手动 | iPhone（小屏+灵动岛）、Android（中端+低端）、iPad / Android 平板分栏；深浅色 × 中英文 × 双视觉体系 |
| **双端一致性走查** | 手动 + 截图比对 | 同页面 iOS/Android 逐屏对照（7.0）：组件观感、间距、导航手势、双栏行为；差异只允许出现在 OS 层清单内；**经典 / 玻璃两体系各走查一遍** |

### 11.2 V1 验收清单（DoD）

- [ ] 两种认证方式（密码 / 私钥）对 OpenSSH ≥ 8.x 全部连通
- [ ] 首次连接指纹确认、密钥变更警告路径正确
- [ ] 中文输入、Ctrl+C/Ctrl+D、方向键历史、vim/htop 全屏应用正常
- [ ] `yes` 洪水 60s UI 不掉帧（帧率监测）；100MB 上传/下载成功且可取消
- [ ] 杀后台 30s 回前台：断线横幅 + 重连成功，输出保留
- [ ] **与桌面端备份互通**：桌面 `.wspbak`（明文 + 加密）导入 App 后主机可连；
  App 导出物桌面端可恢复；未知表/列/键往返不丢
- [ ] 凭据只在 SQLite 主存储（KV dump / 日志检查无秘密）；DB 排除系统备份；删除主机级联清理
- [ ] 深浅色、中英文全页面走查；ui Gallery 全组件态完整
- [ ] **双视觉体系**：经典 / 玻璃 × 深浅全页面走查；设置切换即时生效且持久化（`app.visual_style`）；
  玻璃体系观感与修订前一致（回归）；备份往返后该键不丢
- [ ] **双端一致性**：iOS/Android 同页面截图比对无组件级差异；iPad/Android 平板
  双栏操作一致；内嵌字体两端渲染一致
- [ ] VoiceOver / TalkBack 可完成「连接一台主机并执行命令」主路径
- [ ] flutter test 全绿（含引擎集成）；TestFlight / Play 内测包可安装

---

## 12. 里程碑与风险

### 12.1 里程碑

| 阶段 | 内容 | 出口标准 |
|---|---|---|
| **M0 Dart 栈真机验证**（先行，不可跳过） | Flutter 工程骨架 + 引擎 isolate 通道；xterm fork 中文 IME/触摸选择；dartssh2 连真实 sshd；数据打进终端；iOS/Android 真机跑通；背压/合帧；sqlite3 原生资产双端打包 + 建库读写；.wspbak 与桌面字节互解；Impeller 双端一致走查 | 手机上敲命令看到回显，洪水测试不掉帧；桌面备份在手机上可解包；中文 IME 真机通过；干净环境 flutter build 双端通过 |
| **M1 地基** | ui 层全组件 + Gallery（含 FloatingDock）；两套壳与路由；数据层（sqlite3 镜像 DDL）；主机 CRUD；备份导出/导入 | 主机管理全流程可用（未连网）；与桌面备份互通 |
| **M2 SSH** | 会话状态机、认证卡片、主机密钥弹窗、扩展栏、生命周期/重连、会话页 | DoD 中 SSH 项全过 |
| **M3 SFTP** | 浏览器、文件操作、传输引擎与传输页、分享导出 | DoD 中 SFTP 项全过 |
| **M4 收尾** | 设置全项、i18n、无障碍走查、测试补全、打包内测 | 11.2 全绿 |

### 12.2 风险表

| # | 风险 | 等级 | 缓解 |
|---|---|---|---|
| R1 | dartssh2 背压/合帧不顺 | 中（M0 真机验证） | 有界队列 + 背压（socket pause/resume）+ 合帧交付（3.3）；与早先 Rust 版同构，传输换 isolate 消息；M0 真机验证 |
| R2 | xterm fork IME/文本选择/控制键细节 | 中 | M0 真机验证（Flutter 文本输入路径）；兜底：隐藏输入框承接 IME + 自绘选择层（仍用 fork 渲染） |
| R3 | schema/容器 Dart 镜像与桌面漂移 | 中 | DDL 与容器字节逐字对照桌面 crate（6.2/6.5）；CI「桌面备份 → App 导入」互操作夹具 + App 导出回灌；未知表/列/键原样保留兜底；锁版本同步 |
| R4 | 大文件上传吞吐 | 低 | Dart 引擎直读暂存文件流式上传（无 base64 过桥，3.5）；不限单文件大小；每任务独立 channel |
| R5 | iOS 后台 socket 冻结导致「假在线」 | 中 | 回前台强制探活；不承诺后台保活（产品文案明确） |
| R6 | Flutter / Dart 包版本迭代，API 变动 | 低 | 锁定 Flutter stable + dartssh2/sqlite3/pointycastle 版本；engine 边界类型化，编译期暴露 |
| R7 | 商店审核（SSH 工具类目） | 低 | 静态 bundle、无动态代码、权限最小化（9.5/9.6） |
| R8 | 桌面端 schema 演进导致两端漂移 | 中 | DDL 镜像锁版本同步（与 R3 同源）；CI 互操作夹具；未知列原样保留策略兜底 |
| R9 | Flutter 控件/SplitView 两端观感行为分叉，违背一致性硬规则 | 低 | Impeller 自绘同源；7.0 清单内控件一律 ui 自绘；M0 验证导航/双栏双端行为；双端截图走查兜底 |
| R10 | 内嵌字体体积（仅 JetBrains Mono；UI 已改系统字体） | 低 | 终端字体子集化；M0 测量包体增量 |
| R11 | sqlite3 3.x 原生资产双端打包成熟度 | 中（M0 验证） | sqlite3_flutter_libs 已 EOL，3.x 经 Dart 原生资产打包（新路径）；M0 双端打包验证；受阻退 sqflite（平台通道，成熟） |
| R12 | xterm.dart 上游停滞（4.0.0 / 2024-02，repo 2025-06 停更），需自维护 fork | 中 | 采用 ServerBox 式 vendored fork（lollipopkit/xterm.dart 活跃先例）；M0 验证 fork 中文 IME/触摸；锁定 fork 版本并跟进上游 |

---

## 13. V2 展望（不承诺，仅记录方向）

- 效率：Snippets 命令片段、端口转发（本地/远程）、跳板机 ProxyJump、SSH agent
- 文件：远程文本编辑、本地-远程双栏、断点续传
- 终端：配色主题、自定义字体、平板分屏与多会话 Tabs
- 安全：生物识别应用锁、证书认证、硬件密钥（iOS NFC/USB）
- 协同：增量同步与多设备合并（格式已统一，见 6.5）、与 WinSSH Pro 桌面版接力
- 分发：签名包 OTA（企业/侧载渠道）

---

## 附录 A · 键盘扩展栏键位（V1）

```
第一组（修饰/控制）   第二组（方向）      第三组（符号/动作）
[Esc] [Tab]          [←] [↓] [↑] [→]    [|] [~] [-] [/]
[Ctrl] [Alt]                             [粘贴] [⌄收起]
```

- 单行横排、可左右滑动；Ctrl/Alt 粘滞高亮（primary 底色），组合后自动复位。
- Ctrl+字母 → C0 控制码；Alt+键 → ESC 前缀；方向键发送 CSI 序列（应用模式由组件处理）。
- 长按方向键 500ms 后以 100ms 间隔连发。
- P1 扩展符号页：`\` `#` `$` `&` `*` `(` `)` `{` `}` `[` `]` `<` `>` `!` `;` `'` `"`。

## 附录 B · 参考

- 选型依据：[tech-selection-v1.md](tech-selection-v1.md)（Flutter 推荐与核实来源）
- Flutter（docs.flutter.dev）、dartssh2 / sqlite3 / pointycastle（pub.dev，版本随 M0 验证锁定）、xterm.dart fork（ServerBox 先例）
- 品牌资产（事实来源）：`../winssh-pro/assets/`（logo.svg / logo-slim.svg / app-icon / icons/）；
  桌面端设计稿 `../winssh-pro/design/sketches/`
- 项目规范：[CLAUDE.md](../CLAUDE.md)（跨平台一致性硬规则、品牌共用、数据格式一致）
- 桌面端数据层（格式事实来源）：`../winssh-pro/crates/winssh-db/src/lib.rs`（SCHEMA/迁移）、
  `crates/winssh-db/src/entities/`（hosts/credentials/trusted_hosts/settings）、
  `crates/winssh-backup/src/lib.rs`（.wspbak 容器与加密）、
  `crates/winssh-service/src/backup_service.rs`（VACUUM INTO 快照）