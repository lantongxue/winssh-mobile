# WinSSH Pro App · 技术选型 v1（Dart 优先定案）

| | |
|---|---|
| 版本 | v1（Dart 优先定案 · 取代同日早先「Flutter + Rust 引擎」稿） |
| 日期 | 2026-11-27 |
| 背景 | UI 框架 Flutter 不变；**协议引擎与数据层由 Rust 复用路线改为纯 Dart**。早先稿把「数据兼容」误读成「复用桌面 Rust crate」，堆出 rust/ 引擎 + frb 桥接 + 交叉编译链，编译困难、环境要求高，已整体移除 |
| 方法 | 包版本经 **curl pub.dev JSON API** 核实（2026-11-27）；桌面端格式经本地 `../winssh-pro/crates/{winssh-db,winssh-backup}/src/lib.rs` 逐字核实。分析性判断与未核实处明确标注 |
| 关联 | [design-v1.md](design-v1.md)（§3 架构 / §6 数据）、[CLAUDE.md](../CLAUDE.md) |

> **结论速览**：**Flutter（Dart UI + Impeller 自绘）+ 纯 Dart 引擎**。
> SSH/SFTP 用 `dartssh2`，SQLite 用 `sqlite3`，`.wspbak` 加密用 `pointycastle`，
> WebDAV/S3 用 `http` 自实现，终端用 xterm.dart 自维护 fork。
> **与桌面端兼容靠「格式契约」（同一 schema + 同一容器字节），不靠复用 Rust 代码。**
> 构建只需 Flutter SDK，无 Rust / NDK / cargo / codegen。Rust 仅在真有需要时再单独评估。

---

## 1. 决策原则（硬规则）

1. **Dart 优先**：能用 Dart 实现的绝不用 Rust。协议、数据、加密、远端同步全部 Dart。
2. **数据兼容是格式契约，不是代码复用**：必须与桌面端同一 SQLite schema、同一 `.wspbak`
   字节格式（第 6 章 / design §6）。满足它只需在 Dart 侧镜像同一份 DDL 与同一套容器读写，
   **不需要**把桌面的 `winssh-db` / `winssh-backup` crate 编进 App。
3. **构建简洁**：`flutter pub get && flutter run/build` 即全部。不引入第二语言工具链、
   不引入 codegen 桥接、不引入交叉编译脚本。唯一原生成分是 Flutter 插件自带的预编译库
   （如 SQLite C 库），随插件走，无需用户装任何额外环境。
4. **Rust 是逃生舱，不是默认**：若未来某能力 Dart 生态确实缺位（特殊算法 / 实测性能瓶颈），
   再就那一点单独评估引入，且须评审。当前一律 Dart。

---

## 2. UI 框架：Flutter（不变，核实结论保留）

早先稿对四个候选（Flutter / Tauri 2 / Compose Multiplatform / React Native）的调研结论不变，
此处只保留与定案相关的核实事实：

- **一致性硬规则最强契合**：Impeller 自绘同源（iOS 唯一引擎、Android API 29+ 默认），
  ui 层自绘天然满足「双端完全一致」；Cupertino/Material 默认存在但控件完全可控。
- **终端**：xterm.dart 上游停滞（pub.dev 4.0.0 / 2024-02-27）→ 自维护 fork；
  ServerBox vendored fork 活跃先例证明可行。Flutter 终端为原生 widget，中文 IME 走
  Flutter 文本输入系统，比 WebView 结构性更可控。
- **键盘 / 返回**：预测返回自 3.16 stable，`PopScope` 与 iOS 边缘返回同机制。
- **合规**：静态 bundle，Flutter 上架常规。
- 排除理由（ RN 原生件与一致性冲突；Tauri WebView 引擎分叉 + xterm.js 移动 IME 硬伤；
  CMP 终端需自绘）见早先稿，不再展开。

**唯一实锤风险**（xterm 上游停滞）已被 fork 先例化解。Flutter 定案不变。

---

## 3. 协议引擎与数据层：纯 Dart 选型

