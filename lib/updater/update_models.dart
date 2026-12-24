/// 自动更新领域模型：用户偏好、接口产物、下载与校验状态。
///
/// 响应字段形状与桌面端 `winssh-pro/crates/winssh-updater` 及 `winssh-domain/src/update.rs`
/// 对齐，便于服务端 `/api/v1/mobile/update` 与桌面端 `/api/v1/update` 共享同一契约。
library;

import 'dart:convert';

/// 自动更新偏好，序列化为 JSON 存入 `settings` 表 `app.update_preferences` 键
/// （与桌面端 `update.preferences` 隔离，避免 `.wspbak` 互通恢复时两端的
/// `skipped_version` 互相覆盖）。
class UpdatePreferences {
  const UpdatePreferences({
    this.autoCheckUpdates = true,
    this.skippedVersion = '',
  });

  /// 启动及每 24 小时自动检查更新；默认开启。
  final bool autoCheckUpdates;

  /// 用户点过「跳过此版本」的版本号（不带 `v`，如 `0.0.2`）；空串表示未跳过。
  final String skippedVersion;

  static const UpdatePreferences defaults = UpdatePreferences();

  UpdatePreferences copyWith({
    bool? autoCheckUpdates,
    String? skippedVersion,
  }) {
    return UpdatePreferences(
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      skippedVersion: skippedVersion ?? this.skippedVersion,
    );
  }

  /// 编码为 `settings` 表存储值（字段名与桌面端 `UpdatePreferences` 同口径）。
  String encode() => jsonEncode({
    'auto_check_updates': autoCheckUpdates,
    'skipped_version': skippedVersion,
  });

  /// 从 `settings` 表读回；空串、损坏或字段缺失均安全回退到出厂默认值。
  static UpdatePreferences decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return defaults;
      final autoCheck = decoded['auto_check_updates'];
      final skipped = decoded['skipped_version'];
      return UpdatePreferences(
        autoCheckUpdates: autoCheck is bool ? autoCheck : true,
        skippedVersion: skipped is String ? _stripLeadingV(skipped.trim()) : '',
      );
    } catch (_) {
      return defaults;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is UpdatePreferences &&
      autoCheckUpdates == other.autoCheckUpdates &&
      skippedVersion == other.skippedVersion;

  @override
  int get hashCode => Object.hash(autoCheckUpdates, skippedVersion);
}

/// 接口返回的单个可下载产物（与桌面端 `ReleaseAsset` 同结构）。
class ReleaseAsset {
  const ReleaseAsset({
    required this.kind,
    required this.name,
    required this.url,
    required this.size,
    this.sha256 = '',
    this.signatureUrl = '',
  });

  /// 产物类型，如 `apk` / `apk-universal` / `appstore` / `testflight`。
  final String kind;
  final String name;
  final String url;
  final int size;

  /// 小写十六进制 SHA-256（兼容服务端透传 GitHub `sha256:...` 前缀，构造时归一化）。
  final String sha256;

  /// 可选 `.minisig` 签名地址；移动端当前校验 SHA-256 + Android 系统签名。
  final String signatureUrl;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      kind: (json['kind'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      size: (json['size'] as num? ?? 0).toInt(),
      sha256: normalizeSha256(json['sha256'] as String? ?? ''),
      signatureUrl: (json['signature_url'] as String? ?? '').trim(),
    );
  }

  /// 归一化 SHA-256 文本：去空白、去可选 `sha256:` 前缀、转小写。
  static String normalizeSha256(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.startsWith('sha256:')) {
      value = value.substring('sha256:'.length).trim();
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is ReleaseAsset &&
      kind == other.kind &&
      name == other.name &&
      url == other.url &&
      size == other.size &&
      sha256 == other.sha256 &&
      signatureUrl == other.signatureUrl;

  @override
  int get hashCode => Object.hash(kind, name, url, size, sha256, signatureUrl);
}

/// 检查接口返回的可用新版本信息。
class AvailableUpdate {
  const AvailableUpdate({
    required this.version,
    required this.notes,
    required this.publishedAt,
    required this.releaseUrl,
    this.asset,
    this.assets = const [],
  });

  /// 新版本号（不含前导 `v`，如 `0.0.2`）。
  final String version;

  /// 发版日志（Markdown 原文）。
  final String notes;
  final String publishedAt;

  /// 发布页 URL（用于「打开发布页」及 iOS 引导）。
  final String releaseUrl;

  /// 按当前平台/ABI 挑出的首选产物；iOS 或无适配包时可为 `null`。
  final ReleaseAsset? asset;

  /// 服务端返回的原始产物列表。
  final List<ReleaseAsset> assets;

