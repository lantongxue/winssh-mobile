/// M0 真机（模拟器）走查：真实 Dart 引擎（dartssh2）+ 本机 OpenSSH（127.0.0.1:2222）。
/// 引擎已落地；协议层由 test/ssh_integration_test.dart 覆盖，本条真机走查待复跑
/// （见 docs/m0-device-walkthrough.md §7）。
///
/// 运行（仓库根目录，先起本机 sshd，见 docs/m0-device-walkthrough.md）：
///   `flutter drive --driver=test_driver/integration_test.dart`
///   `--target=integration_test/device_walkthrough_test.dart -d <sim-udid>`
///   `--dart-define=M0_SSH_KEY_B64=<base64 私钥>`
///   `--dart-define=M0_HOST_FP=<ssh-keygen -lf 主机钥指纹>`
///
/// 私钥/指纹经 dart-define 注入，不入库。覆盖清单 §1/§2/§3/§4 的核心链路。
/// 每步打 M0-STEP 日志（设备 log 可查），挂死时 4 分钟测试超时兜底。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/features/hosts/hosts_page.dart';
import 'package:winssh/features/sftp/sftp_page.dart';
import 'package:winssh/features/terminal/terminal_controller.dart';
import 'package:winssh/features/transfers/transfers_page.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/registry.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/transfers_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/icon.dart';
import 'package:winssh/ui/icons.dart';

const _host = '127.0.0.1';
const _port = 2222;
const _user = 'kali';

void _step(String name) => debugPrint('M0-STEP $name');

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