| 能力 | 包 | 版本（pub.dev 核实 2026-11-27） | 说明 |
|---|---|---|---|
| SSH2 / SFTP / 端口转发 | `dartssh2` | **4.2.0**（2026-11-26） | 纯 Dart SSH2 客户端：密码/公钥认证、shell/exec、SFTP v3、本地/远程转发；无原生依赖。TerminalStudio（xterm.dart 同作者）维护 |
| SQLite | `sqlite3` | **3.9.2**（2026-11-22） | dart:ffi 绑定 SQLite C 库；3.x 经 Dart 原生资产自带打包（`sqlite3_flutter_libs` 已 **EOL**，官方指引改用它）。同步 API，放专用 isolate |
| 备份加密 | `pointycastle` | **4.0.0**（2025-02-19） | 纯 Dart：PBKDF2-HMAC-SHA256 + AES-256-GCM，重实现 `.wspbak` 容器（design §6.5） |
| WebDAV / S3 | `http` + `xml` + `crypto` | 1.6.0 / 7.1.0 / 3.0.8 | 四动作（列/写/读/删）自实现：WebDAV PROPFIND + XML 解析；S3 SigV4 签名。不引重型客户端 |
| 终端 VT | `xterm`（vendored fork） | 自维护 | 不变（design R12） |
| 指纹 / 哈希 | `crypto` | 3.0.8 | SHA256 指纹（已在用） |

**备选（核实但未选）**：`cryptography` 2.9.0（纯 Dart，Argon2/AesGcm/Pbkdf2，可替代
pointycastle）；`sqflite` 2.4.6（平台通道 SQLite，若 sqlite3 原生资产打包在某端受阻可退用）；
`minio` 3.5.8（S3 客户端，2025-08 后未更新，四动作自签更轻）；`webdav_client` 1.2.2
（2024-05 后停滞，不选）。`archive` 4.7.1 不需要——`.wspbak` 是自定义头 + 裸快照，非 zip。

### 3.1 dartssh2 能力对照（vs 桌面 russh，M0 验证）

dartssh2 覆盖 V1 所需：密码 / 公钥（ed25519 / ECDSA / RSA，含 OpenSSH 加密私钥）、
shell + PTY、window-change、SFTP v3、同一连接多 channel（终端 + SFTP + 传输复用）、
keepalive。以下列为 **M0 真机验证项**（不预设结论）：

- 算法矩阵与桌面 russh 配置对齐（KEX / 主机密钥 / 加密 / MAC），对 OpenSSH ≥ 8.x 全连通。
- 加密私钥解析（OpenSSH bcrypt-pbkdf 格式）与口令错误区分提示。
- keepalive 探针 / 断线检测语义；回前台探活。
- 洪水输出下的背压与合帧（§3.3 / design §3.4）：dartssh2 socket 订阅 pause/resume +
  引擎侧有界缓冲 + 8–16ms 合帧，真机测内存有界、UI 不掉帧。
- 证书认证 / agent / FIDO 等 V2 能力不在 V1 范围（design §2.3）。

> dartssh2 是纯 Dart 实现，加解密跑在 Dart isolate。V1 默认引擎跑在专用后台 isolate
> （协议 + 传输 + SQLite），UI isolate 只消费合帧后的字符串与节流进度（design §3.3）。
> 若 M0 实测 isolate 通信开销或 Dart 加密吞吐成为瓶颈，再就那一点评估优化或逃生舱。

---

## 4. 为什么不再用 Rust / frb（否决理由）

早先稿「协议引擎固定 Rust」的前提是「数据兼容必须复用桌面 crate」——**这个前提错了**。
数据兼容是格式契约（§1.2），Dart 镜像同一份 DDL 与容器字节即可满足，无需复用代码。
在此之上，Rust 路线的实际代价：

1. **编译链负担**：rustup 多 target std、cargo-ndk、NDK clang（ring 的 C 编译）、
   iOS 静态库 `force_load` + Xcode script phase、frb codegen。任一环缺位即编不过，
   环境要求高（早先 M0 走查中 Android 交叉编译即因本机无 NDK 卡住）。
2. **第二语言 + 桥接复杂度**：frb 生成绑定、有界 mpsc 事件泵、base64 分块过桥、
   类型镜像——都是为「跨语言」付的税，Dart 单语言下全部消失。
3. **维护面翻倍**：Rust 引擎 crate + Dart 封装 + 生成代码三处同步。

russh 本身成熟（早先稿核实 0.65.4），问题不在它，而在「为移动端复用桌面 Rust」这件事
的成本收益。**已建的 rust/ 引擎、frb 绑定、交叉编译脚本整体移除**；桌面端 crate 不受影响。
Rust 留作逃生舱（§1.4），真需要时再单独评审。

