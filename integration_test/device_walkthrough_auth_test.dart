/// M0 走查·认证分支（design §12 / m0-device-walkthrough.md §8）：
/// password 错口令 → 失败反馈 → 正确口令重试 → ready。
///
/// keyboard-interactive 已按 design §5.3 收敛决策移出 V1（与桌面端对齐，
/// 仅密码/私钥），本走查不再覆盖 k-i。
///
/// 夹具（走查前启动）：本机 OpenSSH 127.0.0.1:2223 仅 password=secret。
/// 真实 Dart 引擎（dartssh2）已接入，待真机/模拟器复跑；协议层由
/// test/ssh_integration_test.dart 覆盖（含错口令重试分支）。
///
/// 运行（仓库根目录，模拟器已 boot）：
///   flutter drive --driver=test_driver/integration_test.dart
///     --target=integration_test/device_walkthrough_auth_test.dart -d `<sim-udid>`
///
/// 主机钥随机：经首连 TOFU 信任，不校验固定指纹。每步 M0-AUTH-STEP 日志。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:winssh/app.dart';
import 'package:winssh/features/hosts/hosts_page.dart';
import 'package:winssh/features/terminal/terminal_controller.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/registry.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';

const _host = '127.0.0.1';

void _step(String name) => debugPrint('M0-AUTH-STEP $name');

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 20),
  String? reason,
}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('timeout waiting: ${reason ?? 'condition'}');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Live binding 下真实引擎持续产帧，pumpAndSettle 永不收敛；一律有界 pump。
Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Finder _field(String label) => find.descendant(
      of: find.widgetWithText(AppTextField, label),
      matching: find.byType(TextField),
    );

/// 点 Connect 并保持密码框焦点：live binding 下 unfocus 后再 enterText
/// 无法重建输入连接（第二口令写不进）。按钮在键盘上方，可直接命中。
Future<void> _tapConnect(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(AppButton, 'Connect'));
  await _pump(tester);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M0 auth: password failure feedback and retry',
    (tester) async {
      Engine.register(await createEngineApi());
      await tester.pumpWidget(const WinSshApp());
      await _waitFor(
        tester,
        () => find.byType(HostsPage).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
        reason: 'app startup / engine init',
      );
      final localeDone = Get.updateLocale(const Locale('en', 'US'));
      await _pump(tester);
      await localeDone.timeout(const Duration(seconds: 3), onTimeout: () {});
      await _pump(tester);
      _step('startup');

      // 清场：移除走查主机与信任，保证首连 TOFU 可复跑。
      final hosts = Get.find<HostsController>();
      for (final h in hosts.hosts
          .where((h) => h.hostname == _host && h.port == 2223)
          .toList()) {
        await hosts.remove(h.id);
      }
      await Engine.instance.trustedHosts.remove(_host, 2223);
      await _pump(tester);
      _step('cleaned');

      // ── A. password：错口令 → 失败可重试 → 正确 → ready ──
      await hosts.create(const HostRow(
        id: '',
        name: 'PW Fixture',
        user: 'kali',
        hostname: _host,
        port: 2223,
        authMethod: 'password',
        password: '',
      ));
      await _pump(tester);
      await tester.tap(find.text('PW Fixture'));
      await _waitFor(
        tester,
        () => find.text('First connection to this server').evaluate().isNotEmpty,
        reason: 'pw tofu',
      );
      await tester.tap(find.widgetWithText(AppButton, 'Trust & continue'));
      await _pump(tester);
      await _waitFor(
        tester,
        () => find.text('Server requires authentication').evaluate().isNotEmpty,
        reason: 'pw auth card',
      );
      _step('pw auth card');

      // 错口令 → 失败提示。
      await tester.enterText(_field('Password'), 'wrong');
      await _tapConnect(tester);
      try {
        await _waitFor(
          tester,
          () => find.textContaining('Last failure:').evaluate().isNotEmpty,
          reason: 'pw failure',
        );
      } catch (_) {
        for (final s in Get.find<SessionsController>().entries) {
          debugPrint('M0-AUTH-DBG id=${s.id} state=${s.state.value} '
              'failure=${s.authChallenge.value?.failure} '
              'methods=${s.authChallenge.value?.methods}');
        }
        await binding.takeScreenshot('debug-pw-failure');
        rethrow;
      }
      _step('pw failure shown');
      await binding.takeScreenshot('auth-01-password-failure');

      // 正确口令 → ready + 回显。
      await tester.enterText(_field('Password'), 'secret');
      await _tapConnect(tester);
      try {
        await _waitFor(
          tester,
          () => find.textContaining('Connected').evaluate().isNotEmpty,
          reason: 'pw ready',
        );
      } catch (_) {
        final tc = Get.find<TerminalController>();
        for (final s in Get.find<SessionsController>().entries) {
          debugPrint('M0-AUTH-DBG-READY id=${s.id} state=${s.state.value} '
              'reason=${s.reason.value} '
              'failure=${s.authChallenge.value?.failure} '
              'pwText=${tc.authPasswordCtrl.text} busy=${tc.authBusy.value}');
        }
        await binding.takeScreenshot('debug-pw-ready');
        rethrow;
      }
      _step('pw ready');
      final tcPw = Get.find<TerminalController>();
      tcPw.sendKey('echo PW_OK\r');
      await _waitFor(
        tester,
        () => tcPw.terminal.buffer.getText().contains('PW_OK'),
        reason: 'pw echo',
      );
      await binding.takeScreenshot('auth-02-password-ready');
      _step('pw echo');
      Get.back(id: NavIds.hosts);
      await _pump(tester);
      _step('done');
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
