# M0 真机走查清单（Dart 引擎接入 gate）

> 状态：**Rust 引擎已整体移除（2026-11-27，Dart 优先定案）**；Dart 引擎（dartssh2 + sqlite3
> + pointycastle）待评审后按 design §12 落地。本清单为 Dart 引擎 M0 gate 的走查依据
> （design-v1.md §11）。当前 App 以内存占位引擎运行（UI/交互可走查，协议/存储/备份待引擎）。
> 双端对照走查：同页面 iOS / Android 截图比对（CLAUDE.md 硬规则 5）。

## 0. 构建准备（只需 Flutter SDK）

- [ ] 干净环境 `flutter pub get`；`flutter analyze` 0 issues；`flutter test` 全绿。
- [ ] iOS：`flutter build ios --simulator` / `flutter run`（Xcode 仅 Flutter 标准链，无 Rust script phase）。
- [ ] Android：`flutter build apk`（Gradle 仅 Flutter 标准链，无 cargo-ndk / NDK 交叉编译）。
- [ ] sqlite3 3.x 原生资产双端打包验证（design R11；受阻退 sqflite）。
- 无 rustup / cargo / cargo-ndk / NDK / frb codegen 依赖。

## 1. SSH 状态机（§5.3）

- [ ] 首连未知主机：hostkey 卡片（Unknown）→ 信任 → 进认证；拒绝 → 断开不落库。
- [ ] 主机密钥变更（换服务器重装）：Changed 卡片，指纹与 `ssh-keygen -lf` 一致。
- [ ] 已信任主机重连：无 hostkey 卡片，静默直达认证。
- [ ] 密码认证：错密码 → 失败提示可重试；正确 → ready。
- [ ] 公钥认证：导入 ed25519 / RSA / 加密钥（无口令提示「需要口令」、错口令提示「口令错误」）。
- keyboard-interactive：移出 V1（design §5.3 收敛决策，与桌面端对齐），不在走查范围。
- [ ] 终端：回显、vim/top 全屏程序、resize 跟随旋转、CJK 宽字符、
      UTF-8 跨包边界（`cat` 大段中文无 U+FFFD 乱码）。
- [ ] 重开终端页：backlog 回放最近输出（≤256KB）。
- [ ] 断网（飞行模式）→ Disconnected；恢复 → reconnect 保 id 保 backlog。
- [ ] 回前台探活（§5.4）：probe 真连接存活；服务器 `exit` → Exit 事件 + 断开。

## 2. SFTP（§5.5）

- [ ] 浏览：目录优先排序、链接目标显示、大目录（>1000 项）不卡 UI。
- [ ] 新建目录 / 重命名 / 删除文件 / 递归删目录（含指向外部的符号链接不跟随）。
- [ ] 错误文案：不存在（ENOENT）、无权限（EACCES）走对应文案，其余通用。

## 3. 传输（§5.6）

- [ ] 下载落 `dataDir/downloads/<hostId>/`，重名自动 `(1)` 后缀。
- [ ] 上传：暂存 → 引擎流式上传（M3 收敛为直读暂存文件，无 base64 过桥）；256MB 上限提示。
- [ ] 同连接 3 任务：前 2 并行、第 3 排队；取消其一 → 排队顶上。
- [ ] 进度节流：肉眼 ≤4 次/秒/任务；速率显示合理。
- [ ] 取消下载 → 残file即删；失败重试成功；clearFinished 清记录。
- [ ] 传输与浏览互不阻塞（独立 SFTP 通道）。

## 4. 存储与备份（§6）

- [ ] 桌面端 `.wspbak` 导入 App：inspect 计数正确、restore 后主机/凭据/信任齐全。
- [ ] App 导出 `.wspbak` 桌面端可打开（双向字节互证，pointycastle 重实现互解）。
- [ ] 加密备份：错口令报错；KV（shared_preferences）与日志抽查无密码/私钥/口令。
- [ ] 桌面端写入的未知表/列/设置键经 App 读写后原样保留。

## 5. 双端对照与 OS 层

- [ ] 同页面 iOS / Android 截图比对：布局/token/手势一致（唯一差异允许 OS 层）。
- [ ] Android 预测返回与 iOS 边缘返回语义一致。
- [ ] 状态栏/软键盘/权限弹窗差异注明「OS 层」。

## 6. 已知口径（真机复核点）

- **R1 事件背压**：isolate 消息通道非阻塞投递；引擎侧以有界队列（事件 256 /
  命令 64）+ 12ms 合帧 + 250ms 进度节流为有效背压（dartssh2 socket pause/resume 传回 TCP）。
  真机复核：弱网高吞吐 `yes` 输出下 UI 不积压、内存平稳。
- **R2 backlog 竞态**：terminal_controller 先订阅 onData 再异步取 backlog；
  引擎数据面在 openShell 后才流动，正常时序无重复。真机复核：重开页面
  瞬间恰有输出时是否偶发重复渲染。
- **R3 连接超时口径**：connectTimeoutMs 只覆盖 TCP 拨号；SSH 握手与 TOFU
  用户应答不设此时限（避免弹窗阅读中被掐断），dartssh2 keepalive/握手兜底（M0 定口径）。
- **R4 SFTP v3 笼统码**：非 ENOENT/EACCES 的失败落 EFAIL 通用文案（不猜 errno）。

## 7. 历史记录（早先 Rust 引擎版，已失效）

2026-11-27 早先 Rust 引擎版曾在 iOS 模拟器跑通自动走查（TOFU / 公钥 / 密码认证、终端回显、
SFTP、下载、`.wspbak` 导出导入）。该结果随 Rust 引擎移除而失效，Dart 引擎落地后须复跑。
其中发现的 **UI 层产品 bug 修复仍保留在 Dart 代码**（与引擎无关）：

1. `openShell` 原仅由 resize 触发，ready 晚于布局稳定时终端空屏 → ready 时按当前 cols/rows 补开一次。
2. hostkey 对话框 build 期间弹出崩溃 → 初始挑战延到 `addPostFrameCallback`（+ `isClosed` 守卫）。
3. 认证失败无反馈（state auth→auth 不变）→ `_StateOverlay` 独立 Obx 订阅挑战值。

`integration_test/device_walkthrough*.dart` 保留为 Dart 引擎 M0 自动走查入口。真实 Dart 引擎已接入，
协议层已由 `test/ssh_integration_test.dart`（本地 Docker sshd 夹具）覆盖；真机走查待复跑。
走查经验（live binding 有界 pump、终端 `buffer.getText()`、懒列表 `scrollUntilVisible`、
popup menu 入场 IgnorePointer 等）仍适用。