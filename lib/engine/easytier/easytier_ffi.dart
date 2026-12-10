/// `rust/easytier_ffi` 的 `dart:ffi` C-ABI 绑定（零 codegen，Android/iOS/macOS 同源）。
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _FreeStringNative = Void Function(Pointer<Utf8>);
typedef _FreeStringDart = void Function(Pointer<Utf8>);

typedef _LastErrorNative = Pointer<Utf8> Function();
typedef _LastErrorDart = Pointer<Utf8> Function();

typedef _VersionNative = Pointer<Utf8> Function();
typedef _VersionDart = Pointer<Utf8> Function();

typedef _BuildConfigTomlNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _BuildConfigTomlDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _ParseConfigNative = Int32 Function(Pointer<Utf8>);
typedef _ParseConfigDart = int Function(Pointer<Utf8>);

typedef _StartInstanceNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _StartInstanceDart = int Function(Pointer<Utf8>, Pointer<Utf8>);

typedef _StopInstanceNative = Int32 Function(Pointer<Utf8>);
typedef _StopInstanceDart = int Function(Pointer<Utf8>);

typedef _RetainInstancesNative = Int32 Function(Pointer<Utf8>);
typedef _RetainInstancesDart = int Function(Pointer<Utf8>);

typedef _SetTunFdNative = Int32 Function(Pointer<Utf8>, Int32);
typedef _SetTunFdDart = int Function(Pointer<Utf8>, int);

typedef _CollectNetworkInfosNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CollectNetworkInfosDart = Pointer<Utf8> Function(Pointer<Utf8>);

class EasyTierFfiException implements Exception {
  const EasyTierFfiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 动态/静态加载 `libeasytier_ffi` 并提供内存安全的 Dart 封装。
class EasyTierFfi {
  EasyTierFfi._(DynamicLibrary lib)
    : _freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
        'et_free_string',
      ),
      _lastError = lib.lookupFunction<_LastErrorNative, _LastErrorDart>(
        'et_last_error',
      ),
      _version = lib.lookupFunction<_VersionNative, _VersionDart>('et_version'),
      _buildConfigToml = lib
          .lookupFunction<_BuildConfigTomlNative, _BuildConfigTomlDart>(
            'et_build_config_toml',
          ),
      _parseConfig = lib.lookupFunction<_ParseConfigNative, _ParseConfigDart>(
        'et_parse_config',
      ),
      _startInstance = lib
          .lookupFunction<_StartInstanceNative, _StartInstanceDart>(
            'et_start_instance',
          ),
      _stopInstance = lib
          .lookupFunction<_StopInstanceNative, _StopInstanceDart>(
            'et_stop_instance',
          ),
      _retainInstances = lib
          .lookupFunction<_RetainInstancesNative, _RetainInstancesDart>(
            'et_retain_instances',
          ),
      _setTunFd = lib.lookupFunction<_SetTunFdNative, _SetTunFdDart>(
        'et_set_tun_fd',
      ),
      _collectNetworkInfos = lib
          .lookupFunction<_CollectNetworkInfosNative, _CollectNetworkInfosDart>(
            'et_collect_network_infos',
          );

  final _FreeStringDart _freeString;
  final _LastErrorDart _lastError;
  final _VersionDart _version;
  final _BuildConfigTomlDart _buildConfigToml;
  final _ParseConfigDart _parseConfig;
  final _StartInstanceDart _startInstance;
  final _StopInstanceDart _stopInstance;
  final _RetainInstancesDart _retainInstances;
  final _SetTunFdDart _setTunFd;
  final _CollectNetworkInfosDart _collectNetworkInfos;

  static EasyTierFfi? _cached;
  static bool _attempted = false;

  /// 尝试按平台规则加载 `libeasytier_ffi`；当前环境未打包原生库时返回 null。
  static EasyTierFfi? tryLoad({String? overridePath}) {
    if (overridePath != null && overridePath.isNotEmpty) {
      return EasyTierFfi._(DynamicLibrary.open(overridePath));
    }
    if (_attempted) return _cached;
    _attempted = true;
    final lib = _openPlatformLibrary();
    if (lib == null) return null;
    try {
      _cached = EasyTierFfi._(lib);
      return _cached;
    } catch (_) {
      return null;
    }
  }

