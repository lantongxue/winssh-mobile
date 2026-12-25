import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../security/app_lock_crypto.dart';
import '../security/app_lock_models.dart';
import '../security/app_lock_storage.dart';
import '../security/biometric_auth.dart';

typedef AppLockClock = DateTime Function();

/// 全局启动密码 / 应用锁控制器（永久存活）。
///
/// 职责：
/// - 管理 6 位 PIN / 图案 / 自定义密码的哈希落盘与校验；
/// - 维护安全冷却机制：连续失败 3 次锁定 30 分钟，之后每再失败 1 次追加 30 分钟，
///   重启 App / 修改系统时钟回拨均不可绕过，验证成功后清零；
/// - 协调生物识别（指纹 / Face ID）与生命周期自动重新锁定。
class AppLockController extends GetxController with WidgetsBindingObserver {
  AppLockController({
    AppLockStorage? storage,
    BiometricAuthBridge? biometricBridge,
    AppLockCrypto? crypto,
    AppLockClock? clock,
    AppLockSnapshot? initialSnapshot,
  }) : _storage = storage ?? const SharedPreferencesAppLockStorage(),
       _biometricBridge =
           biometricBridge ?? const MethodChannelBiometricAuthBridge(),
       _crypto = crypto ?? const AppLockCrypto(),
       _clock = clock ?? DateTime.now,
       _hasInitialSnapshot = initialSnapshot != null {
    if (initialSnapshot != null) {
      _applySnapshot(initialSnapshot, lockIfEnabled: true);
      loaded.value = true;
    }
  }

  final AppLockStorage _storage;
  final BiometricAuthBridge _biometricBridge;
  final AppLockCrypto _crypto;
  final AppLockClock _clock;
  final bool _hasInitialSnapshot;

  AppLockSnapshot _snapshot = AppLockSnapshot.empty;
  DateTime? _backgroundedAt;
  Timer? _cooldownTimer;
  bool _biometricInFlight = false;
  bool _pendingResumePrompt = false;

  /// 是否已启用启动密码。
  final enabled = false.obs;

  /// 当前生效的启动密码类型。
  final lockType = AppLockType.pin6.obs;

  /// 是否启用生物识别快捷解锁。
  final biometricEnabled = false.obs;

  /// 切后台后重新打开的自动锁定策略。
  final timeout = AppLockTimeout.immediate.obs;

  /// 图案模式下解锁页是否显示连线轨迹。
  final showPatternTrail = true.obs;

  /// 当前是否正处于锁定拦截态（覆盖整个 App）。
  final isLocked = false.obs;

  /// 累计连续验证失败次数（成功后清零，锁定到期不清零）。
  final failedAttempts = 0.obs;

  /// 当前安全冷却截止时刻（未在冷却期时为 null）。
  final lockedUntil = Rxn<DateTime>();

  /// 当前安全冷却剩余时长（精确到秒级刷新）。
  final lockoutRemaining = Duration.zero.obs;

  /// 设备生物识别能力。
  final biometricAvailability = BiometricAvailability.unavailable.obs;

  /// 是否正在进行系统生物识别弹窗交互。
  final biometricAuthenticating = false.obs;

  /// 本地存储是否已完成初始化加载。
  final loaded = false.obs;

  /// 每次进入锁定态递增，供锁屏 UI 重置输入并按需触发单次自动生物识别。
  final lockEpoch = 0.obs;

  bool get isLockedOut {
    final until = lockedUntil.value;
    if (until == null) return false;
    return until.isAfter(_clock());
  }

  bool get canUseBiometrics =>
      enabled.value &&
      biometricEnabled.value &&
      biometricAvailability.value.canAuthenticate &&
      !isLockedOut;

  int get remainingAttemptsBeforeLockout =>
      AppLockPolicy.remainingAttemptsBeforeLockout(failedAttempts.value);

