import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/security/app_lock_crypto.dart';
import 'package:winssh/security/app_lock_models.dart';
import 'package:winssh/security/app_lock_storage.dart';
import 'package:winssh/security/biometric_auth.dart';
import 'package:winssh/state/app_lock_controller.dart';

class _MemoryLockStorage implements AppLockStorage {
  AppLockSnapshot snapshot = AppLockSnapshot.empty;

  @override
  Future<AppLockSnapshot> load() async => snapshot;

  @override
  Future<void> save(AppLockSnapshot next) async {
    snapshot = next;
  }

  @override
  Future<void> clear() async {
    snapshot = AppLockSnapshot.empty;
  }
}

class _FakeBiometricBridge implements BiometricAuthBridge {
  BiometricAvailability availability = const BiometricAvailability(
    supported: true,
    enrolled: true,
    kinds: [BiometricKind.face],
  );
  BiometricAuthResult nextResult = const BiometricAuthResult(
    BiometricAuthStatus.success,
  );
  int authenticateCalls = 0;
  Completer<BiometricAuthResult>? pendingCompleter;

  @override
  Future<BiometricAvailability> checkAvailability() async => availability;

  @override
  Future<BiometricAuthResult> authenticate({
    required String title,
    required String subtitle,
    required String cancelLabel,
  }) {
    authenticateCalls++;
    final pending = pendingCompleter;
    if (pending != null) {
      pendingCompleter = null;
      return pending.future;
    }
    return Future.value(nextResult);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 测试用低迭代轮次以加速执行（生产默认 60,000 轮另在下方单独验证）。
  const fastCrypto = AppLockCrypto(rounds: 200);

  group('AppLockModels & Policy', () {
    test('安全冷却阶梯：前 2 次不锁，第 3 次 30 分钟，之后每次 +30 分钟', () {
      expect(AppLockPolicy.cooldownForFailures(0), Duration.zero);
      expect(AppLockPolicy.cooldownForFailures(1), Duration.zero);
      expect(AppLockPolicy.cooldownForFailures(2), Duration.zero);
      expect(AppLockPolicy.cooldownForFailures(3), const Duration(minutes: 30));
      expect(AppLockPolicy.cooldownForFailures(4), const Duration(minutes: 60));
      expect(AppLockPolicy.cooldownForFailures(5), const Duration(minutes: 90));
      expect(
        AppLockPolicy.cooldownForFailures(6),
        const Duration(minutes: 120),
      );
    });

    test('九宫格中点自动补齐覆盖横向、纵向与对角线', () {
      expect(resolvePatternIntermediateNode(0, 2), 1);
      expect(resolvePatternIntermediateNode(2, 0), 1);
      expect(resolvePatternIntermediateNode(3, 5), 4);
      expect(resolvePatternIntermediateNode(6, 8), 7);
      expect(resolvePatternIntermediateNode(0, 6), 3);
      expect(resolvePatternIntermediateNode(1, 7), 4);
      expect(resolvePatternIntermediateNode(2, 8), 5);
      expect(resolvePatternIntermediateNode(0, 8), 4);
      expect(resolvePatternIntermediateNode(2, 6), 4);
      expect(resolvePatternIntermediateNode(0, 1), isNull);
      expect(resolvePatternIntermediateNode(0, 5), isNull);
    });

    test('三种密码类型格式校验正确', () {
      expect(validateAppLockSecret(AppLockType.pin6, '123456'), isNull);
      expect(
        validateAppLockSecret(AppLockType.pin6, '12345'),
        SecretValidationError.pinNotSixDigits,
      );
      expect(
        validateAppLockSecret(AppLockType.pin6, '12345a'),
        SecretValidationError.pinNotSixDigits,
      );

      expect(validateAppLockSecret(AppLockType.pattern, '0-1-2-5'), isNull);
      expect(
        validateAppLockSecret(AppLockType.pattern, '0-1-2'),
        SecretValidationError.patternTooShort,
      );
      expect(
        validateAppLockSecret(AppLockType.pattern, '0-1-1-2'),
        SecretValidationError.patternInvalid,
      );

      expect(validateAppLockSecret(AppLockType.custom, 'My@Ssh99'), isNull);
      expect(
        validateAppLockSecret(AppLockType.custom, ''),
        SecretValidationError.customEmpty,
      );
      expect(
        validateAppLockSecret(AppLockType.custom, 'abc'),
        SecretValidationError.customTooShort,
      );
    });

    test('倒计时格式化支持 MM:SS 与 HH:MM:SS 且非零毫秒向上取整', () {
      expect(formatLockoutCountdown(Duration.zero), '00:00');
      expect(
        formatLockoutCountdown(const Duration(milliseconds: 120)),
        '00:01',
      );
      expect(formatLockoutCountdown(const Duration(minutes: 30)), '30:00');
      expect(
        formatLockoutCountdown(const Duration(minutes: 29, seconds: 5)),
        '29:05',
      );
      expect(formatLockoutCountdown(const Duration(minutes: 60)), '01:00:00');
      expect(formatLockoutCountdown(const Duration(minutes: 90)), '01:30:00');
    });
  });

  group('AppLockCrypto', () {
    test('默认 60,000 轮 PBKDF2-SHA256 哈希不可逆且跨类型域隔离', () {
      const prodCrypto = AppLockCrypto();
      final hash1 = prodCrypto.hashSecret(AppLockType.pin6, '246810');
      final hash2 = prodCrypto.hashSecret(AppLockType.pin6, '246810');

      expect(hash1, isNot(equals(hash2))); // 随机盐不同
      expect(hash1.contains('246810'), isFalse);
      expect(prodCrypto.verifySecret(AppLockType.pin6, '246810', hash1), isTrue);
      expect(
        prodCrypto.verifySecret(AppLockType.pin6, '246811', hash1),
        isFalse,
      );
      // 同一字符串在不同锁类型下不能互相通过校验。
      expect(
        prodCrypto.verifySecret(AppLockType.custom, '246810', hash1),
        isFalse,
      );
    });
  });

  group('AppLockController 安全冷却、持久化与生物识别', () {
    late DateTime now;
    late _MemoryLockStorage storage;
    late _FakeBiometricBridge biometric;
    late AppLockController controller;

    setUp(() {
      now = DateTime(2026, 12, 25, 10, 0, 0);
      storage = _MemoryLockStorage();
      biometric = _FakeBiometricBridge();
      controller = AppLockController(
        storage: storage,
        biometricBridge: biometric,
        crypto: fastCrypto,
        clock: () => now,
      );
      controller.onInit();
    });

    tearDown(() {
      controller.onClose();
    });

    test('支持 6 位 PIN、图案与自定义密码配置及正确验证', () async {
      await controller.configureLock(type: AppLockType.pin6, secret: '135790');
      expect(controller.enabled.value, isTrue);
      expect(controller.lockType.value, AppLockType.pin6);
      controller.lockNow();
      expect(controller.isLocked.value, isTrue);

      final pinOk = await controller.verifySecret('135790', unlockApp: true);
      expect(pinOk.isSuccess, isTrue);
      expect(controller.isLocked.value, isFalse);

      await controller.configureLock(
        type: AppLockType.pattern,
        secret: '0-1-2-5-8',
      );
      controller.lockNow();
      // 少于 4 个点属无效输入，不计失败次数。
      final shortPattern = await controller.verifySecret(
        '0-1-2',
        unlockApp: true,
      );
      expect(shortPattern.status, AppLockVerifyStatus.invalidInput);
      expect(controller.failedAttempts.value, 0);

      final patOk = await controller.verifySecret('0-1-2-5-8', unlockApp: true);
      expect(patOk.isSuccess, isTrue);
      expect(controller.isLocked.value, isFalse);

      await controller.configureLock(
        type: AppLockType.custom,
        secret: 'Pass#2026!',
      );
      controller.lockNow();
      final customOk = await controller.verifySecret(
        'Pass#2026!',
        unlockApp: true,
      );
      expect(customOk.isSuccess, isTrue);
      expect(controller.isLocked.value, isFalse);
    });

    test('失败 3 次锁定 30 分钟；之后每失败 1 次加 30 分钟冷却，成功后清零', () async {
      await controller.configureLock(type: AppLockType.pin6, secret: '654321');
      controller.lockNow();

      // 第 1 次失败：剩 2 次，未锁定。
      final f1 = await controller.verifySecret('000000', unlockApp: true);
      expect(f1.status, AppLockVerifyStatus.wrongSecret);
      expect(f1.failedAttempts, 1);
      expect(f1.remainingAttempts, 2);
      expect(controller.isLockedOut, isFalse);

      // 第 2 次失败：剩 1 次，未锁定。
      final f2 = await controller.verifySecret('000000', unlockApp: true);
      expect(f2.status, AppLockVerifyStatus.wrongSecret);
      expect(f2.failedAttempts, 2);
      expect(f2.remainingAttempts, 1);
      expect(controller.isLockedOut, isFalse);

      // 第 3 次失败：触发 30 分钟锁定。
      final f3 = await controller.verifySecret('000000', unlockApp: true);
      expect(f3.status, AppLockVerifyStatus.lockedOut);
      expect(f3.failedAttempts, 3);
      expect(f3.cooldownDuration, const Duration(minutes: 30));
      expect(controller.isLockedOut, isTrue);
      expect(controller.lockoutRemaining.value, const Duration(minutes: 30));

      // 锁定期内输入正确密码或尝试生物识别也必须拦截，且不递增失败次数。
      final duringLock = await controller.verifySecret(
        '654321',
        unlockApp: true,
      );
      expect(duringLock.status, AppLockVerifyStatus.lockedOut);
      expect(controller.failedAttempts.value, 3);
      expect(controller.isLocked.value, isTrue);

      final bioDuringLock = await controller.authenticateWithBiometrics(
        title: 't',
        subtitle: 's',
        cancelLabel: 'c',
        unlockApp: true,
      );
      expect(bioDuringLock.status, BiometricAuthStatus.lockout);
      expect(biometric.authenticateCalls, 0);

      // 经过 29 分钟仍在锁定中。
      now = now.add(const Duration(minutes: 29));
      await controller.refreshLockout();
      expect(controller.isLockedOut, isTrue);
      expect(controller.lockoutRemaining.value, const Duration(minutes: 1));

      // 30 分钟冷却到期：允许重试，但失败次数保持为 3。
      now = now.add(const Duration(minutes: 1));
      await controller.refreshLockout();
      expect(controller.isLockedOut, isFalse);
      expect(controller.failedAttempts.value, 3);

      // 第 4 次失败：冷却升级为 60 分钟（+30 分钟）。
      final f4 = await controller.verifySecret('111111', unlockApp: true);
      expect(f4.status, AppLockVerifyStatus.lockedOut);
      expect(f4.failedAttempts, 4);
      expect(f4.cooldownDuration, const Duration(minutes: 60));
      expect(controller.lockoutRemaining.value, const Duration(minutes: 60));

      // 60 分钟冷却到期后第 5 次失败：冷却升级为 90 分钟（再 +30 分钟）。
      now = now.add(const Duration(minutes: 60));
      await controller.refreshLockout();
      expect(controller.isLockedOut, isFalse);

      final f5 = await controller.verifySecret('222222', unlockApp: true);
      expect(f5.status, AppLockVerifyStatus.lockedOut);
      expect(f5.failedAttempts, 5);
      expect(f5.cooldownDuration, const Duration(minutes: 90));
      expect(controller.lockoutRemaining.value, const Duration(minutes: 90));

      // 90 分钟冷却到期后输入正确密码：解锁且失败计数清零！
      now = now.add(const Duration(minutes: 90));
      await controller.refreshLockout();
      final ok = await controller.verifySecret('654321', unlockApp: true);
      expect(ok.isSuccess, isTrue);
      expect(controller.isLocked.value, isFalse);
      expect(controller.failedAttempts.value, 0);
      expect(controller.isLockedOut, isFalse);

      // 重置后再次输错第 1 次不会立即锁定。
      controller.lockNow();
      final freshFail = await controller.verifySecret(
        '000000',
        unlockApp: true,
      );
      expect(freshFail.status, AppLockVerifyStatus.wrongSecret);
      expect(freshFail.failedAttempts, 1);
      expect(freshFail.remainingAttempts, 2);
    });

    test('重启应用与回拨系统时钟均不可绕过冷却锁定', () async {
      await controller.configureLock(type: AppLockType.pin6, secret: '998877');
      controller.lockNow();
      for (var i = 0; i < 3; i++) {
        await controller.verifySecret('000000', unlockApp: true);
      }
      expect(controller.isLockedOut, isTrue);

      // 模拟杀进程 10 分钟后冷启动。
      now = now.add(const Duration(minutes: 10));
      final relaunched = AppLockController(
        storage: storage,
        biometricBridge: biometric,
        crypto: fastCrypto,
        clock: () => now,
        initialSnapshot: storage.snapshot,
      );
      addTearDown(relaunched.onClose);
      relaunched.onInit();

      expect(relaunched.isLocked.value, isTrue);
      expect(relaunched.isLockedOut, isTrue);
      expect(relaunched.failedAttempts.value, 3);
      expect(relaunched.lockoutRemaining.value, const Duration(minutes: 20));

      // 模拟用户把系统时钟往回拨 2 小时：必须顺延重锚而非放行。
      now = now.subtract(const Duration(hours: 2));
      await relaunched.refreshLockout();
      expect(relaunched.isLockedOut, isTrue);
      expect(relaunched.lockoutRemaining.value, const Duration(minutes: 30));
    });

    test('生物识别成功解锁并清零失败次数，取消不罚次数，弹窗期间切生命周期不重锁', () async {
      await controller.configureLock(
        type: AppLockType.pin6,
        secret: '112233',
        enableBiometric: true,
      );
      controller.lockNow();

      // 先错 2 次。
      await controller.verifySecret('000000', unlockApp: true);
      await controller.verifySecret('000000', unlockApp: true);
      expect(controller.failedAttempts.value, 2);

      // 用户取消生物识别不增加失败次数。
      biometric.nextResult = const BiometricAuthResult(
        BiometricAuthStatus.canceled,
      );
      final canceled = await controller.authenticateWithBiometrics(
        title: 't',
        subtitle: 's',
        cancelLabel: 'c',
        unlockApp: true,
      );
      expect(canceled.status, BiometricAuthStatus.canceled);
      expect(controller.failedAttempts.value, 2);
      expect(controller.isLocked.value, isTrue);

      // 生物识别弹窗进行中，系统切 paused/resumed 不得误重锁。
      final completer = Completer<BiometricAuthResult>();
      biometric.pendingCompleter = completer;
      final future = controller.authenticateWithBiometrics(
        title: 't',
        subtitle: 's',
        cancelLabel: 'c',
        unlockApp: true,
      );
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      completer.complete(const BiometricAuthResult(BiometricAuthStatus.success));
      final ok = await future;

      expect(ok.isSuccess, isTrue);
      expect(controller.isLocked.value, isFalse);
      expect(controller.failedAttempts.value, 0);
    });

    test('后台重新打开的自动锁定策略（立即 / 1 分钟 / 仅冷启动）', () async {
      await controller.configureLock(type: AppLockType.pin6, secret: '112233');
      expect(controller.isLocked.value, isFalse);

      // 默认 immediate：切后台即落锁，回前台递增 lockEpoch 触发单次自动生物识别。
      final beforeEpoch = controller.lockEpoch.value;
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(controller.isLocked.value, isTrue);
      expect(controller.lockEpoch.value, beforeEpoch); // 后台阶段不提前弹生物识别
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(controller.isLocked.value, isTrue);
      expect(controller.lockEpoch.value, beforeEpoch + 1);

      // 解锁并改为 1 分钟后自动锁定。
      await controller.verifySecret('112233', unlockApp: true);
      await controller.setTimeout(AppLockTimeout.after1Min);
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 30));
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(controller.isLocked.value, isFalse);

      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 61));
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(controller.isLocked.value, isTrue);

      // 仅冷启动：切后台再久回前台都不重锁。
      await controller.verifySecret('112233', unlockApp: true);
      await controller.setTimeout(AppLockTimeout.onLaunchOnly);
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(hours: 2));
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(controller.isLocked.value, isFalse);
    });
  });

  group('SharedPreferencesAppLockStorage', () {
    test('冷启动预加载与清空往返一致', () async {
      SharedPreferences.setMockInitialValues({});
      const storage = SharedPreferencesAppLockStorage();
      final hash = fastCrypto.hashSecret(AppLockType.custom, 'Secret!42');
      await storage.save(
        AppLockSnapshot(
          enabled: true,
          type: AppLockType.custom,
          secretHash: hash,
          biometricEnabled: true,
          timeout: AppLockTimeout.after5Min,
          showPatternTrail: false,
          failedAttempts: 3,
          lockedAtEpochMs: 1000,
          lockedUntilEpochMs: 1801000,
        ),
      );

      final preloaded = await SharedPreferencesAppLockStorage.preload();
      expect(preloaded.enabled, isTrue);
      expect(preloaded.type, AppLockType.custom);
      expect(preloaded.secretHash, hash);
      expect(preloaded.biometricEnabled, isTrue);
      expect(preloaded.timeout, AppLockTimeout.after5Min);
      expect(preloaded.showPatternTrail, isFalse);
      expect(preloaded.failedAttempts, 3);
      expect(preloaded.lockedAtEpochMs, 1000);
      expect(preloaded.lockedUntilEpochMs, 1801000);

      await storage.clear();
      final cleared = await SharedPreferencesAppLockStorage.preload();
      expect(cleared.enabled, isFalse);
      expect(cleared.secretHash, isEmpty);
      expect(cleared.failedAttempts, 0);
    });
  });
}