  /// 打开外部链接的目标地址：若存在应用商店/TestFlight 链接则优先，否则用发布页。
  String get externalPageUrl {
    final a = asset;
    if (a != null &&
        (a.kind == 'appstore' || a.kind == 'testflight') &&
        a.url.isNotEmpty) {
      return a.url;
    }
    return releaseUrl;
  }

  @override
  bool operator ==(Object other) =>
      other is AvailableUpdate &&
      version == other.version &&
      notes == other.notes &&
      publishedAt == other.publishedAt &&
      releaseUrl == other.releaseUrl &&
      asset == other.asset;

  @override
  int get hashCode =>
      Object.hash(version, notes, publishedAt, releaseUrl, asset);
}

/// 一次更新下载与安装流程的阶段（与桌面端 `Phase` 对齐）。
enum UpdatePhase {
  idle,
  downloading,
  verifying,
  ready,
  installing,
  failed,
  manual,
}

/// 无法自动下载/安装而退化为手动操作的原因。
enum UpdateManualReason {
  /// iOS 不支持应用内安装更新包，引导至发布页/商店。
  iosPlatform,

  /// 当前发布没有适用于本机平台或 ABI 的安装包。
  noAsset,

  /// 产物缺少 SHA-256 校验和，拒绝自动安装未经校验的包。
  missingChecksum,

  /// Android 未授予「安装未知应用」权限。
  installPermissionDenied,

  /// 当前运行平台不支持应用内安装（如本地桌面调试运行）。
  unsupportedPlatform,
}

/// 进程级共享下载状态快照（关闭更新弹层后下载不中断，重新打开续看进度）。
class UpdateDownloadState {
  const UpdateDownloadState({
    this.phase = UpdatePhase.idle,
    this.version = '',
    this.downloaded = 0,
    this.total,
    this.speed = 0,
    this.packagePath,
    this.errorMessage,
    this.manualReason,
  });

  final UpdatePhase phase;
  final String version;
  final int downloaded;
  final int? total;

  /// 平均下载速度（字节/秒）。
  final int speed;

  /// 已下载并通过 SHA-256 校验的本地 APK 路径。
  final String? packagePath;
  final String? errorMessage;
  final UpdateManualReason? manualReason;

  static const UpdateDownloadState idle = UpdateDownloadState();

  /// 已完成比例 `0.0 ~ 1.0`；未知总大小时返回 `null`。
  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (downloaded / t).clamp(0.0, 1.0);
  }

  bool get isBusy =>
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.verifying ||
      phase == UpdatePhase.installing;

  UpdateDownloadState copyWith({
    UpdatePhase? phase,
    String? version,
    int? downloaded,
    int? total,
    bool clearTotal = false,
    int? speed,
    String? packagePath,
    bool clearPackagePath = false,
    String? errorMessage,
    bool clearError = false,
    UpdateManualReason? manualReason,
    bool clearManualReason = false,
  }) {
    return UpdateDownloadState(
      phase: phase ?? this.phase,
      version: version ?? this.version,
      downloaded: downloaded ?? this.downloaded,
      total: clearTotal ? null : (total ?? this.total),
      speed: speed ?? this.speed,
      packagePath: clearPackagePath ? null : (packagePath ?? this.packagePath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      manualReason: clearManualReason
          ? null
          : (manualReason ?? this.manualReason),
    );
  }
}

/// 当前运行的客户端版本与平台/ABI 信息（由原生通道读取）。
class AppRuntimeInfo {
  const AppRuntimeInfo({
    required this.version,
    this.buildNumber = '1',
    required this.os,
    required this.arch,
    this.supportedAbis = const [],
  });

  /// 应用语义化版本（如 `0.0.1` / `1.0.0`），不含 `+build`。
  final String version;
  final String buildNumber;

  /// 传给更新接口的 `os` 参数：`android` / `ios`（开发调试桌面端为对应 OS）。
  final String os;

  /// 传给更新接口的 `arch` 参数：`arm64` / `armv7` / `x64` / `x86`。
  final String arch;

  /// 设备原生支持的 ABI 优先级列表（Android `Build.SUPPORTED_ABIS`）。
  final List<String> supportedAbis;

  bool get isAndroid => os == 'android';
  bool get isIos => os == 'ios';

  /// 归一化架构标识，与服务端 `arch` 口径保持一致。
  static String normalizeArch(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'arm64-v8a':
      case 'arm64':
      case 'aarch64':
        return 'arm64';
      case 'armeabi-v7a':
      case 'armeabi':
      case 'armv7':
      case 'armv7a':
      case 'arm':
        return 'armv7';
      case 'x86_64':
      case 'x64':
      case 'amd64':
        return 'x64';
      case 'x86':
      case 'i386':
      case 'i686':
        return 'x86';
      default:
        return raw.trim().toLowerCase();
    }
  }
}

String _stripLeadingV(String value) {
  var result = value;
  while (result.startsWith('v')) {
    result = result.substring(1);
  }
  return result;
}
