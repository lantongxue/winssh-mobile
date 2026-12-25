import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:xterm/xterm.dart';

import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/icons.dart';
import '../../ui/key_bar.dart';
import '../../ui/sheet.dart';
import '../../ui/slider.dart';
import '../../ui/surface.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import '../sessions/hostkey_dialog.dart';
import '../settings/terminal_scheme_sheet.dart';

/// 终端页控制器：会话状态机的视图侧（§5.3 / §5.4）。
/// 会话全局存活，页面只是视图；重开页面回放 backlog（§4.3）。
class TerminalController extends GetxController {
  late final SessionEntry entry;
  late final Terminal terminal;
  final keyBar = KeyBarController();
  final focusNode = FocusNode();

  final authPasswordCtrl = TextEditingController();
  final savePassword = false.obs;
  final authBusy = false.obs;
  final bannerVisible = false.obs;
  final monitorPaneOpen = false.obs;

  final StringBuffer _copyBuffer = StringBuffer();
  final StringBuffer _terminalPending = StringBuffer();
  static const _copyCap = 1024 * 1024;
  static const _terminalBatchCap = 64 * 1024;
  static const _terminalBatchWindow = Duration(milliseconds: 8);
  Timer? _terminalBatchTimer;
  final List<StreamSubscription<dynamic>> _subs = [];
  final List<Worker> _workers = [];

  SettingsController get settings => Get.find<SettingsController>();
  SessionsController get sessions => Get.find<SessionsController>();
  HostsController get hosts => Get.find<HostsController>();

  /// 这条会话现在生效的配色：主机挑的优先，没挑跟全局，全局也没挑是默认档
  /// （null → VS Code Dark+ 恒深，桌面端 AnsiPalette::for_host 同一条链）。
  /// 视图在 Obx 里读它前须先订阅 entry.hostRevision 与 settings.terminalScheme。
  TerminalScheme? get scheme =>
      TerminalSchemes.find(entry.host.terminalScheme) ??
      TerminalSchemes.find(settings.terminalScheme.value);

  bool get hasSavedCreds =>
      !entry.host.promptEveryTime &&
      ((entry.host.authMethod == 'password' &&
              entry.host.password.isNotEmpty) ||
          (entry.host.authMethod == 'key' && entry.host.keyContent.isNotEmpty));

  bool get showAuthCard {
    final challenge = entry.authChallenge.value;
    return entry.state.value == SessionState.auth &&
        challenge != null &&
        (challenge.failure != null || !hasSavedCreds);
  }

