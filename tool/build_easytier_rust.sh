#!/usr/bin/env bash
# Cross-compile rust/easytier_ffi for macOS, Android (jniLibs), or iOS (XCFramework).
#
# Usage:
#   ./tool/build_easytier_rust.sh macos   [--debug|--release]
#   ./tool/build_easytier_rust.sh android [--debug|--release] [--abis arm64-v8a,armeabi-v7a,x86_64]
#   ./tool/build_easytier_rust.sh ios     [--debug|--release] [--device-only]

set -euo pipefail

# Prefer rustup toolchain over Homebrew single-target rustc for iOS/Android cross-compilation.
if [[ -x "${HOME}/.cargo/bin/cargo" ]]; then
  export PATH="${HOME}/.cargo/bin:${PATH}"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CRATE_DIR="$ROOT_DIR/rust/easytier_ffi"
MANIFEST="$CRATE_DIR/Cargo.toml"
INCLUDE_DIR="$CRATE_DIR/include"

PLATFORM="${1:-}"
shift || true

PROFILE="release"
ANDROID_ABIS="arm64-v8a,armeabi-v7a,x86_64"
IOS_DEVICE_ONLY="false"
OFFLINE="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      PROFILE="debug"
      shift
      ;;
    --release)
      PROFILE="release"
      shift
      ;;
    --abis)
      ANDROID_ABIS="${2:?--abis requires a comma-separated list}"
      shift 2
      ;;
    --device-only)
      IOS_DEVICE_ONLY="true"
      shift
      ;;
    --offline)
      OFFLINE="true"
      shift
      ;;
    -h|--help)
      sed -n '2,8p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$PLATFORM" ]]; then
  echo "Error: specify target platform (macos | android | ios)." >&2
  exit 1
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "Error: cargo not found. Install Rust via https://rustup.rs" >&2
  exit 1
fi

if ! command -v protoc >/dev/null 2>&1; then
  echo "Error: protoc not found (required by easytier prost-build). Install protobuf." >&2
  exit 1
fi

CARGO_PROFILE_ARGS=()
if [[ "$PROFILE" == "release" ]]; then
  CARGO_PROFILE_ARGS+=(--release)
fi
if [[ "$OFFLINE" == "true" ]]; then
  CARGO_PROFILE_ARGS+=(--offline)
fi

resolve_android_ndk() {
  if [[ -n "${ANDROID_NDK_HOME:-}" && -d "${ANDROID_NDK_HOME}" ]]; then
    export ANDROID_NDK_HOME
    return 0
  fi

  local sdk_candidates=()
  if [[ -n "${ANDROID_HOME:-}" ]]; then
    sdk_candidates+=("${ANDROID_HOME}")
  fi
  if [[ -n "${ANDROID_SDK_ROOT:-}" ]]; then
    sdk_candidates+=("${ANDROID_SDK_ROOT}")
  fi
  local local_props="$ROOT_DIR/android/local.properties"
  if [[ -f "$local_props" ]]; then
    local prop_sdk
    prop_sdk="$(awk -F= '/^sdk\.dir=/{print $2; exit}' "$local_props" | tr -d '\r')"
    if [[ -n "$prop_sdk" ]]; then
      sdk_candidates+=("$prop_sdk")
    fi
  fi
  sdk_candidates+=(
    "${HOME}/Library/Android/sdk"
    "/opt/homebrew/share/android-commandlinetools"
  )

  for sdk in "${sdk_candidates[@]}"; do
    if [[ -d "$sdk/ndk" ]]; then
      local latest
      latest="$(ls -1 "$sdk/ndk" 2>/dev/null | sort -V | tail -n 1 || true)"
      if [[ -n "$latest" && -d "$sdk/ndk/$latest" ]]; then
        export ANDROID_NDK_HOME="$sdk/ndk/$latest"
        export ANDROID_HOME="${ANDROID_HOME:-$sdk}"
        echo "==> Auto-detected ANDROID_NDK_HOME=$ANDROID_NDK_HOME"
        return 0
      fi
    fi
  done

  echo "Error: ANDROID_NDK_HOME not found. Export ANDROID_NDK_HOME=/path/to/ndk/<version>." >&2
  return 1
}

abi_to_rust_target() {
  case "$1" in
    arm64-v8a) echo "aarch64-linux-android" ;;
    armeabi-v7a) echo "armv7-linux-androideabi" ;;
    x86_64) echo "x86_64-linux-android" ;;
    x86) echo "i686-linux-android" ;;
    *) echo "" ;;
  esac
}

build_macos() {
  echo "==> Building easytier_ffi for macOS ($PROFILE)..."
  cargo build --manifest-path "$MANIFEST" ${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}

  local src="$CRATE_DIR/target/$PROFILE/libeasytier_ffi.dylib"
  mkdir -p "$ROOT_DIR/build/easytier" "$ROOT_DIR/macos/Frameworks"
  cp -f "$src" "$ROOT_DIR/build/easytier/libeasytier_ffi.dylib"
  cp -f "$src" "$ROOT_DIR/macos/Frameworks/libeasytier_ffi.dylib"
  if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -id "@rpath/libeasytier_ffi.dylib" "$ROOT_DIR/macos/Frameworks/libeasytier_ffi.dylib"
  fi
  ls -lh "$ROOT_DIR/build/easytier/libeasytier_ffi.dylib"
}

