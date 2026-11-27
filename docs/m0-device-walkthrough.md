# M0 真机走查清单（引擎接入 gate）

> 状态：引擎代码与宿主测试已就绪——`cargo test` 27 全绿、`flutter test` 35 全绿
> （28 旧 + 7 引擎边界）、`flutter analyze` 0 issues。
> **iOS 模拟器自动走查已执行并全绿（2026-11-27，见 §7）**；Android 交叉编译与
> 真机/双端对照仍待环境。本清单为 M0 gate 的走查依据（design-v1.md §11）。
> 双端对照走查：同页面 iOS / Android 截图比对（CLAUDE.md 硬规则 5）。

## 0. 构建准备

- [x] 交叉编译 sanity：`cargo check --target aarch64-apple-ios` 通过（含 ring/russh/winssh-db）。
      注意本机 Homebrew rust 与 rustup 工具链并存：iOS std 在 rustup 侧，需
      `RUSTC=~/.rustup/toolchains/stable-aarch64-apple-darwin/bin/rustc cargo check --target aarch64-apple-ios`。
      Android 本机无 NDK（ring 的 C 编译需 NDK clang），待有 NDK 环境补跑。
- [ ] `rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-linux-android armv7-linux-androideabi`
      （2026-11-27 起 scripts/build-rust.sh 按需自动 `rustup target add`，手动预装仍可。）
- [ ] Android：安装 NDK，`cargo install cargo-ndk`；Gradle `preBuild` 已挂
      `buildRustEngine` 任务（android/app/build.gradle.kts → scripts/build-rust.sh android，
      cargo ndk -t arm64-v8a -t armeabi-v7a → jniLibs；NDK 路径按 sdk.dir/ANDROID_HOME
      + flutter.ndkVersion 注入）。本机无 SDK/NDK：已过 Gradle 编译与配置期验证，
      真实交叉编译待 NDK 环境补跑。手动兜底：
      `cd rust && cargo ndk -t arm64-v8a -t armeabi-v7a -o ../android/app/src/main/jniLibs build --release`
- [x] iOS：`cargo build --release --target aarch64-apple-ios-sim` 已跑通
      （RUSTC 指 rustup 侧 rustc）；产物经 pbxproj `OTHER_LDFLAGS -force_load`
      进 Runner（Debug/Release/Profile 三配置），`WINSSH_RUST_TARGET` 按
      sdk 区分 device/sim；附 Security/CoreFoundation/SystemConfiguration/-liconv。
      device target（aarch64-apple-ios）待真机 gate 补跑。
      2026-11-27 起 Runner 首个 phase 为 "Build Rust Engine"（scripts/build-rust.sh ios
      $WINSSH_RUST_TARGET，.a 声明为 outputPath）：flutter run/build 自动产库，
      删 .a 回归验证通过；脚本优先 rustup 工具链（规避 Homebrew rust 无交叉 std）。
- [x] frb 加载器：stem `winssh_engine`（flutter_rust_bridge.yaml 已配）；
      Android 走 `DynamicLibrary.open('libwinssh_engine.so')` 默认路径，
      iOS 静态链接在 `registry_io.dart` 传
      `ExternalLibrary.process(iKnowHowToUseIt: true)`（符号在主进程镜像内）。
- [x] `flutter analyze` 0 issues；`flutter test` 35 全绿（含引擎边界组，
      需先 `cd rust && cargo build` 产出宿主 dylib）。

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

## 7. iOS 模拟器自动走查（2026-11-27 全绿）

入口：`integration_test/device_walkthrough_test.dart` +
`test_driver/integration_test.dart`（`flutter drive`，真实 Rust 引擎 +
本机 OpenSSH `127.0.0.1:2222`；私钥/指纹经 dart-define 注入，不入库）。
截图取证 `build/m0-shots/01…07`；每步 M0-STEP 日志（设备 log 可查），
失败自动取证截图；测试 4 分钟 / driver 5 分钟超时兜底。

- [x] 首连 TOFU Unknown 卡片，指纹与 `ssh-keygen -lf` 一致；信任 →
      ed25519 公钥认证 → ready（01/02/03）