  static DynamicLibrary? _openPlatformLibrary() {
    final envPath = Platform.environment['WINSSH_EASYTIER_LIB'];
    if (envPath != null && envPath.isNotEmpty && File(envPath).existsSync()) {
      try {
        return DynamicLibrary.open(envPath);
      } catch (_) {}
    }

    if (Platform.isIOS) {
      // iOS 静态链接进 Runner / EasyTierFFI.xcframework：优先 process()，再回退动态 framework。
      try {
        final proc = DynamicLibrary.process();
        proc.lookup<NativeFunction<_VersionNative>>('et_version');
        return proc;
      } catch (_) {}
      try {
        return DynamicLibrary.open('EasyTierFFI.framework/EasyTierFFI');
      } catch (_) {
        return null;
      }
    }

    if (Platform.isAndroid) {
      try {
        return DynamicLibrary.open('libeasytier_ffi.so');
      } catch (_) {
        return null;
      }
    }

    if (Platform.isMacOS) {
      final candidates = <String>[
        'libeasytier_ffi.dylib',
        'EasyTierFFI.framework/EasyTierFFI',
        '${Directory.current.path}/build/easytier/libeasytier_ffi.dylib',
        '${Directory.current.path}/rust/easytier_ffi/target/release/libeasytier_ffi.dylib',
        '${Directory.current.path}/rust/easytier_ffi/target/debug/libeasytier_ffi.dylib',
      ];
      for (final path in candidates) {
        try {
          return DynamicLibrary.open(path);
        } catch (_) {}
      }
      return null;
    }

    if (Platform.isLinux) {
      for (final path in [
        'libeasytier_ffi.so',
        '${Directory.current.path}/rust/easytier_ffi/target/release/libeasytier_ffi.so',
        '${Directory.current.path}/rust/easytier_ffi/target/debug/libeasytier_ffi.so',
      ]) {
        try {
          return DynamicLibrary.open(path);
        } catch (_) {}
      }
      return null;
    }

    if (Platform.isWindows) {
      try {
        return DynamicLibrary.open('easytier_ffi.dll');
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  String _takeOwnedString(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return '';
    try {
      return ptr.toDartString();
    } finally {
      _freeString(ptr);
    }
  }

  String _readLastError(String fallback) {
    final ptr = _lastError();
    if (ptr == nullptr) return fallback;
    final msg = _takeOwnedString(ptr);
    return msg.isEmpty ? fallback : msg;
  }

  String version() => _takeOwnedString(_version());

  String buildConfigToml(String configJson) {
    final cJson = configJson.toNativeUtf8();
    try {
      final resPtr = _buildConfigToml(cJson);
      if (resPtr == nullptr) {
        throw EasyTierFfiException(_readLastError('生成 EasyTier 配置失败'));
      }
      return _takeOwnedString(resPtr);
    } finally {
      calloc.free(cJson);
    }
  }

  void parseConfig(String configToml) {
    final cToml = configToml.toNativeUtf8();
    try {
      final rc = _parseConfig(cToml);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('EasyTier 配置校验失败'));
      }
    } finally {
      calloc.free(cToml);
    }
  }

  void startInstance(String instanceId, String configToml) {
    final cId = instanceId.toNativeUtf8();
    final cToml = configToml.toNativeUtf8();
    try {
      final rc = _startInstance(cId, cToml);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('启动 EasyTier 实例失败'));
      }
    } finally {
      calloc.free(cId);
      calloc.free(cToml);
    }
  }

  void stopInstance(String instanceId) {
    final cId = instanceId.toNativeUtf8();
    try {
      final rc = _stopInstance(cId);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('停止 EasyTier 实例失败'));
      }
    } finally {
      calloc.free(cId);
    }
  }

  void retainInstances(List<String> keepIds) {
    if (keepIds.isEmpty) {
      final rc = _retainInstances(nullptr);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('停止 EasyTier 实例失败'));
      }
      return;
    }
    final cJson = jsonEncode(keepIds).toNativeUtf8();
    try {
      final rc = _retainInstances(cJson);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('更新 EasyTier 实例列表失败'));
      }
    } finally {
      calloc.free(cJson);
    }
  }

  void setTunFd(String instanceId, int fd) {
    final cId = instanceId.toNativeUtf8();
    try {
      final rc = _setTunFd(cId, fd);
      if (rc != 0) {
        throw EasyTierFfiException(_readLastError('绑定 TUN 文件描述符失败'));
      }
    } finally {
      calloc.free(cId);
    }
  }

  Map<String, dynamic> collectNetworkInfosRaw({String? instanceId}) {
    final Pointer<Utf8> cId = (instanceId == null || instanceId.isEmpty)
        ? nullptr
        : instanceId.toNativeUtf8();
    try {
      final resPtr = _collectNetworkInfos(cId);
      if (resPtr == nullptr) {
        throw EasyTierFfiException(_readLastError('获取 EasyTier 运行状态失败'));
      }
      final raw = _takeOwnedString(resPtr);
      if (raw.isEmpty) return const {'instances': <String, dynamic>{}};
      return jsonDecode(raw) as Map<String, dynamic>;
    } finally {
      if (cId != nullptr) calloc.free(cId);
    }
  }
}
