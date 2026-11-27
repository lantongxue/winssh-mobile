import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:xterm/xterm.dart';

import '../../native/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/key_bar.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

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
  final interactiveBusy = false.obs;
  final interactiveCtrls = <TextEditingController>[];
  final bannerVisible = false.obs;

  final StringBuffer _copyBuffer = StringBuffer();
  static const _copyCap = 1024 * 1024;
  final List<StreamSubscription<dynamic>> _subs = [];
  final List<Worker> _workers = [];

  SettingsController get settings => Get.find<SettingsController>();
  SessionsController get sessions => Get.find<SessionsController>();

  bool get hasSavedCreds =>
      !entry.host.promptEveryTime &&
      ((entry.host.authMethod == 'password' &&
              entry.host.password.isNotEmpty) ||
          (entry.host.authMethod == 'key' &&
              entry.host.keyContent.isNotEmpty));

  bool get showAuthCard {
    final challenge = entry.authChallenge.value;
    return entry.state.value == SessionState.auth &&
        challenge != null &&
        (challenge.failure != null || !hasSavedCreds);
  }

  bool get showInteractiveCard =>
      entry.state.value == SessionState.auth &&
      entry.interactiveChallenge.value != null;

  @override
  void onInit() {
    super.onInit();
    final id = Get.arguments as String;
    entry = sessions.byId(id)!;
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
    _subs.add(entry.session.onData.listen((data) {
      terminal.write(data);
      _appendCopy(data);
    }));
    entry.session.backlog().then((text) {
      if (text.isNotEmpty) terminal.write(text);
    });
    _workers.addAll([
      ever(entry.hostKeyChallenge, (e) {
        if (e != null) _showHostKeyDialog(e);
      }),
      ever(entry.state, _onState),
      ever(entry.interactiveChallenge, _rebuildInteractiveCtrls),
    ]);
    _rebuildInteractiveCtrls(entry.interactiveChallenge.value);
    _onState(entry.state.value);
    if (entry.hostKeyChallenge.value != null) {
      _showHostKeyDialog(entry.hostKeyChallenge.value!);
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

  void _rebuildInteractiveCtrls(InteractiveEvent? e) {
    for (final c in interactiveCtrls) {
      c.dispose();
    }
    interactiveCtrls.clear();
    if (e != null) {
      for (final _ in e.prompts) {
        interactiveCtrls.add(TextEditingController());
      }
    }
  }

  Future<void> submitAuth() async {
    authBusy.value = true;
    try {
      await sessions.submitPassword(
        entry,
        authPasswordCtrl.text,
        save: savePassword.value,
      );
    } finally {
      authBusy.value = false;
    }
  }

  Future<void> submitInteractive() async {
    interactiveBusy.value = true;
    try {
      await sessions.submitInteractive(
        entry,
        interactiveCtrls.map((c) => c.text).toList(),
      );
    } finally {
      interactiveBusy.value = false;
    }
  }

  void _showHostKeyDialog(HostKeyEvent e) {
    final ctx = Get.context;
    if (ctx == null) return;
    final t = ctx.tokens;
    final changed = e.status == HostKeyStatus.changed;
    showAppDialog(
      ctx,
      title: changed
          ? 'session.hostkeyChangedTitle'.tr
          : 'session.hostkeyUnknownTitle'.tr,
      barrierDismissible: false,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (changed) ...[
            AppIcon(AppIcons.triangleAlert, size: 28, color: t.destructive),
            const SizedBox(height: AppSpacing.md),
            Text(
              'session.hostkeyChangedMessage'.tr,
              style: TextStyle(fontSize: AppFontSize.secondary, color: t.destructive),
            ),
          ] else
            Text(
              'session.hostkeyUnknownMessage'.trParams({
                'endpoint': '${entry.host.hostname}:${entry.host.port}',
              }),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          const SizedBox(height: AppSpacing.lg),
          Text(e.keyType, style: Theme.of(ctx).textTheme.labelMedium),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  e.fingerprintSha256,
                  style: const TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: AppFontSize.secondary,
                  ),
                ),
              ),
              AppIconButton(
                icon: AppIcons.copy,
                size: 36,
                iconSize: AppIconSize.sm,
                tooltip: 'common.copy'.tr,
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: e.fingerprintSha256),
                  );
                  AppToast.success('common.copied'.tr);
                },
              ),
            ],
          ),
        ],
      ),
      actions: [
        AppButton(
          label: 'common.cancel'.tr,
          variant: AppButtonVariant.ghost,
          size: AppButtonSize.sm,
          onPressed: () {
            Navigator.of(ctx).pop();
            sessions.respondHostKey(entry, false);
          },
        ),
        AppButton(
          label: changed
              ? 'session.hostkeyConnectAnyway'.tr
              : 'session.hostkeyTrust'.tr,
          variant:
              changed ? AppButtonVariant.danger : AppButtonVariant.primary,
          size: AppButtonSize.sm,
          onPressed: () {
            Navigator.of(ctx).pop();
            sessions.respondHostKey(entry, true);
          },
        ),
      ],
    );
  }

  void copyAll() {
    Clipboard.setData(ClipboardData(text: _copyBuffer.toString()));
    AppToast.success('session.copied'.tr);
  }

  void openSftp() => Get.find<ShellController>().openSftp(entry.id);

  void disconnect() => sessions.disconnect(entry);

  Future<void> reconnect() => sessions.reconnect(entry);

  void showFontSizeSheet(BuildContext context) {
    showAppSheet(
      context,
      title: 'session.fontSize'.tr,
      child: Obx(() => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'root@prod-web-01:~# systemctl status nginx',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontFamilyFallback: const ['Noto Sans SC'],
                  fontSize: settings.terminalFontSize.value,
                  color: context.tokens.foreground,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Text('10', style: Theme.of(context).textTheme.labelSmall),
                  Expanded(
                    child: Slider(
                      value: settings.terminalFontSize.value,
                      min: 10,
                      max: 20,
                      divisions: 10,
                      label: '${settings.terminalFontSize.value.round()}pt',
                      onChanged: settings.setTerminalFontSize,
                    ),
                  ),
                  Text('20', style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            ],
          )),
    );
  }

  void showSessionInfo(BuildContext context) {
    showAppSheet(
      context,
      title: 'session.info'.tr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
        ],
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
    for (final s in _subs) {
      s.cancel();
    }
    for (final w in _workers) {
      w.dispose();
    }
    for (final c in interactiveCtrls) {
      c.dispose();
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}