- [x] 终端真实回显 + CJK 宽字符无乱码（04）
- [x] SFTP 真实 home 浏览（103 项懒列表）+ mkdir / rename / 递归删（05）
- [x] 下载 ×2 落 downloads、重名 `(1)` 后缀；传输页 Done（06）
- [x] `.wspbak` 导出 → 错口令拒绝 → inspect / restore 后主机+凭据齐全（07）
- [x] KV（shared_preferences）抽查无密码/私钥/口令（含非串值类型安全读取）
- [x] 产品修复：`openShell` 原仅由 resize 触发，ready 晚于布局稳定时终端
      空屏 → ready 时按当前 cols/rows 补开一次（terminal_controller）

未覆盖（留待后续 gate）：changed-key 分支（需 store 注入 API，当前
TrustedHostsApi 仅 list/remove）、vim/top 全屏与 resize / backlog 回放 / 断网重连、
上传两段式与并行闸门真机复核、桌面端双向字节互证、Android 交叉编译与双端对照、
物理真机。password 已由 §8 覆盖；keyboard-interactive 移出 V1（design §5.3 收敛决策）。

走查经验（LiveTestWidgetsFlutterBinding，复跑必读）：
- 帧由 `tester.pump` 推进：裸 await 等帧的 API（`Get.updateLocale` /
  forceAppUpdate）会死锁；`pumpAndSettle` 对持续产帧的真实引擎永不收敛，
  一律有界 pump。
- 终端文本取 `buffer.getText()`；`toString()` 是带行号的调试 dump。
- 懒列表用 `scrollUntilVisible`：面包屑是横向 Scrollable 勿拖错；
  单向拖拽够不到上方目标，先 `jumpTo(0)`。
- popup menu 入场动画期间 IgnorePointer：等菜单出现后先 pump 落定再 tap。
- 真实 home 持久：失败轮次遗留 m0-* 目录会使 mkdir 重名、对话框不关并吞掉
  后续手势 → 脚本经引擎递归删自愈清场。
- DownloadsController 产品语义为开页/手动刷新：断言前等引擎 done 再主动 load。
- 走查期间勿点按模拟器主屏：第二实例会抢占 drive 的 VM service 端口。

## 8. 认证分支自动走查（2026-11-27 全绿）

入口：`integration_test/device_walkthrough_auth_test.dart`（同 driver）。
夹具：`cd rust && cargo run --example m0_sshd`——复用引擎测试服务器 harness
（`tests/server.rs` 增 `start_on` 固定端口启动，`start` 委托、随机端口行为不变）：
127.0.0.1:2223 仅 password（口令 `secret`）。主机钥每次随机，经首连 TOFU 信任。

- [x] password：错口令 → 「Last failure: password」反馈 → 正确口令 → ready + 回显
- 截图取证 `build/m0-shots/auth-01/02`；每步 M0-AUTH-STEP 日志。

> keyboard-interactive 分支本轮曾走查通过（OTP 问答 → 错答案重发 → ready），
> 随后按 design §5.3 收敛决策移出 V1（与桌面端对齐，仅密码/私钥）；走查、夹具
> 与引擎/UI 的 k-i 实现均已撤除（仅 k-i 的服务器现在 none 探路即明确失败）。

走查发现并修复的产品 bug（均补回归）：
1. **hostkey 对话框 build 期间弹出崩溃**：`TerminalController.onInit` 经
   `Get.find` 在 `TerminalPage.build` 内同步执行；低延迟服务器握手快于首帧时
   挑战已到达 → 直接 `showDialog` 在 build 期 push 路由 → setState during build。
   修复：初始挑战延到 `addPostFrameCallback`（+ `isClosed` 守卫）。
2. **认证失败无反馈**：失败到达时 state 不变（auth→auth），`_StateOverlay`
   无独立 Obx、父级 Obx 只读 state → 卡片不重建、「Last failure」不渲染。
   修复：`_StateOverlay` 独立 Obx，auth 分支经 showAuthCard/showInteractiveCard
   订阅挑战值。widget 回归：`compact: wrong password shows failure feedback
   then retries`（flutter test 40 全绿）。

走查经验（live binding 真键盘）：密码框 unfocus 后再 enterText 无法重建输入
连接（第二口令写不进控制器）；保持焦点直接点 Connect（按钮在键盘上方可命中）。