build_android() {
  echo "==> Building easytier_ffi for Android ($PROFILE · ABIs: $ANDROID_ABIS)..."
  if ! command -v cargo-ndk >/dev/null 2>&1; then
    echo "Error: cargo-ndk not found. Install via: cargo install --locked cargo-ndk" >&2
    exit 1
  fi

  resolve_android_ndk

  local jni_out="$ROOT_DIR/android/app/src/main/jniLibs"
  mkdir -p "$jni_out"

  local installed_targets=""
  if command -v rustup >/dev/null 2>&1; then
    installed_targets="$(rustup target list --installed)"
  fi

  local ndk_args=()
  local missing_targets=()
  IFS=',' read -r -a abi_list <<< "$ANDROID_ABIS"
  for abi in "${abi_list[@]}"; do
    ndk_args+=(-t "$abi")
    local target
    target="$(abi_to_rust_target "$abi")"
    if [[ -n "$target" && -n "$installed_targets" ]]; then
      if ! printf '%s\n' "$installed_targets" | grep -qx "$target"; then
        missing_targets+=("$target")
      fi
    fi
  done

  if [[ ${#missing_targets[@]} -gt 0 ]]; then
    echo "Error: missing Rust Android target(s): ${missing_targets[*]}" >&2
    echo "Install via: rustup target add ${missing_targets[*]}" >&2
    exit 1
  fi

  (
    cd "$CRATE_DIR"
    cargo ndk "${ndk_args[@]}" --platform 24 -o "$jni_out" build ${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}
  )

  echo "==> Android JNI libraries:"
  find "$jni_out" -name 'libeasytier_ffi.so' -exec ls -lh {} +
}

build_ios() {
  echo "==> Building easytier_ffi for iOS ($PROFILE)..."
  if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "Error: xcodebuild not found (macOS with Xcode required for iOS build)." >&2
    exit 1
  fi

  cargo build --manifest-path "$MANIFEST" --target aarch64-apple-ios ${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}
  local device_lib="$CRATE_DIR/target/aarch64-apple-ios/$PROFILE/libeasytier_ffi.a"

  local xcfw_dir="$ROOT_DIR/ios/Frameworks/EasyTierFFI.xcframework"
  rm -rf "$xcfw_dir"
  mkdir -p "$ROOT_DIR/ios/Frameworks"

  if [[ "$IOS_DEVICE_ONLY" == "true" ]]; then
    xcodebuild -create-xcframework \
      -library "$device_lib" -headers "$INCLUDE_DIR" \
      -output "$xcfw_dir"
  else
    cargo build --manifest-path "$MANIFEST" --target aarch64-apple-ios-sim ${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}
    local sim_arm64="$CRATE_DIR/target/aarch64-apple-ios-sim/$PROFILE/libeasytier_ffi.a"
    local sim_lib="$sim_arm64"

    if rustup target list --installed | grep -qx "x86_64-apple-ios"; then
      cargo build --manifest-path "$MANIFEST" --target x86_64-apple-ios ${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}
      local sim_x64="$CRATE_DIR/target/x86_64-apple-ios/$PROFILE/libeasytier_ffi.a"
      local fat_dir="$CRATE_DIR/target/ios-sim-universal/$PROFILE"
      mkdir -p "$fat_dir"
      lipo -create "$sim_arm64" "$sim_x64" -output "$fat_dir/libeasytier_ffi.a"
      sim_lib="$fat_dir/libeasytier_ffi.a"
    fi

    xcodebuild -create-xcframework \
      -library "$device_lib" -headers "$INCLUDE_DIR" \
      -library "$sim_lib" -headers "$INCLUDE_DIR" \
      -output "$xcfw_dir"
  fi

  # Generate optional xcconfig so Runner force-loads libeasytier_ffi.a for Dart DynamicLibrary.process()
  local sim_slice_dir
  sim_slice_dir="$(find "$xcfw_dir" -maxdepth 1 -type d -name 'ios-*-simulator' | head -n 1 || true)"
  local sim_slice_name="${sim_slice_dir##*/}"

  cat > "$ROOT_DIR/ios/Flutter/EasyTier.xcconfig" <<EOF
// Auto-generated by tool/build_easytier_rust.sh ios
OTHER_LDFLAGS[sdk=iphoneos*] = \$(inherited) -Wl,-force_load,\$(PROJECT_DIR)/Frameworks/EasyTierFFI.xcframework/ios-arm64/libeasytier_ffi.a -lresolv
EOF
  if [[ -n "$sim_slice_name" ]]; then
    cat >> "$ROOT_DIR/ios/Flutter/EasyTier.xcconfig" <<EOF
OTHER_LDFLAGS[sdk=iphonesimulator*] = \$(inherited) -Wl,-force_load,\$(PROJECT_DIR)/Frameworks/EasyTierFFI.xcframework/${sim_slice_name}/libeasytier_ffi.a -lresolv
EOF
  fi

  echo "==> Built $xcfw_dir and ios/Flutter/EasyTier.xcconfig"
}

case "$PLATFORM" in
  macos)
    build_macos
    ;;
  android)
    build_android
    ;;
  ios)
    build_ios
    ;;
  *)
    echo "Unsupported platform '$PLATFORM'. Use macos | android | ios." >&2
    exit 1
    ;;
esac
