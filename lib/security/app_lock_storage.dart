/// 启动密码本地持久化存储（基于 SharedPreferences，独立于 SQLite 备份库）。
///
/// 刻意不写入 `winssh-pro.db` 的 `settings` 表，确保：
/// 1. 恢复桌面端或其他设备的 `.wspbak` 备份不会覆盖/抹掉本机应用锁与安全冷却状态；
/// 2. `main()` 可在首帧渲染前同步预加载快照，冷启动零敏感内容闪现。
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'app_lock_models.dart';

abstract interface class AppLockStorage {
  Future<AppLockSnapshot> load();
  Future<void> save(AppLockSnapshot snapshot);
  Future<void> clear();
}

class SharedPreferencesAppLockStorage implements AppLockStorage {
  const SharedPreferencesAppLockStorage();

  static const String _kEnabled = 'app_lock.enabled';
  static const String _kType = 'app_lock.type';
  static const String _kSecretHash = 'app_lock.secret_hash';
  static const String _kBiometricEnabled = 'app_lock.biometric_enabled';
  static const String _kTimeout = 'app_lock.timeout';
  static const String _kShowPatternTrail = 'app_lock.show_pattern_trail';
  static const String _kFailedAttempts = 'app_lock.failed_attempts';
  static const String _kLockedAtMs = 'app_lock.locked_at_ms';
  static const String _kLockedUntilMs = 'app_lock.locked_until_ms';

  @override
  Future<AppLockSnapshot> load() async {
    final prefs = await SharedPreferences.getInstance();
    return fromPreferences(prefs);
  }

  /// 从已就绪的 [SharedPreferences] 同步读取快照。
  static AppLockSnapshot fromPreferences(SharedPreferences prefs) {
    final enabled = prefs.getBool(_kEnabled) ?? false;
    final secretHash = prefs.getString(_kSecretHash) ?? '';
    return AppLockSnapshot(
      enabled: enabled && secretHash.isNotEmpty,
      type: AppLockType.fromStorage(prefs.getString(_kType)),
      secretHash: secretHash,
      biometricEnabled: prefs.getBool(_kBiometricEnabled) ?? false,
      timeout: AppLockTimeout.fromStorage(prefs.getString(_kTimeout)),
      showPatternTrail: prefs.getBool(_kShowPatternTrail) ?? true,
      failedAttempts: (prefs.getInt(_kFailedAttempts) ?? 0).clamp(0, 1 << 20),
      lockedAtEpochMs: prefs.getInt(_kLockedAtMs),
      lockedUntilEpochMs: prefs.getInt(_kLockedUntilMs),
    );
  }

  /// 冷启动预加载便捷入口（在 `main()` 中 `runApp` 之前调用）。
  static Future<AppLockSnapshot> preload() =>
      const SharedPreferencesAppLockStorage().load();

  @override
  Future<void> save(AppLockSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, snapshot.enabled);
    await prefs.setString(_kType, snapshot.type.storageValue);
    await prefs.setString(_kSecretHash, snapshot.secretHash);
    await prefs.setBool(_kBiometricEnabled, snapshot.biometricEnabled);
    await prefs.setString(_kTimeout, snapshot.timeout.storageValue);
    await prefs.setBool(_kShowPatternTrail, snapshot.showPatternTrail);
    await prefs.setInt(_kFailedAttempts, snapshot.failedAttempts);
    if (snapshot.lockedAtEpochMs != null) {
      await prefs.setInt(_kLockedAtMs, snapshot.lockedAtEpochMs!);
    } else {
      await prefs.remove(_kLockedAtMs);
    }
    if (snapshot.lockedUntilEpochMs != null) {
      await prefs.setInt(_kLockedUntilMs, snapshot.lockedUntilEpochMs!);
    } else {
      await prefs.remove(_kLockedUntilMs);
    }
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(_kEnabled),
      prefs.remove(_kType),
      prefs.remove(_kSecretHash),
      prefs.remove(_kBiometricEnabled),
      prefs.remove(_kTimeout),
      prefs.remove(_kShowPatternTrail),
      prefs.remove(_kFailedAttempts),
      prefs.remove(_kLockedAtMs),
      prefs.remove(_kLockedUntilMs),
    ]);
  }
}