  Duration get nextFailureCooldown =>
      AppLockPolicy.nextCooldownAfter(failedAttempts.value);

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    if (!_hasInitialSnapshot) {
      unawaited(load());
    }
    unawaited(refreshBiometricAvailability());
  }

  @override
  void onClose() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  /// 从本地持久化重新加载状态。
  Future<void> load() async {
    final snap = await _storage.load();
    _applySnapshot(snap, lockIfEnabled: true);
    loaded.value = true;
  }

  /// 重新检测系统生物识别硬件与录入状态。
  Future<BiometricAvailability> refreshBiometricAvailability() async {
    final avail = await _biometricBridge.checkAvailability();
    biometricAvailability.value = avail;
    return avail;
  }

  /// 配置或更换启动密码（调用前在修改场景须先验证当前密码）。
  Future<void> configureLock({
    required AppLockType type,
    required String secret,
    bool? enableBiometric,
  }) async {
    final validation = validateAppLockSecret(type, secret);
    if (validation != null) {
      throw ArgumentError('Invalid app lock secret: $validation');
    }
    final hash = _crypto.hashSecret(type, secret);
    final nextBiometric = enableBiometric ?? biometricEnabled.value;
    final next = _snapshot.copyWith(
      enabled: true,
      type: type,
      secretHash: hash,
      biometricEnabled: nextBiometric,
      failedAttempts: 0,
      clearLockedAt: true,
      clearLockedUntil: true,
    );
    await _commitSnapshot(next);
    _stopCooldownTimer();
    isLocked.value = false;
  }

  /// 关闭启动密码并清理本地哈希与失败计数（调用前须先完成身份验证）。
  Future<void> disableLock() async {
    _stopCooldownTimer();
    _backgroundedAt = null;
    _snapshot = AppLockSnapshot.empty;
    enabled.value = false;
    lockType.value = AppLockType.pin6;
    biometricEnabled.value = false;
    timeout.value = AppLockTimeout.immediate;
    showPatternTrail.value = true;
    failedAttempts.value = 0;
    lockedUntil.value = null;
    lockoutRemaining.value = Duration.zero;
    isLocked.value = false;
    await _storage.clear();
  }

  Future<void> setBiometricEnabled(bool value) async {
    if (!enabled.value) return;
    final next = _snapshot.copyWith(biometricEnabled: value);
    await _commitSnapshot(next);
  }

  Future<void> setTimeout(AppLockTimeout value) async {
    if (!enabled.value) return;
    final next = _snapshot.copyWith(timeout: value);
    await _commitSnapshot(next);
  }

  Future<void> setShowPatternTrail(bool value) async {
    if (!enabled.value) return;
    final next = _snapshot.copyWith(showPatternTrail: value);
    await _commitSnapshot(next);
  }

  /// 立即锁定应用（需已开启启动密码）。
  /// 手动立即锁定时不自动弹窗触发 Face ID，避免刚锁屏瞬间被自己面容立刻解开。
  void lockNow() {
    if (!enabled.value) return;
    _lockInternal(triggerBiometricPrompt: false);
  }

  /// 校验用户输入的启动密码（支持 6 位 PIN / 图案 / 自定义密码）。
  ///
  /// - 若当前处于安全冷却期，直接返回 [AppLockVerifyStatus.lockedOut]，不重复累加失败次数；
  /// - 格式不完整（如 PIN 不足 6 位、图案少于 4 点、自定义密码为空）返回
  ///   [AppLockVerifyStatus.invalidInput]，不计入失败次数；
  /// - 验证失败累加计数：第 3 次锁定 30 分钟，之后每失败 1 次加 30 分钟冷却；
  /// - 验证成功清零失败计数，并在 [unlockApp] 为 true 时解除应用锁屏。
  Future<AppLockVerifyResult> verifySecret(
    String secret, {
    bool unlockApp = false,
  }) async {
    if (!enabled.value) {
      if (unlockApp) isLocked.value = false;
      return const AppLockVerifyResult(status: AppLockVerifyStatus.success);
    }

    await refreshLockout();
    if (isLockedOut) {
      return AppLockVerifyResult(
        status: AppLockVerifyStatus.lockedOut,
        failedAttempts: failedAttempts.value,
        remainingAttempts: 0,
        lockoutRemaining: lockoutRemaining.value,
        lockedUntil: lockedUntil.value,
        cooldownDuration: AppLockPolicy.cooldownForFailures(
          failedAttempts.value,
        ),
      );
    }

    // 校验输入完整性（自定义密码验证阶段仅拦空串，不以最短长度过滤，避免泄露长度约束）。
    final validationError = _validateForVerify(lockType.value, secret);
    if (validationError != null) {
      return AppLockVerifyResult(
        status: AppLockVerifyStatus.invalidInput,
        validationError: validationError,
        failedAttempts: failedAttempts.value,
        remainingAttempts: remainingAttemptsBeforeLockout,
      );
    }

    final matched = _crypto.verifySecret(
      lockType.value,
      secret,
      _snapshot.secretHash,
    );
    if (matched) {
      await _resetFailures(unlockApp: unlockApp);
      return const AppLockVerifyResult(status: AppLockVerifyStatus.success);
    }

    return _recordFailure();
  }

  /// 调起系统生物识别验证（指纹 / Face ID）。
  ///
  /// 冷却锁定期内拒绝调用生物识别；用户主动取消不计失败次数；
  /// 若系统明确回报验证失败或生物识别锁定，则纳入同一安全失败计数策略。
  Future<BiometricAuthResult> authenticateWithBiometrics({
    required String title,
    required String subtitle,
    required String cancelLabel,
    bool unlockApp = false,
    bool countFailure = true,
  }) async {
    await refreshLockout();
    if (isLockedOut) {
      return const BiometricAuthResult(BiometricAuthStatus.lockout);
    }
    if (_biometricInFlight) {
      return const BiometricAuthResult(BiometricAuthStatus.canceled);
    }

    _biometricInFlight = true;
    biometricAuthenticating.value = true;
    try {
      final result = await _biometricBridge.authenticate(
        title: title,
        subtitle: subtitle,
        cancelLabel: cancelLabel,
      );
      if (result.isSuccess) {
        await _resetFailures(unlockApp: unlockApp);
      } else if (countFailure &&
          (result.status == BiometricAuthStatus.failed ||
              result.status == BiometricAuthStatus.lockout)) {
        await _recordFailure();
      }
      return result;
    } finally {
      _biometricInFlight = false;
      biometricAuthenticating.value = false;
      _backgroundedAt = null;
    }
  }

  /// 刷新冷却倒计时（含系统时钟回拨保护与到期自动解禁）。
  Future<void> refreshLockout() async {
    final untilMs = _snapshot.lockedUntilEpochMs;
    if (untilMs == null) {
      lockedUntil.value = null;
      lockoutRemaining.value = Duration.zero;
      _stopCooldownTimer();
      return;
    }

    final now = _clock();
    var until = DateTime.fromMillisecondsSinceEpoch(untilMs);
    final lockedAtMs = _snapshot.lockedAtEpochMs;

    // 抗时钟回拨：若当前时间早于锁定起始时刻超过容差，则按剩余应锁时长顺延重锚，
    // 防止通过把系统时间往前调来绕过 30 分钟冷却。
    if (lockedAtMs != null) {
      final lockedAt = DateTime.fromMillisecondsSinceEpoch(lockedAtMs);
      if (now.isBefore(lockedAt.subtract(AppLockPolicy.clockSkewTolerance))) {
        final duration = until.difference(lockedAt);
        final clamped = duration > Duration.zero
            ? duration
            : AppLockPolicy.cooldownForFailures(_snapshot.failedAttempts);
        until = now.add(clamped);
        final reanchored = _snapshot.copyWith(
          lockedAtEpochMs: now.millisecondsSinceEpoch,
          lockedUntilEpochMs: until.millisecondsSinceEpoch,
        );
        await _commitSnapshot(reanchored);
      }
    }

    final remaining = until.difference(now);
    if (remaining > Duration.zero) {
      lockedUntil.value = until;
      lockoutRemaining.value = remaining;
      _ensureCooldownTimer();
      return;
    }

    // 冷却结束：解除当前锁定时间窗，但保留 failedAttempts（直至成功解锁才清零），
    // 确保下一次继续输错会按 +30 分钟阶梯递增冷却。
    _stopCooldownTimer();
    lockedUntil.value = null;
    lockoutRemaining.value = Duration.zero;
    if (_snapshot.lockedUntilEpochMs != null ||
        _snapshot.lockedAtEpochMs != null) {
      final cleared = _snapshot.copyWith(
        clearLockedAt: true,
        clearLockedUntil: true,
      );
      await _commitSnapshot(cleared);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled.value) return;
    if (_biometricInFlight) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt ??= _clock();
      if (timeout.value == AppLockTimeout.immediate && !isLocked.value) {
        // 退入后台瞬间先落锁遮挡内容（防多任务快照泄露），待真正回到前台再触发自动生物识别。
        _lockInternal(triggerBiometricPrompt: false);
        _pendingResumePrompt = true;
      } else if (isLocked.value) {
        _pendingResumePrompt = true;
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      unawaited(refreshLockout());
      unawaited(refreshBiometricAvailability());
      final leftAt = _backgroundedAt;
      final shouldPromptOnResume = _pendingResumePrompt;
      _backgroundedAt = null;
      _pendingResumePrompt = false;

      if (isLocked.value) {
        if (shouldPromptOnResume) {
          lockEpoch.value++;
        }
        return;
      }
      if (leftAt != null) {
        final grace = timeout.value.gracePeriod;
        if (grace != null) {
          final elapsed = _clock().difference(leftAt);
          if (elapsed.isNegative || elapsed >= grace) {
            _lockInternal(triggerBiometricPrompt: true);
          }
        }
      }
    }
  }

  // ── 内部实现 ────────────────────────────────────────────────

  void _applySnapshot(AppLockSnapshot snap, {required bool lockIfEnabled}) {
    _snapshot = snap;
    enabled.value = snap.isConfigured;
    lockType.value = snap.type;
    biometricEnabled.value = snap.biometricEnabled;
    timeout.value = snap.timeout;
    showPatternTrail.value = snap.showPatternTrail;
    failedAttempts.value = snap.failedAttempts;

    if (snap.isConfigured && lockIfEnabled) {
      _lockInternal(triggerBiometricPrompt: true);
    } else if (!snap.isConfigured) {
      isLocked.value = false;
    }

    _syncLockoutSync();
  }

  void _syncLockoutSync() {
    final untilMs = _snapshot.lockedUntilEpochMs;
    if (untilMs == null) {
      lockedUntil.value = null;
      lockoutRemaining.value = Duration.zero;
      _stopCooldownTimer();
      return;
    }
    final now = _clock();
    final until = DateTime.fromMillisecondsSinceEpoch(untilMs);
    final lockedAtMs = _snapshot.lockedAtEpochMs;
    if (lockedAtMs != null) {
      final lockedAt = DateTime.fromMillisecondsSinceEpoch(lockedAtMs);
      if (now.isBefore(lockedAt.subtract(AppLockPolicy.clockSkewTolerance))) {
        unawaited(refreshLockout());
        final duration = until.difference(lockedAt);
        final clamped = duration > Duration.zero
            ? duration
            : AppLockPolicy.cooldownForFailures(_snapshot.failedAttempts);
        lockedUntil.value = now.add(clamped);
        lockoutRemaining.value = clamped;
        _ensureCooldownTimer();
        return;
      }
    }
    final remaining = until.difference(now);
    if (remaining > Duration.zero) {
      lockedUntil.value = until;
      lockoutRemaining.value = remaining;
      _ensureCooldownTimer();
    } else {
      lockedUntil.value = null;
      lockoutRemaining.value = Duration.zero;
      _stopCooldownTimer();
      unawaited(refreshLockout());
    }
  }

  Future<void> _commitSnapshot(AppLockSnapshot next) async {
    _snapshot = next;
    enabled.value = next.isConfigured;
    lockType.value = next.type;
    biometricEnabled.value = next.biometricEnabled;
    timeout.value = next.timeout;
    showPatternTrail.value = next.showPatternTrail;
    failedAttempts.value = next.failedAttempts;
    await _storage.save(next);
  }

  Future<void> _resetFailures({required bool unlockApp}) async {
    _stopCooldownTimer();
    lockedUntil.value = null;
    lockoutRemaining.value = Duration.zero;
    if (_snapshot.failedAttempts != 0 ||
        _snapshot.lockedAtEpochMs != null ||
        _snapshot.lockedUntilEpochMs != null) {
      final cleared = _snapshot.copyWith(
        failedAttempts: 0,
        clearLockedAt: true,
        clearLockedUntil: true,
      );
      await _commitSnapshot(cleared);
    }
    if (unlockApp) {
      isLocked.value = false;
    }
  }

  Future<AppLockVerifyResult> _recordFailure() async {
    final nextFailed = _snapshot.failedAttempts + 1;
    final cooldown = AppLockPolicy.cooldownForFailures(nextFailed);

    if (cooldown > Duration.zero) {
      final now = _clock();
      final until = now.add(cooldown);
      final next = _snapshot.copyWith(
        failedAttempts: nextFailed,
        lockedAtEpochMs: now.millisecondsSinceEpoch,
        lockedUntilEpochMs: until.millisecondsSinceEpoch,
      );
      await _commitSnapshot(next);
      lockedUntil.value = until;
      lockoutRemaining.value = cooldown;
      _ensureCooldownTimer();
      return AppLockVerifyResult(
        status: AppLockVerifyStatus.lockedOut,
        failedAttempts: nextFailed,
        remainingAttempts: 0,
        lockoutRemaining: cooldown,
        lockedUntil: until,
        cooldownDuration: cooldown,
      );
    }

    final next = _snapshot.copyWith(
      failedAttempts: nextFailed,
      clearLockedAt: true,
      clearLockedUntil: true,
    );
    await _commitSnapshot(next);
    return AppLockVerifyResult(
      status: AppLockVerifyStatus.wrongSecret,
      failedAttempts: nextFailed,
      remainingAttempts: AppLockPolicy.remainingAttemptsBeforeLockout(
        nextFailed,
      ),
    );
  }

  void _lockInternal({bool triggerBiometricPrompt = true}) {
    isLocked.value = true;
    if (triggerBiometricPrompt) {
      lockEpoch.value++;
    }
  }

  SecretValidationError? _validateForVerify(AppLockType type, String secret) {
    switch (type) {
      case AppLockType.pin6:
        return RegExp(r'^\d{6}$').hasMatch(secret)
            ? null
            : SecretValidationError.pinNotSixDigits;
      case AppLockType.pattern:
        return validateAppLockSecret(type, secret);
      case AppLockType.custom:
        return secret.isEmpty ? SecretValidationError.customEmpty : null;
    }
  }

  void _ensureCooldownTimer() {
    if (_cooldownTimer != null) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(refreshLockout());
    });
  }

  void _stopCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
  }
}
