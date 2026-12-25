/// 启动密码 / 应用锁核心数据模型、校验规则与纯函数（无 Flutter UI 依赖）。
library;

/// 启动密码类型：6 位 PIN 码 / 3×3 图案 / 自定义密码。
enum AppLockType {
  pin6('pin6'),
  pattern('pattern'),
  custom('custom');

  const AppLockType(this.storageValue);

  final String storageValue;

  static AppLockType fromStorage(String? raw) => switch (raw) {
    'pin6' => AppLockType.pin6,
    'pattern' => AppLockType.pattern,
    'custom' => AppLockType.custom,
    _ => AppLockType.pin6,
  };
}

/// 切后台后自动重新锁定的时机。
enum AppLockTimeout {
  /// 每次离开 App 再重新打开均需验证（默认）。
  immediate('immediate', Duration.zero),

  /// 离开超过 1 分钟后重新打开需验证。
  after1Min('after_1_min', Duration(minutes: 1)),

  /// 离开超过 5 分钟后重新打开需验证。
  after5Min('after_5_min', Duration(minutes: 5)),

  /// 仅冷启动重新打开 App 时验证。
  onLaunchOnly('on_launch_only', null);

  const AppLockTimeout(this.storageValue, this.gracePeriod);

  final String storageValue;

  /// 为 null 表示切后台回前台不自动锁定，仅进程冷启动锁定。
  final Duration? gracePeriod;

  static AppLockTimeout fromStorage(String? raw) => switch (raw) {
    'immediate' => AppLockTimeout.immediate,
    'after_1_min' => AppLockTimeout.after1Min,
    'after_5_min' => AppLockTimeout.after5Min,
    'on_launch_only' => AppLockTimeout.onLaunchOnly,
    _ => AppLockTimeout.immediate,
  };
}

/// 安全锁定规则常量：
/// - 连续失败 3 次触发锁定，首次冷却 30 分钟；
/// - 之后每再失败 1 次，冷却时间累加 30 分钟（第 4 次 60 分钟，第 5 次 90 分钟…）；
/// - 任意一次验证成功后失败计数与锁定状态清零。
abstract final class AppLockPolicy {
  static const int maxAttemptsBeforeLockout = 3;
  static const Duration baseCooldown = Duration(minutes: 30);
  static const Duration cooldownIncrement = Duration(minutes: 30);

  static const int pinLength = 6;
  static const int minPatternLength = 4;
  static const int minCustomPasswordLength = 4;
  static const int maxCustomPasswordLength = 64;

  /// 允许的系统时钟回拨容差（防止 NTP 微调误判为时钟篡改）。
  static const Duration clockSkewTolerance = Duration(minutes: 1);

  /// 根据累计失败次数计算本次应触发的冷却时长：
  /// - `< 3` 次：不锁定（[Duration.zero]）
  /// - `3` 次：30 分钟
  /// - `4` 次：60 分钟
  /// - `5` 次：90 分钟
  /// - `n` 次（`n >= 3`）：`(n - 2) * 30` 分钟
  static Duration cooldownForFailures(int failedAttempts) {
    if (failedAttempts < maxAttemptsBeforeLockout) {
      return Duration.zero;
    }
    final extraFailures = failedAttempts - maxAttemptsBeforeLockout;
    return baseCooldown + cooldownIncrement * extraFailures;
  }

  /// 计算下一次失败将触发的冷却时长（用于 UI 提示）。
  static Duration nextCooldownAfter(int failedAttempts) =>
      cooldownForFailures(failedAttempts + 1);

  /// 距离首次触发锁定还剩多少次尝试机会（已达或超过阈值时返回 0）。
  static int remainingAttemptsBeforeLockout(int failedAttempts) {
    final left = maxAttemptsBeforeLockout - failedAttempts;
    return left > 0 ? left : 0;
  }
}

/// 持久化到本地存储的应用锁状态快照。
class AppLockSnapshot {
  const AppLockSnapshot({
    this.enabled = false,
    this.type = AppLockType.pin6,
    this.secretHash = '',
    this.biometricEnabled = false,
    this.timeout = AppLockTimeout.immediate,
    this.showPatternTrail = true,
    this.failedAttempts = 0,
    this.lockedAtEpochMs,
    this.lockedUntilEpochMs,
  });

  static const AppLockSnapshot empty = AppLockSnapshot();

  final bool enabled;
  final AppLockType type;
  final String secretHash;
  final bool biometricEnabled;
  final AppLockTimeout timeout;
  final bool showPatternTrail;
  final int failedAttempts;
  final int? lockedAtEpochMs;
  final int? lockedUntilEpochMs;

  bool get isConfigured => enabled && secretHash.isNotEmpty;

