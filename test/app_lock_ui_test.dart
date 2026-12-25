import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/lock/pattern_lock_pad.dart';
import 'package:winssh/security/app_lock_crypto.dart';
import 'package:winssh/security/app_lock_models.dart';
import 'package:winssh/security/app_lock_storage.dart';
import 'package:winssh/security/biometric_auth.dart';
import 'package:winssh/state/app_lock_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/style.dart';

class _TestBiometricBridge implements BiometricAuthBridge {
  _TestBiometricBridge({
    this.availability = const BiometricAvailability(
      supported: true,
      enrolled: true,
      kinds: [BiometricKind.fingerprint],
    ),
    this.result = const BiometricAuthResult(BiometricAuthStatus.success),
  });

  BiometricAvailability availability;
  BiometricAuthResult result;
  int calls = 0;

  @override
  Future<BiometricAvailability> checkAvailability() async => availability;

  @override
  Future<BiometricAuthResult> authenticate({
    required String title,
    required String subtitle,
    required String cancelLabel,
  }) async {
    calls++;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fastCrypto = AppLockCrypto(rounds: 150);

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('app_lock_ui_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    SettingsController.visualStyle.value = VisualStyle.classic;
    await native.settings.set(SettingsController.kVisualStyle, 'classic');
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'Prod-01',
        user: 'root',
        hostname: '10.0.0.8',
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort
    }
  });

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> enterPin(WidgetTester tester, String digits) async {
    for (final ch in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('pin-key-$ch')));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('冷启动落锁：连续错 3 次锁定 30 分钟，到期再错 1 次升至 60 分钟，正确后解锁', (
    tester,
  ) async {
    usePhone(tester);
    var now = DateTime(2026, 12, 25, 10, 0, 0);
    final hash = fastCrypto.hashSecret(AppLockType.pin6, '123456');
    final bio = _TestBiometricBridge(
      result: const BiometricAuthResult(BiometricAuthStatus.canceled),
    );
    final ctrl = Get.put(
      AppLockController(
        storage: const SharedPreferencesAppLockStorage(),
        biometricBridge: bio,
        crypto: fastCrypto,
        clock: () => now,
        initialSnapshot: AppLockSnapshot(
          enabled: true,
          type: AppLockType.pin6,
          secretHash: hash,
          biometricEnabled: false,
        ),
      ),
      permanent: true,
    );

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 200));

    // 首帧即处于锁屏状态，露出 PIN 输入界面。
    expect(ctrl.isLocked.value, isTrue);
    expect(find.text('Enter your 6-digit PIN'), findsOneWidget);

    // 错第 1 次 → 提示剩余 2 次。
    await enterPin(tester, '000000');
    expect(find.textContaining('2 attempts remaining'), findsOneWidget);

    // 错第 2 次 → 提示剩余 1 次。
    await enterPin(tester, '000000');
    expect(find.textContaining('1 attempts remaining'), findsOneWidget);

    // 错第 3 次 → 锁定 30 分钟，键盘消失，显示 30:00 倒计时。
    await enterPin(tester, '000000');
    expect(find.byKey(const ValueKey('lockout-countdown')), findsOneWidget);
    expect(find.text('30:00'), findsOneWidget);
    expect(find.byKey(const ValueKey('pin-key-1')), findsNothing);

    // 推进 30 分钟 → 自动解禁恢复输入。
    now = now.add(const Duration(minutes: 30));
    await ctrl.refreshLockout();
    await tester.pump();
    expect(find.byKey(const ValueKey('pin-key-1')), findsOneWidget);

    // 第 4 次输错 → 冷却升级为 60 分钟（01:00:00）。
    await enterPin(tester, '999999');
    expect(find.text('01:00:00'), findsOneWidget);

    // 推进 60 分钟并输入正确 PIN → 解锁进入主机页。
    now = now.add(const Duration(minutes: 60));
    await ctrl.refreshLockout();
    await tester.pump();
    await enterPin(tester, '123456');

    expect(ctrl.isLocked.value, isFalse);
    expect(find.text('Prod-01'), findsOneWidget);
  });

  testWidgets('生物识别解锁按钮可直接验证并解除全屏锁', (tester) async {
    usePhone(tester);
    final hash = fastCrypto.hashSecret(AppLockType.custom, 'Secret99');
    final bio = _TestBiometricBridge(
      availability: const BiometricAvailability(
        supported: true,
        enrolled: true,
        kinds: [BiometricKind.face],
      ),
      result: const BiometricAuthResult(BiometricAuthStatus.canceled),
    );
    final ctrl = Get.put(
      AppLockController(
        storage: const SharedPreferencesAppLockStorage(),
        biometricBridge: bio,
        crypto: fastCrypto,
        initialSnapshot: AppLockSnapshot(
          enabled: true,
          type: AppLockType.custom,
          secretHash: hash,
          biometricEnabled: true,
        ),
      ),
      permanent: true,
    );

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 250));
    // 首次自动触发了一次生物识别（被桩取消），仍停在锁屏页。
    expect(bio.calls, 1);
    expect(ctrl.isLocked.value, isTrue);

    // 切换桩为成功并点按「Unlock with Face ID」。
    bio.result = const BiometricAuthResult(BiometricAuthStatus.success);
    await tester.tap(find.widgetWithText(AppButton, 'Unlock with Face ID'));
    await tester.pump(const Duration(milliseconds: 250));

    expect(bio.calls, 2);
    expect(ctrl.isLocked.value, isFalse);
    expect(find.text('Prod-01'), findsOneWidget);
  });

  testWidgets('设置页可配置 6 位 PIN 与自定义密码，并需验证当前密码才能关闭', (
    tester,
  ) async {
    usePhone(tester);
    final bio = _TestBiometricBridge(
      availability: BiometricAvailability.unavailable,
    );
    final ctrl = Get.put(
      AppLockController(
        storage: const SharedPreferencesAppLockStorage(),
        biometricBridge: bio,
        crypto: fastCrypto,
      ),
      permanent: true,
    );

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // 切到 Settings → Security → App lock。
    await tester.tap(
      find.descendant(
        of: find.byType(AppDockBar),
        matching: find.text('Settings'),
      ).first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.scrollUntilVisible(find.text('App lock'), 200);
    await tester.tap(find.text('App lock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.text('App lock is off'), findsOneWidget);

    // 打开启动密码开关 → 进入设置页，切换为自定义密码并完成两次输入确认。
    await tester.tap(find.byKey(const ValueKey('app-lock-enable-switch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Set up app lock'), findsOneWidget);

    await tester.tap(find.text('Custom'));
    await tester.pump();
    await tester.enterText(
      find.descendant(
        of: find.byType(AppTextField),
        matching: find.byType(EditableText),
      ),
      'MyLock#88',
    );
    await tester.tap(find.widgetWithText(AppButton, 'Next'));
    await tester.pump();

    await tester.enterText(
      find.descendant(
        of: find.byType(AppTextField),
        matching: find.byType(EditableText),
      ),
      'MyLock#88',
    );
    await tester.tap(find.widgetWithText(AppButton, 'Confirm & enable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(ctrl.enabled.value, isTrue);
    expect(ctrl.lockType.value, AppLockType.custom);
    expect(find.text('App lock is enabled'), findsOneWidget);

    // 关闭启动密码：必须先在验证弹层输入正确密码。
    await tester.tap(find.byKey(const ValueKey('app-lock-enable-switch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Verify to turn off app lock'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(AppTextField),
        matching: find.byType(EditableText),
      ),
      'MyLock#88',
    );
    await tester.tap(find.widgetWithText(AppButton, 'Verify'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(ctrl.enabled.value, isFalse);
    expect(find.text('App lock is off'), findsOneWidget);

    // 清空 Toast 定时器。
    await tester.pump(const Duration(milliseconds: 2500));
  });

  testWidgets('图案密码绘制支持中点自动补齐（0→2 自动经过 1）并解锁', (tester) async {
    usePhone(tester);
    final hash = fastCrypto.hashSecret(AppLockType.pattern, '0-1-2-5-8');
    final ctrl = Get.put(
      AppLockController(
        storage: const SharedPreferencesAppLockStorage(),
        biometricBridge: _TestBiometricBridge(
          availability: BiometricAvailability.unavailable,
        ),
        crypto: fastCrypto,
        initialSnapshot: AppLockSnapshot(
          enabled: true,
          type: AppLockType.pattern,
          secretHash: hash,
        ),
      ),
      permanent: true,
    );

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 250));
    expect(ctrl.isLocked.value, isTrue);

    final padFinder = find.byType(PatternLockPad);
    expect(padFinder, findsOneWidget);
    final topLeft = tester.getTopLeft(padFinder);
    final side = tester.getSize(padFinder).width;
    final cell = side / 3;

    Offset nodeCenter(int index) {
      final r = index ~/ 3;
      final c = index % 3;
      return topLeft + Offset(c * cell + cell / 2, r * cell + cell / 2);
    }

    // 故意跳过中间点 1（0 直接滑向 2）再经 5 到 8 → 自动补齐为 0-1-2-5-8。
    final gesture = await tester.startGesture(nodeCenter(0));
    await tester.pump();
    await gesture.moveTo(nodeCenter(2));
    await tester.pump();
    await gesture.moveTo(nodeCenter(5));
    await tester.pump();
    await gesture.moveTo(nodeCenter(8));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));

    expect(ctrl.isLocked.value, isFalse);
    expect(find.text('Prod-01'), findsOneWidget);
  });

  testWidgets('锁屏状态下按系统返回键调用 SystemNavigator.pop 且不泄露底层页面', (
    tester,
  ) async {
    usePhone(tester);
    var systemPopCount = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') {
            systemPopCount++;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final hash = fastCrypto.hashSecret(AppLockType.pin6, '123456');
    final ctrl = Get.put(
      AppLockController(
        storage: const SharedPreferencesAppLockStorage(),
        biometricBridge: _TestBiometricBridge(
          availability: BiometricAvailability.unavailable,
        ),
        crypto: fastCrypto,
        initialSnapshot: AppLockSnapshot(
          enabled: true,
          type: AppLockType.pin6,
          secretHash: hash,
        ),
      ),
      permanent: true,
    );

    await tester.pumpWidget(const WinSshApp());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 250));
    expect(ctrl.isLocked.value, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 200));

    expect(ctrl.isLocked.value, isTrue);
    expect(systemPopCount, 1);
  });

  for (final style in VisualStyle.values) {
    testWidgets('锁屏页在 ${style.name} 视觉体系下正常渲染无异常', (tester) async {
      usePhone(tester);
      SettingsController.visualStyle.value = style;
      await native.settings.set(SettingsController.kVisualStyle, style.name);
      final hash = fastCrypto.hashSecret(AppLockType.pin6, '123456');
      Get.put(
        AppLockController(
          storage: const SharedPreferencesAppLockStorage(),
          biometricBridge: _TestBiometricBridge(
            result: const BiometricAuthResult(BiometricAuthStatus.canceled),
          ),
          crypto: fastCrypto,
          initialSnapshot: AppLockSnapshot(
            enabled: true,
            type: AppLockType.pin6,
            secretHash: hash,
            biometricEnabled: true,
          ),
        ),
        permanent: true,
      );

      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('pin-key-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('pin-key-biometric')), findsOneWidget);
    });
  }
}
