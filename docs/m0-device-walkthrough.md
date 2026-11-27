# M0 真机走查清单（引擎接入 gate）

> 状态：引擎代码与宿主测试已就绪——`cargo test` 27 全绿、`flutter test` 35 全绿
> （28 旧 + 7 引擎边界）、`flutter analyze` 0 issues。
> 真机验证本机无法执行，本清单为 M0 gate 的走查依据（design-v1.md §11）。
> 双端对照走查：同页面 iOS / Android 截图比对（CLAUDE.md 硬规则 5）。

## 0. 构建准备

- [x] 交叉编译 sanity：`cargo check --target aarch64-apple-ios` 通过（含 ring/russh/winssh-db）。
      注意本机 Homebrew rust 与 rustup 工具链并存：iOS std 在 rustup 侧，需
      `RUSTC=~/.rustup/toolchains/stable-aarch64-apple-darwin/bin/rustc cargo check --target aarch64-apple-ios`。
      Android 本机无 NDK（ring 的 C 编译需 NDK clang），待有 NDK 环境补跑。
- [ ] `rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-linux-android armv7-linux-androideabi`
- [ ] Android：安装 NDK，`cargo install cargo-ndk`；
      `cd rust && cargo ndk -t arm64-v8a -t armeabi-v7a -o ../android/app/src/main/jniLibs build --release`
- [ ] iOS：`cargo build --release --target aarch64-apple-ios`，
      产物 `libwinssh_engine.a` 进 Xcode（Build Phases → Link Binary）；
      模拟器另需 `aarch64-apple-ios-sim`。
- [ ] frb 加载器：stem `winssh_engine`（flutter_rust_bridge.yaml 已配）；
      Android 走 `DynamicLibrary.open('libwinssh_engine.so')` 默认路径，
      iOS 静态链接走 `DynamicLibrary.process()`（如默认加载器不符，
      在 `registry_io.dart` 传 `ExternalLibrary` 覆盖）。
- [ ] `flutter analyze` 0 issues；`flutter test` 全绿（含引擎边界组，
      需先 `cd rust && cargo build` 产出宿主 dylib）。

## 1. SSH 状态机（§5.3）

- [ ] 首连未知主机：hostkey 卡片（Unknown）→ 信任 → 进认证；拒绝 → 断开不落库。
- [ ] 主机密钥变更（换服务器重装）：Changed 卡片，指纹与 `ssh-keygen -lf` 一致。
- [ ] 已信任主机重连：无 hostkey 卡片，静默直达认证。
- [ ] 密码认证：错密码 → 失败提示可重试；正确 → ready。
- [ ] 公钥认证：导入 ed25519 / RSA / 加密钥（无口令提示「需要口令」、错口令提示「口令错误」）。
- [ ] keyboard-interactive（仅 k-i 的 OTP 服务器）：自动弹问答；错答案自动重发。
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
- [ ] 上传两段式：分块暂存 → commit；256MB 上限提示。
- [ ] 同连接 3 任务：前 2 并行、第 3 排队；取消其一 → 排队顶上。
- [ ] 进度节流：肉眼 ≤4 次/秒/任务；速率显示合理。
- [ ] 取消下载 → 残file即删；失败重试成功；clearFinished 清记录。
- [ ] 传输与浏览互不阻塞（独立 SFTP 通道）。

## 4. 存储与备份（§6）

- [ ] 桌面端 `.wspbak` 导入 App：inspect 计数正确、restore 后主机/凭据/信任齐全。
- [ ] App 导出 `.wspbak` 桌面端可打开（双向字节互证，宿主测试已覆盖上游函数互解）。
- [ ] 加密备份：错口令报错；KV（shared_preferences）与日志抽查无密码/私钥/口令。
- [ ] 桌面端写入的未知表/列/设置键经 App 读写后原样保留（宿主测试已覆盖）。

## 5. 双端对照与 OS 层

- [ ] 同页面 iOS / Android 截图比对：布局/token/手势一致（唯一差异允许 OS 层）。
- [ ] Android 预测返回与 iOS 边缘返回语义一致。
- [ ] 状态栏/软键盘/权限弹窗差异注明「OS 层」。

## 6. 已知口径（真机复核点）

- **R1 事件背压**：frb StreamSink 非阻塞投递；引擎侧以有界队列（事件 256 /
  命令 64）+ 12ms 合帧 + 250ms 进度节流为有效背压。真机复核：弱网高吞吐
  `yes` 输出下 UI 不积压、内存平稳。
- **R2 backlog 竞态**：terminal_controller 先订阅 onData 再异步取 backlog；
  引擎数据面在 openShell 后才流动，正常时序无重复。真机复核：重开页面
  瞬间恰有输出时是否偶发重复渲染。
- **R3 连接超时口径**：connectTimeoutMs 只覆盖 TCP 拨号；SSH 握手与 TOFU
  用户应答不设此时限（避免弹窗阅读中被掐断），russh inactivity 600s 兜底。
- **R4 SFTP v3 笼统码**：非 ENOENT/EACCES 的失败落 EFAIL 通用文案（不猜 errno）。