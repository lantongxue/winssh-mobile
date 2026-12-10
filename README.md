# winssh

WinSSH Pro 移动端（iOS / Android），纯 Flutter/Dart（dartssh2 + sqlite3 + pointycastle）。
包名 / Bundle ID：`net.winssh.app`。

- 项目规范：[CLAUDE.md](CLAUDE.md)
- 设计基线：[docs/design-v1.md](docs/design-v1.md) · 视觉稿：[docs/visual-v1.html](docs/visual-v1.html)
- 技术选型：[docs/tech-selection-v1.md](docs/tech-selection-v1.md)

## 开发

```bash
flutter pub get
# 编译 EasyTier Rust FFI 原生库（按需选择平台：macos / android / ios）
./tool/build_easytier_rust.sh macos
flutter run
```

### EasyTier 组网原生库构建（Rust）

EasyTier 组网核心位于 [rust/easytier_ffi](rust/easytier_ffi)，通过轻量 C-ABI (`dart:ffi`) 嵌入，支持 SOCKS5 用户态代理与双端系统 VPN（Android `VpnService` / iOS `NEPacketTunnelProvider`）：

```bash
# macOS 本地开发与测试（产出 build/easytier/libeasytier_ffi.dylib）
./tool/build_easytier_rust.sh macos

# Android 全架构 JNI 库（需 cargo-ndk 与 Android NDK，产出 android/app/src/main/jniLibs/）
./tool/build_easytier_rust.sh android

# iOS XCFramework（产出 ios/Frameworks/EasyTierFFI.xcframework 与 ios/Flutter/EasyTier.xcconfig）
./tool/build_easytier_rust.sh ios
```

> 依赖要求：Rust toolchain（`rustup`）、`protoc`（protobuf compiler）；Android 交叉编译另需 `cargo-ndk` 与 Android NDK；iOS TUN 扩展（`EasyTierTunnel`）需在 Xcode 配置含 Network Extension 权限的 Apple 开发者团队签名。

## 自动构建 APK（GitHub Actions）

工作流位于 [.github/workflows/build-apk.yml](.github/workflows/build-apk.yml)：

- 推送到 `main` 分支：自动构建通用包（universal）及按 ABI 拆分的 release APK（`arm64-v8a` / `armeabi-v7a` / `x86_64`）并上传为 Workflow Artifact。
- 推送 `v*` 标签（如 `v1.0.0`）：构建后自动创建 GitHub Release 并附带所有 APK 与 `SHA256SUMS.txt`（含 `-` 的标签自动标记为 Pre-release）。
- Pull Request（目标 `main`）：自动验证通用 release APK 构建。
- 手动触发（`workflow_dispatch`）：可在 Actions 页面选择 `release` / `debug` 及是否拆分 ABI。

### 正式签名（可选）

未配置签名密钥时，release 构建默认回退使用 debug 签名（可直接构建安装）。如需使用正式 Keystore 签名，在仓库 `Settings → Secrets and variables → Actions` 中添加以下 4 个 Secrets：

- `ANDROID_KEYSTORE_BASE64`：`.jks` / `.keystore` 文件的 Base64 编码（如 `base64 -i upload-keystore.jks | tr -d '\n'`）
- `ANDROID_KEYSTORE_PASSWORD`：Keystore 密码
- `ANDROID_KEY_ALIAS`：Key 别名
- `ANDROID_KEY_PASSWORD`：Key 密码