  @override
  void onInit() {
    super.onInit();
    final id = Get.arguments as String;
    entry = sessions.byId(id)!;
    entry.terminalAttached = true;
    terminal = Terminal(
      maxLines: settings.scrollback.value,
      onOutput: _onTerminalOutput,
      onResize: (w, h, _, _) {
        if (entry.state.value != SessionState.ready) return;
        if (!entry.shellOpened) {
          entry.shellOpened = true;
          entry.session.openShell(w, h);
        } else {
          entry.session.resize(w, h);
        }
      },
      onBell: () {
        if (settings.bellHaptics.value) HapticFeedback.mediumImpact();
      },
      onTitleChange: (t) => entry.terminalTitle.value = t,
    );
    _subs.add(
      entry.session.onData.listen((data) {
        _queueTerminalData(data);
        _appendCopy(data);
      }),
    );
    entry.session.backlog().then((text) {
      if (text.isNotEmpty) terminal.write(text);
    });
    _workers.addAll([
      ever(entry.hostKeyChallenge, (e) {
        if (e != null) showHostKeyDialog(entry);
      }),
      ever(entry.state, _onState),
    ]);
    _onState(entry.state.value);
    // onInit 经 Get.find 在 TerminalPage.build 内同步执行：此刻若 hostkey
    // 挑战已到达（本地/低延迟服务器握手快于首帧），直接 showDialog 会在
    // build 期间 push 路由 → setState during build 崩溃。延到帧后展示。
    if (entry.hostKeyChallenge.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isClosed) return;
        if (entry.hostKeyChallenge.value != null) showHostKeyDialog(entry);
      });
    }
  }

  void _onState(SessionState state) {
    bannerVisible.value = state == SessionState.disconnected;
    if (state == SessionState.ready) {
      HapticFeedback.lightImpact();
      // 真实引擎的 ready 常晚于布局稳定（TOFU 人工应答/握手耗时），
      // onResize 不再触发 → _shell 永不打开、终端空屏（M0 真机 gate 发现）。
      // ready 时按当前 cols/rows 主动补开一次；onResize 路径保留作后续 resize。
      if (!entry.shellOpened) {
        entry.shellOpened = true;
        entry.session.openShell(terminal.viewWidth, terminal.viewHeight);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!focusNode.hasFocus) focusNode.requestFocus();
      });
    }
  }

  void _appendCopy(String data) {
    _copyBuffer.write(data);
    if (_copyBuffer.length > _copyCap) {
      final text = _copyBuffer.toString();
      _copyBuffer
        ..clear()
        ..write(text.substring(text.length - _copyCap));
    }
  }

  void _queueTerminalData(String data) {
    if (data.isEmpty || isClosed) return;
    _terminalPending.write(data);
    if (_terminalPending.length >= _terminalBatchCap) {
      _terminalBatchTimer?.cancel();
      _terminalBatchTimer = null;
      _flushTerminalData();
      return;
    }
    _terminalBatchTimer ??= Timer(_terminalBatchWindow, _flushTerminalData);
  }

  void _flushTerminalData() {
    _terminalBatchTimer = null;
    if (_terminalPending.isEmpty || isClosed) return;
    final data = _terminalPending.toString();
    _terminalPending.clear();
    terminal.write(data);
  }

  void _onTerminalOutput(String data) {
    // 断线期间键入忽略（不缓存，避免重连后误执行，§5.4）。
    if (entry.state.value != SessionState.ready) return;
    entry.session.write(keyBar.apply(data));
  }

  /// 扩展栏合成键：方向键尊重 DECCKM 应用模式（由组件状态决定）。
  void sendKey(String data) {
    if (entry.state.value != SessionState.ready) return;
    var out = data;
    if (terminal.cursorKeysMode &&
        out.startsWith('\x1b[') &&
        out.length == 3 &&
        'ABCD'.contains(out[2])) {
      out = '\x1bO${out[2]}';
    }
    entry.session.write(out);
  }

  Future<void> paste() async {
    if (entry.state.value != SessionState.ready) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) terminal.paste(text);
  }

  void focusTerminal() => focusNode.requestFocus();

  void collapseKeyboard() => focusNode.unfocus();

  Future<void> submitAuth() async {
    authBusy.value = true;
    try {
      if (entry.host.authMethod == 'key' && entry.host.keyContent.isNotEmpty) {
        // 私钥主机的认证卡片输入的是口令（§5.3）。
        await sessions.submitPassphrase(
          entry,
          authPasswordCtrl.text,
          save: savePassword.value,
        );
      } else {
        await sessions.submitPassword(
          entry,
          authPasswordCtrl.text,
          save: savePassword.value,
        );
      }
    } finally {
      authBusy.value = false;
    }
  }

  void copyAll() {
    Clipboard.setData(ClipboardData(text: _copyBuffer.toString()));
    AppToast.success('session.copied'.tr);
  }

  void openSftp() => Get.find<ShellController>().openSftp(entry.id);

  void openMonitor() => Get.find<ShellController>().openMonitor(entry.id);

  void toggleMonitorPane() => monitorPaneOpen.value = !monitorPaneOpen.value;

  void disconnect() => sessions.disconnect(entry);

  Future<void> reconnect() => sessions.reconnect(entry);

  void showFontSizeSheet(BuildContext context) {
    final t = context.tokens;
    showAppSheet(
      context,
      title: 'session.fontSize'.tr,
      leadingIcon: AppIcons.type,
      leadingIconColor: t.sky,
      child: Obx(() {
        final size = settings.terminalFontSize.value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.previewBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.cardBorder),
              ),
              child: Text(
                'root@prod-web-01:~# systemctl status nginx',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: size,
                  height: 1.4,
                  color: t.terminalFg,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Text(
                  '10',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppSlider(
                    value: size,
                    min: 10,
                    max: 20,
                    divisions: 10,
                    label: '${size.round()}pt',
                    onChanged: settings.setTerminalFontSize,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '20',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    color: t.mutedForeground,
                  ),
                ),
              ],
            ),
          ],
        );
      }),
    );
  }

  /// 会话内换配色（桌面端 save_terminal_scheme 同语义）：先本会话生效，
  /// 再写回这台主机（hosts.terminal_scheme）；落库失败只报一声，颜色已经换了。
  Future<void> setTerminalScheme(String id) async {
    final normalized = TerminalSchemes.find(id)?.id ?? '';
    if (normalized == entry.host.terminalScheme) return;
    final updated = entry.host.copyWith(terminalScheme: normalized);
    entry.host = updated;
    entry.hostRevision.value++;
    try {
      await hosts.updateHost(updated);
    } catch (_) {
      AppToast.error('scheme.saveFailed'.tr);
    }
  }

  void showSchemeSheet(BuildContext context) {
    showTerminalSchemeSheet(
      context,
      selected: entry.host.terminalScheme,
      followLabel: 'scheme.followGlobal'.tr,
      onSelected: setTerminalScheme,
    );
  }

  void showSessionInfo(BuildContext context) {
    final t = context.tokens;
    final rows = [
      _InfoRow(label: 'session.infoHost'.tr, value: entry.host.endpoint),
      _InfoRow(
        label: 'session.infoState'.tr,
        value: stateLabelOf(entry.state.value),
      ),
      _InfoRow(
        label: 'session.infoCreated'.tr,
        value: Fmt.dateTime(entry.createdAt),
      ),
      _InfoRow(label: 'session.infoId'.tr, value: entry.id),
    ];
    showAppSheet(
      context,
      title: 'session.info'.tr,
      leadingIcon: AppIcons.info,
      leadingIconColor: t.sky,
      child: AppSolidScope(
        child: Container(
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.cardBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                rows[i],
                if (i < rows.length - 1)
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: t.dividerHairline,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String stateLabelOf(SessionState state) => switch (state) {
    SessionState.ready => 'session.stateReady'.tr,
    SessionState.connecting => 'session.stateConnecting'.tr,
    SessionState.hostkey => 'session.stateHostkey'.tr,
    SessionState.auth => 'session.stateAuth'.tr,
    SessionState.disconnected => 'session.stateDisconnected'.tr,
    SessionState.failed => 'session.stateFailed'.tr,
  };

  @override
  void onClose() {
    entry.terminalAttached = false;
    _terminalBatchTimer?.cancel();
    _terminalBatchTimer = null;
    _terminalPending.clear();
    for (final s in _subs) {
      s.cancel();
    }
    for (final w in _workers) {
      w.dispose();
    }
    authPasswordCtrl.dispose();
    focusNode.dispose();
    keyBar.dispose();
    super.onClose();
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: t.mutedForeground),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 12.5,
                color: t.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
