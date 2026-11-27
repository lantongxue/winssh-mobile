#!/bin/sh
# WinSSH Rust 引擎自动编译入口（iOS Xcode script phase / Android Gradle 任务共用）。
#
# 用法：
#   scripts/build-rust.sh ios <target-triple>   # staticlib → rust/target/<triple>/release/
#   scripts/build-rust.sh android               # cargo-ndk → android/app/src/main/jniLibs/
#
# 工具链约定（docs/m0-device-walkthrough.md §0）：优先 rustup 工具链——本机
# Homebrew rust 与 rustup 并存时，iOS/Android 交叉 std 只在 rustup 侧；Xcode/Gradle
# 的 PATH 也不含 ~/.cargo/bin，这里显式补齐。cargo 增量编译保证无变更时秒级空转。
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-}"

PATH="$HOME/.cargo/bin:$PATH"
if command -v rustup >/dev/null 2>&1; then
    if rustc_path="$(rustup which rustc 2>/dev/null)" && [ -x "$rustc_path" ]; then
        toolchain_bin="$(dirname "$rustc_path")"
        PATH="$toolchain_bin:$PATH"
        export RUSTC="$toolchain_bin/rustc"
    fi
fi
export PATH

# 交叉目标 std 缺失时经 rustup 自动补齐（无 rustup 则给出明确错误）。
ensure_target() {
    target="$1"
    sysroot="$("${RUSTC:-rustc}" --print sysroot)"
    if [ ! -d "$sysroot/lib/rustlib/$target" ]; then
        if command -v rustup >/dev/null 2>&1; then
            echo "note: 安装交叉目标 std：rustup target add $target" >&2
            rustup target add "$target"
        else
            echo "error: 缺少目标 $target 的 std，且未找到 rustup；请安装 rustup 后重试" >&2
            exit 1
        fi
    fi
}

case "$MODE" in
ios)
    TARGET="${2:?usage: build-rust.sh ios <target-triple>}"
    ensure_target "$TARGET"
    cd "$ROOT/rust"
    exec cargo build --release --target "$TARGET"
    ;;
android)
    if ! command -v cargo-ndk >/dev/null 2>&1; then
        echo "error: 需要 cargo-ndk（cargo install cargo-ndk），见 docs/m0-device-walkthrough.md §0" >&2
        exit 1
    fi
    NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
    if [ -z "$NDK" ] || [ ! -d "$NDK" ]; then
        echo "error: 未找到 Android NDK（ANDROID_NDK_HOME 未设置或目录不存在）。" >&2
        echo "       安装：sdkmanager 'ndk;<flutter.ndkVersion>'；Gradle 构建时会自动注入路径。" >&2
        exit 1
    fi
    export ANDROID_NDK_HOME="$NDK"
    ensure_target aarch64-linux-android
    ensure_target armv7-linux-androideabi
    cd "$ROOT/rust"
    exec cargo ndk -t arm64-v8a -t armeabi-v7a -o "$ROOT/android/app/src/main/jniLibs" build --release
    ;;
*)
    echo "usage: $0 ios <target-triple> | android" >&2
    exit 2
    ;;
esac