/// Live binding 下真实引擎持续产帧，pumpAndSettle 永不收敛；
/// 一律用有界 pump 推进转场/弹层动画（约 400ms 实钟）。
Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Finder _icon(String name) => find.byWidgetPredicate(
      (w) => w is AppIcon && w.name == name,
    );

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const keyB64 = String.fromEnvironment('M0_SSH_KEY_B64');
  const hostFp = String.fromEnvironment('M0_HOST_FP');

  testWidgets(
    'M0 device walkthrough against real OpenSSH',
    (tester) async {
      expect(keyB64, isNotEmpty, reason: 'pass --dart-define=M0_SSH_KEY_B64');
      expect(hostFp, isNotEmpty, reason: 'pass --dart-define=M0_HOST_FP');

      // 与 main() 同序：先注册真实引擎再 runApp（测试直接 pumpWidget，
      // 不经 main，必须自行注册，否则 Engine.instance 断言失败）。
      _step('register begin');
      Engine.register(await createEngineApi());
      _step('register done');
      await tester.pumpWidget(const WinSshApp());
      _step('pumped');
      await _waitFor(
        tester,
        () => find.byType(HostsPage).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30),
        reason: 'app startup / engine init',
      );
      _step('hosts page');

      // gate 与设备语言无关：GetX 读原始 PlatformDispatcher.instance，
      // localeTestValue 覆盖不到；走 Get.updateLocale 强制 en（initState
      // 之后调用不会被 widget.locale 重置）。
      // live binding 下帧由 tester.pump 推进：forceAppUpdate 等帧，
      // 裸 await 会死锁（第六轮卡死根因）。先启动再 pump 喂帧。
      final localeDone = Get.updateLocale(const Locale('en', 'US'));
      await _pump(tester);
      await localeDone.timeout(const Duration(seconds: 3), onTimeout: () {
        _step('locale update TIMEOUT');
      });
      _step('locale en');
      await _pump(tester);
      _step('pump after locale');

      // 清场：保证首连 TOFU 路径可复跑。
      final hosts = Get.find<HostsController>();
      for (final h
          in hosts.hosts.where((h) => h.hostname == _host).toList()) {
        await hosts.remove(h.id);
      }
      _step('hosts cleaned');
      await Engine.instance.trustedHosts.remove(_host, _port);
      _step('trust cleaned');
      await _pump(tester);

      final pem = utf8.decode(base64Decode(keyB64));
      await hosts.create(HostRow(
        id: '',
        name: 'Local SSH',
        user: _user,
        hostname: _host,
        port: _port,
        authMethod: 'key',
        keyContent: pem,
      ));
      _step('host created');
      await _pump(tester);
      await binding.takeScreenshot('01-hosts');
      _step('shot 01');

      // §1 首连 TOFU：Unknown 卡片 + 指纹与 ssh-keygen 一致。
      await tester.tap(find.text('Local SSH'));
      _step('tapped host');
      try {
        await _waitFor(
          tester,
          () =>
              find.text('First connection to this server').evaluate().isNotEmpty,
          reason: 'hostkey dialog',
        );
      } catch (_) {
        // 取证：会话状态机停在哪一步 + 当时 UI。
        for (final s in Get.find<SessionsController>().entries) {
          debugPrint('M0-DBG id=${s.id} state=${s.state.value} '
              'reason=${s.reason.value} hostkey=${s.hostKeyChallenge.value}');
        }
        await binding.takeScreenshot('debug-hostkey-timeout');
        rethrow;
      }
      _step('tofu dialog');
      expect(find.textContaining(hostFp), findsOneWidget);
      await binding.takeScreenshot('02-hostkey-unknown');
      await tester.tap(find.widgetWithText(AppButton, 'Trust & continue'));
      _step('trusted');
      await _pump(tester);

      // 已存私钥 → 自动公钥认证 → ready（真实握手）。
      await _waitFor(
        tester,
        () => find.textContaining('Connected').evaluate().isNotEmpty,
        reason: 'session ready',
      );
      _step('ready');
      final tc = Get.find<TerminalController>();
      // 提示符随登录 shell：bash '$' / zsh '%'（本机为 zsh）。
      // 注意 buffer.toString() 是调试 dump（行号+竖线），取文本用 getText()。
      await _waitFor(
        tester,
        () => tc.terminal.buffer.getText().contains(RegExp(r'[$%]')),
        reason: 'shell prompt',
      );
      _step('prompt');
      await binding.takeScreenshot('03-terminal-ready');

      // 终端回显 + 真实命令输出。
      // 整行匹配输出行（区别于回显的输入行 'echo …'）。
      bool hasLine(String s) =>
          tc.terminal.buffer.getText().split('\n').any((l) => l.trim() == s);
      tc.sendKey('echo WINSSH_M0_OK\r');
      await _waitFor(
        tester,
        () => hasLine('WINSSH_M0_OK'),
        reason: 'echo output',
      );
      _step('echo');
      // CJK 宽字符 / UTF-8 跨包：真实 cat 一段中文。
      tc.sendKey('echo 中文宽字符测试\r');
      await _waitFor(
        tester,
        () => hasLine('中文宽字符测试'),
        reason: 'CJK echo',
      );
      _step('cjk');
      await binding.takeScreenshot('04-terminal-cjk');

      // §2 SFTP：真实 home 浏览 + 建/改/删目录。
      await tester.tap(_icon(AppIcons.ellipsisVertical));
      await _pump(tester);
      await tester.tap(find.text('Open SFTP'));
      await _waitFor(
        tester,
        () => find.byType(SftpPage).evaluate().isNotEmpty,
        reason: 'sftp page',
      );
      _step('sftp page');
      // 真实 home 有上百项：列表懒加载，视口外 find.text 找不到。
      // 存在性断言走控制器状态；交互前显式滚动到目标。
      final sftp = Get.find<SftpController>();
      bool hasEntry(String n) => sftp.entries.any((e) => e.name == n);
      await _waitFor(
        tester,
        () => hasEntry('workspace'),
        reason: 'home listing',
      );
      _step('home listing');
      await binding.takeScreenshot('05-sftp-home');

      // 自愈：真实 home 持久，失败轮次会遗留 m0-* 目录 → mkdir 重名
      // 报错且对话框不关（第十二轮取证）。经引擎递归删清场。
      final staleCh = await Engine.instance.sftp.open(
        Get.find<SessionsController>().entries.first.id,
      );
      for (final n in ['m0-demo-dir', 'm0-renamed']) {
        if (hasEntry(n)) {
          await staleCh.removeDir('${sftp.path.value}/$n', recursive: true);
        }
      }
      staleCh.close();
      await sftp.load();
      await _waitFor(
        tester,
        () => !hasEntry('m0-demo-dir') && !hasEntry('m0-renamed'),
        reason: 'stale cleanup',
      );
      _step('stale cleaned');

      // 长按菜单：有界等待出现再点；失败截图取证。
      Future<void> menuTap(String label) async {
        try {
          await _waitFor(
            tester,
            () => find.text(label).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 5),
            reason: 'menu $label',
          );
        } catch (_) {
          await binding.takeScreenshot('debug-menu-$label');
          rethrow;
        }
        // 弹层入场动画期间指针被忽略：先落定再点，否则 tap 空放。
        await _pump(tester);
        await tester.tap(find.text(label));
        await _pump(tester);
      }

      Future<void> scrollTo(Finder f) async {
        // scrollUntilVisible 只向下拖；目标可能在当前位置上方
        // （dotfiles 排最前），先回顶保证单向拖拽可达。
        final listFinder = find
            .descendant(
              of: find.byType(RefreshIndicator),
              matching: find.byType(Scrollable),
            )
            .first;
        tester.state<ScrollableState>(listFinder).position.jumpTo(0);
        await _pump(tester);
        await tester.scrollUntilVisible(
          f,
          300,
          // 面包屑也是 Scrollable（横向），.first 会拖错对象；
          // 文件列表在 RefreshIndicator 内。
          scrollable: listFinder,
          maxScrolls: 80,
        );
        await _pump(tester);
      }

      await tester.tap(find.byType(FloatingActionButton));
      await _pump(tester);
      await tester.tap(find.text('New folder'));
      await _pump(tester);
      await tester.enterText(find.byType(TextField), 'm0-demo-dir');
      await tester.tap(find.widgetWithText(AppButton, 'Create'));
      // 对话框必须真关（重名等错误会留着对话框，后续手势被屏障吞掉）。
      await _waitFor(
        tester,
        () => find.byType(TextField).evaluate().isEmpty,
        reason: 'mkdir dialog closed',
      );
      await _waitFor(tester, () => hasEntry('m0-demo-dir'), reason: 'mkdir');
      _step('mkdir');
      await scrollTo(find.text('m0-demo-dir'));
      await tester.longPress(find.text('m0-demo-dir'));
      await menuTap('Rename');
      await tester.enterText(find.byType(TextField), 'm0-renamed');
      await tester.tap(find.widgetWithText(AppButton, 'Save'));
      await _waitFor(
        tester,
        () => find.byType(TextField).evaluate().isEmpty,
        reason: 'rename dialog closed',
      );
      await _waitFor(tester, () => hasEntry('m0-renamed'), reason: 'rename');
      _step('rename');
      await scrollTo(find.text('m0-renamed'));
      await tester.longPress(find.text('m0-renamed'));
      await menuTap('Delete');
      await tester.tap(find.widgetWithText(AppButton, 'Delete'));
      await _waitFor(
        tester,
        () => find.widgetWithText(AppButton, 'Delete').evaluate().isEmpty,
        reason: 'delete confirm closed',
      );
      await _waitFor(
        tester,
        () => !hasEntry('m0-renamed'),
        reason: 'delete dir',
      );
      _step('delete');

      // §3 下载：真实文件落 App 私有 downloads，重名 (1) 后缀。
      await scrollTo(find.text('.gitconfig'));
      await tester.longPress(find.text('.gitconfig'));
      await menuTap('Download');
      await scrollTo(find.text('.gitconfig'));
      await tester.longPress(find.text('.gitconfig'));
      await menuTap('Download');
      // 下载列表产品语义为开页/手动刷新：先等引擎传输 done，再主动 load。
      final transfers = Get.find<TransfersController>();
      await _waitFor(
        tester,
        () => transfers.tasks
            .where((t) => t.state == TransferState.done)
            .length >=
            2,
        reason: 'two transfers done',
      );
      await Get.find<DownloadsController>().load();
      await _waitFor(
        tester,
        () => Get.find<DownloadsController>()
            .files
            .where((f) => f.name.startsWith('.gitconfig'))
            .length >=
            2,
        reason: 'two downloads with (1) suffix',
      );
      _step('downloads');
      expect(
        Get.find<DownloadsController>().files.map((f) => f.name),
        contains('.gitconfig (1)'),
      );
      await tester.tap(_icon(AppIcons.arrowUpDown));
      await _waitFor(
        tester,
        () => find.byType(TransfersPage).evaluate().isNotEmpty,
        reason: 'transfers page',
      );
      // 行内文案为 'Done · <bytes>' 整串，用 containing。
      await _waitFor(
        tester,
        () => find.textContaining('Done').evaluate().length >= 2,
        reason: 'transfers done',
      );
      _step('transfers done');
      await binding.takeScreenshot('06-transfers-done');

      // §4 备份：.wspbak 导出 → 错口令拒绝 → 正确口令 inspect/restore。
      final backup = Engine.instance.backup;
      final exported = await backup.export(password: 'm0-pass');
      _step('export');
      expect(exported.size, greaterThan(0));
      await expectLater(
        () => backup.inspect(exported.path, password: 'wrong'),
        throwsA(anything),
      );
      final summary = await backup.inspect(exported.path, password: 'm0-pass');
      _step('inspect');
      expect(summary.hosts, greaterThanOrEqualTo(1));
      expect(summary.encrypted, isTrue);
      await backup.restore(exported.path, password: 'm0-pass');
      _step('restore');
      await hosts.load();
      expect(
        hosts.hosts.any((h) => h.hostname == _host && h.keyContent == pem),
        isTrue,
        reason: 'restore keeps host + credential',
      );
      _step('restore verified');

      // KV 无秘密（DoD）：设备 shared_preferences 抽查。
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        // KV 含 int/bool 等非串值（getString 会 cast 崩）；串与串列表才查秘密。
        final Object? v = prefs.get(k);
        final s = switch (v) {
          String() => v,
          List() => v.join(' '),
          _ => '',
        };
        expect(s.contains('PRIVATE KEY'), isFalse, reason: k);
        expect(s.contains('m0-pass'), isFalse, reason: k);
      }
      _step('kv clean');
      await binding.takeScreenshot('07-final');
      _step('done');
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}