/// 原生平台桥接：读取应用版本与 ABI、调起 Android APK 安装器、打开外部链接。
///
/// 通道名 `net.winssh.app/app_updater`：
/// - Android：`AppUpdaterPlugin.kt`（PackageManager / Build.SUPPORTED_ABIS /
///   REQUEST_INSTALL_PACKAGES / FileProvider + ACTION_VIEW）；
/// - iOS：`AppUpdaterBridge.swift`（Bundle version / UIApplication.shared.open）；
/// - 非移动端或测试环境：自动优雅回退，无需额外三方 pub 插件。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'update_models.dart';

/// 调起 Android 安装器的结果状态。
enum InstallLaunchStatus {
  /// 已成功拉起系统安装界面。
  launched,

  /// 用户拒绝或尚未开启「安装未知应用」权限。
  permissionDenied,

  /// 当前平台不支持直接安装 APK（例如 iOS / 桌面开发运行）。
  unsupported,

  /// 拉起安装器失败（文件不存在、FileProvider 异常等）。
  failed,
}

class InstallLaunchResult {
  const InstallLaunchResult(this.status, {this.message});

  final InstallLaunchStatus status;
  final String? message;
}

/// 自动更新所需的最小平台能力接口（便于单测 mock）。
abstract interface class UpdatePlatformBridge {
  Future<AppRuntimeInfo> getAppInfo();
  Future<InstallLaunchResult> installApk(String filePath);
  Future<bool> openUrl(String url);
}

/// 基于 MethodChannel 的默认实现。
class MethodChannelUpdatePlatformBridge implements UpdatePlatformBridge {
  const MethodChannelUpdatePlatformBridge({
    this._channel = const MethodChannel(channelName),
  });

  static const String channelName = 'net.winssh.app/app_updater';

  /// 编译期兜底版本（插件不可用或桌面端调试时使用，可用 `--dart-define=WINSSH_APP_VERSION=...` 覆盖）。
  static const String fallbackVersion = String.fromEnvironment(
    'WINSSH_APP_VERSION',
    defaultValue: '1.0.0',
  );

  final MethodChannel _channel;

  @override
  Future<AppRuntimeInfo> getAppInfo() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'getAppInfo',
        );
        if (raw != null) {
          final versionRaw = (raw['version'] as String? ?? '').trim();
          final version = _cleanVersion(
            versionRaw.isEmpty ? fallbackVersion : versionRaw,
          );
          final buildNumber = (raw['buildNumber'] as String? ?? '1').trim();
          final os = (raw['os'] as String? ?? _fallbackOs()).trim().toLowerCase();
          final abis = (raw['supportedAbis'] as List<dynamic>? ?? const [])
              .whereType<String>()
              .where((s) => s.trim().isNotEmpty)
              .toList(growable: false);
          final archRaw = (raw['arch'] as String? ?? '').trim();
          final arch = AppRuntimeInfo.normalizeArch(
            archRaw.isNotEmpty
                ? archRaw
                : (abis.isNotEmpty ? abis.first : _fallbackArch()),
          );
          return AppRuntimeInfo(
            version: version,
            buildNumber: buildNumber.isEmpty ? '1' : buildNumber,
            os: os,
            arch: arch,
            supportedAbis: abis,
          );
        }
      } on MissingPluginException {
        // 测试或未挂载原生引擎时退回兜底值。
      } on PlatformException {
        // 退回兜底值，保证关于页与检查逻辑不崩溃。
      }
    }
    return fallbackAppInfo();
  }

  /// 非原生环境（单测 / 桌面运行）的兜底运行时信息。
  static AppRuntimeInfo fallbackAppInfo() {
    final os = _fallbackOs();
    final arch = _fallbackArch();
    return AppRuntimeInfo(
      version: _cleanVersion(fallbackVersion),
      buildNumber: '1',
      os: os,
      arch: arch,
      supportedAbis: os == 'android' ? const ['arm64-v8a'] : const [],
    );
  }

  @override
  Future<InstallLaunchResult> installApk(String filePath) async {
    if (kIsWeb || !Platform.isAndroid) {
      return const InstallLaunchResult(InstallLaunchStatus.unsupported);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'installApk',
        {'path': filePath},
      );
      final status = (raw?['status'] as String? ?? '').trim();
      final message = raw?['message'] as String?;
      return switch (status) {
        'launched' => const InstallLaunchResult(InstallLaunchStatus.launched),
        'permission_denied' => InstallLaunchResult(
          InstallLaunchStatus.permissionDenied,
          message: message,
        ),
        'unsupported' => InstallLaunchResult(
          InstallLaunchStatus.unsupported,
          message: message,
        ),
        _ => InstallLaunchResult(
          InstallLaunchStatus.failed,
          message: message ?? 'Unable to launch APK installer',
        ),
      };
    } on MissingPluginException {
      return const InstallLaunchResult(InstallLaunchStatus.unsupported);
    } on PlatformException catch (e) {
      return InstallLaunchResult(
        InstallLaunchStatus.failed,
        message: e.message ?? e.code,
      );
    }
  }

  @override
  Future<bool> openUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return false;
    }
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final ok = await _channel.invokeMethod<bool>('openUrl', {
          'url': uri.toString(),
        });
        return ok ?? false;
      } on MissingPluginException {
        return false;
      } on PlatformException {
        return false;
      }
    }
    // 桌面调试运行时的外部浏览器打开兜底。
    try {
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', uri.toString()]);
        return true;
      }
      if (Platform.isMacOS) {
        final res = await Process.run('open', [uri.toString()]);
        return res.exitCode == 0;
      }
      if (Platform.isLinux) {
        final res = await Process.run('xdg-open', [uri.toString()]);
        return res.exitCode == 0;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  static String _cleanVersion(String raw) {
    var value = raw.trim();
    while (value.startsWith('v')) {
      value = value.substring(1);
    }
    final plus = value.indexOf('+');
    if (plus >= 0) {
      value = value.substring(0, plus);
    }
    return value.isEmpty ? '1.0.0' : value;
  }

  static String _fallbackOs() {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem.toLowerCase();
  }

  static String _fallbackArch() {
    final ver = Platform.version.toLowerCase();
    if (ver.contains('arm64') || ver.contains('aarch64')) return 'arm64';
    if (ver.contains('arm')) return 'armv7';
    if (ver.contains('x64') || ver.contains('x86_64')) return 'x64';
    if (ver.contains('ia32') || ver.contains('x86')) return 'x86';
    return 'arm64';
  }
}