  AppLockSnapshot copyWith({
    bool? enabled,
    AppLockType? type,
    String? secretHash,
    bool? biometricEnabled,
    AppLockTimeout? timeout,
    bool? showPatternTrail,
    int? failedAttempts,
    int? lockedAtEpochMs,
    bool clearLockedAt = false,
    int? lockedUntilEpochMs,
    bool clearLockedUntil = false,
  }) {
    return AppLockSnapshot(
      enabled: enabled ?? this.enabled,
      type: type ?? this.type,
      secretHash: secretHash ?? this.secretHash,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      timeout: timeout ?? this.timeout,
      showPatternTrail: showPatternTrail ?? this.showPatternTrail,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      lockedAtEpochMs: clearLockedAt
          ? null
          : (lockedAtEpochMs ?? this.lockedAtEpochMs),
      lockedUntilEpochMs: clearLockedUntil
          ? null
          : (lockedUntilEpochMs ?? this.lockedUntilEpochMs),
    );
  }
}

/// 密码格式校验结果。
enum SecretValidationError {
  pinNotSixDigits,
  patternTooShort,
  patternInvalid,
  customEmpty,
  customTooShort,
  customTooLong,
}

/// 单次启动密码验证的结果。
enum AppLockVerifyStatus {
  /// 验证通过（失败计数已清零）。
  success,

  /// 输入格式不完整（如图案少于 4 点、密码为空），不计入失败次数。
  invalidInput,

  /// 密码错误但尚未达到锁定阈值（或尚未锁定）。
  wrongSecret,

  /// 已处于锁定状态或本次失败刚触发锁定。
  lockedOut,
}

class AppLockVerifyResult {
  const AppLockVerifyResult({
    required this.status,
    this.validationError,
    this.failedAttempts = 0,
    this.remainingAttempts = 0,
    this.lockoutRemaining = Duration.zero,
    this.lockedUntil,
    this.cooldownDuration = Duration.zero,
  });

  final AppLockVerifyStatus status;
  final SecretValidationError? validationError;
  final int failedAttempts;
  final int remainingAttempts;
  final Duration lockoutRemaining;
  final DateTime? lockedUntil;
  final Duration cooldownDuration;

  bool get isSuccess => status == AppLockVerifyStatus.success;
  bool get isLockedOut => status == AppLockVerifyStatus.lockedOut;
}

/// 校验用户输入是否满足对应密码类型的格式要求。
SecretValidationError? validateAppLockSecret(AppLockType type, String secret) {
  switch (type) {
    case AppLockType.pin6:
      if (!RegExp(r'^\d{6}$').hasMatch(secret)) {
        return SecretValidationError.pinNotSixDigits;
      }
      return null;
    case AppLockType.pattern:
      final nodes = parsePatternNodes(secret);
      if (nodes == null) return SecretValidationError.patternInvalid;
      if (nodes.length < AppLockPolicy.minPatternLength) {
        return SecretValidationError.patternTooShort;
      }
      return null;
    case AppLockType.custom:
      if (secret.isEmpty) return SecretValidationError.customEmpty;
      if (secret.length < AppLockPolicy.minCustomPasswordLength) {
        return SecretValidationError.customTooShort;
      }
      if (secret.length > AppLockPolicy.maxCustomPasswordLength) {
        return SecretValidationError.customTooLong;
      }
      return null;
  }
}

/// 将 3×3 图案节点序列编码为稳定规范串（例如 `0-1-2-5-8`）。
String encodePatternNodes(List<int> nodes) => nodes.join('-');

/// 解析规范图案串；非法节点或重复节点返回 null。
List<int>? parsePatternNodes(String raw) {
  if (raw.isEmpty) return const [];
  final parts = raw.split('-');
  final result = <int>[];
  final seen = <int>{};
  for (final part in parts) {
    final value = int.tryParse(part);
    if (value == null || value < 0 || value > 8 || !seen.add(value)) {
      return null;
    }
    result.add(value);
  }
  return result;
}

/// 3×3 九宫格连线中点补齐：当用户从 [from] 直接滑向 [to] 且两者之间存在
/// 共线中点（如 0→2 经 1、0→8 经 4、2→6 经 4）时，返回该中点索引；否则返回 null。
int? resolvePatternIntermediateNode(int from, int to) {
  if (from < 0 || from > 8 || to < 0 || to > 8 || from == to) return null;
  final r1 = from ~/ 3;
  final c1 = from % 3;
  final r2 = to ~/ 3;
  final c2 = to % 3;
  final dr = r2 - r1;
  final dc = c2 - c1;
  if (dr.isEven && dc.isEven) {
    final midR = (r1 + r2) ~/ 2;
    final midC = (c1 + c2) ~/ 2;
    return midR * 3 + midC;
  }
  return null;
}

/// 格式化冷却倒计时：不足 1 小时为 `MM:SS`，达到或超过 1 小时为 `HH:MM:SS`。
/// 非零剩余时长向上取整到整秒，避免尚未解禁前短暂显示 `00:00`。
String formatLockoutCountdown(Duration duration) {
  final ms = duration.inMilliseconds;
  final totalSeconds = ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final hh = hours.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
  return '$mm:$ss';
}