---

## 5. 数据兼容如何保证（格式契约，Dart 实现）

- **Schema**：Dart 侧嵌入与桌面 `winssh-db` **逐字相同**的 13 条 `CREATE TABLE IF NOT EXISTS`
  + 36 条 `ALTER TABLE` 迁移（幂等，`duplicate column name` 视为成功）。事实来源
  `../winssh-pro/crates/winssh-db/src/lib.rs`；App 读写其中 5 表，其余原样保留（design §6.2）。
- **`.wspbak` 容器**：Dart 重实现 `encrypt_backup` / `decrypt_backup` 的字节逻辑
  （WSPBAK 魔数 + 版本 + 标志；AES-256-GCM / PBKDF2-SHA256 100k 轮 / salt16 / nonce12 / tag16；
  兼容裸 SQLite）。事实来源 `../winssh-pro/crates/winssh-backup/src/lib.rs`（design §6.5）。
- **互操作夹具**：CI 用桌面端生成的 `.wspbak`（明文 + 加密）做导入夹具，App 导出物回灌
  桌面端测试；未知表/列/键往返不丢（design §11）。
- **漂移防护**：schema 以桌面端为事实来源，App 锁版本同步；备份 schema 新于 App 支持 →
  拒绝导入提示升级，不做破坏性写入。

---

## 6. M0 验证清单（Dart 栈，真机）

- [ ] 终端中文 IME 组合输入（含标点 / 候选词）+ 扩展键栏 Ctrl/Alt 粘滞
- [ ] `yes` 洪水 60s 帧率（不掉帧）；100MB 上传 / 下载；洪水下内存有界（背压传回 TCP）
- [ ] dartssh2 对 OpenSSH ≥ 8.x：密码 / 私钥（含加密钥）连通；算法矩阵对照桌面 russh
- [ ] sqlite3 3.x 原生资产在 iOS / Android 打包跑通；建库读写；`VACUUM INTO` 快照
- [ ] `.wspbak` 明文 / 加密往返与桌面端字节级一致（pointycastle 重实现互解）
- [ ] Android 预测返回 ↔ iOS 边缘返回语义对齐；平板双栏 vs 手机单栏；内嵌字体双端走查
- [ ] 杀后台 30s 回前台断线横幅 + 重连
- [ ] 构建简洁性：干净环境 `flutter pub get && flutter build` 双端通过，无额外工具链

---

## 7. 未查证 / 存疑清单

1. dartssh2 4.2.0 与桌面 russh 0.65 的算法矩阵逐项对齐（M0 真机对 OpenSSH 验证）。
2. sqlite3 3.x 原生资产在 Flutter 3.50 iOS/Android 的打包成熟度（EOL 指引后的新路径，M0 验证；
   受阻退 sqflite）。
3. dartssh2 纯 Dart 加密在低端 Android 的洪水吞吐（M0 实测；不足再评估 isolate/逃生舱）。
4. pointycastle AES-GCM 大快照吞吐（备份通常几 MB，预计无碍；M0 测量）。
5. S3 SigV4 自签对各厂商（OSS/COS/Kodo/MinIO）的边界（region 推断 / 虚拟主机寻址），M1 对测。

---

## 8. 来源（核实渠道）

- **pub.dev JSON API（curl，2026-11-27）**：dartssh2 4.2.0、sqlite3 3.9.2、
  sqlite3_flutter_libs 0.6.0+eol（EOL）、sqflite 2.4.6、pointycastle 4.0.0、cryptography 2.9.0、
  http 1.6.0、xml 7.1.0、webdav_client 1.2.2、minio 3.5.8、archive 4.7.1、xterm 4.0.0。
- **本地（逐字核实）**：`../winssh-pro/crates/winssh-db/src/lib.rs`（SCHEMA 13 / MIGRATIONS 36）、
  `../winssh-pro/crates/winssh-backup/src/lib.rs`（容器与加密）。
- **早先稿保留事实**：Flutter Impeller / 预测返回（docs.flutter.dev）、xterm.dart 停滞与
  ServerBox fork 先例、四候选排除理由（见早先「Flutter + Rust 引擎」稿 §4–§6）。