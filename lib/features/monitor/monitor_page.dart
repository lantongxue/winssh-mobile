import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/dialog.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/tokens.dart';
import '../sessions/hostkey_dialog.dart';
import 'monitor_view.dart';

/// 服务器性能监控独立页面（手机端二级路由 `Routes.monitor`，以及从主机/会话直达）。
///
/// 若由主机长按菜单直接连入（终端页未挂载），本页自动接管主机密钥 TOFU 与密码/口令
/// 认证弹窗，行为与 SFTP 直连保持一致。
class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  SessionEntry? _entry;
  Worker? _hostKeyWorker;
  Worker? _authWorker;
  bool _hostKeyPromptOpen = false;
  bool _authPromptOpen = false;

  String? _resolveSessionId() {
    final args = Get.arguments;
    if (args is String && args.isNotEmpty) return args;
    if (args is Map) {
      final sid = args['sessionId'];
      if (sid is String && sid.isNotEmpty) return sid;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final sid = _resolveSessionId();
    final entry = sid == null ? null : Get.find<SessionsController>().byId(sid);
    _entry = entry;
    if (entry != null && !entry.isStatelessStorage) {
      _hostKeyWorker = ever(entry.hostKeyChallenge, (e) {
        if (e == null) {
          _hostKeyPromptOpen = false;
          return;
        }
        _promptHostKey();
      });
      _authWorker = ever(entry.authChallenge, (e) {
        if (e == null) return;
        _promptAuth(e);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (entry.hostKeyChallenge.value != null) _promptHostKey();
        final auth = entry.authChallenge.value;
        if (auth != null) _promptAuth(auth);
      });
    }
  }

  @override
  void dispose() {
    _hostKeyWorker?.dispose();
    _authWorker?.dispose();
    super.dispose();
  }

  bool get _ownsPrompts {
    final e = _entry;
    return e != null && !e.terminalAttached;
  }

  bool get _hasSavedCreds {
    final h = _entry?.host;
    if (h == null) return false;
    return !h.promptEveryTime &&
        ((h.authMethod == 'password' && h.password.isNotEmpty) ||
            (h.authMethod == 'key' && h.keyContent.isNotEmpty));
  }

  void _promptHostKey() {
    final e = _entry;
    if (e == null || _hostKeyPromptOpen || !_ownsPrompts) return;
    if (e.hostKeyChallenge.value == null) return;
    _hostKeyPromptOpen = true;
    showHostKeyDialog(e);
  }

  void _promptAuth(AuthEvent event) {
    final e = _entry;
    if (e == null || _authPromptOpen || !_ownsPrompts) return;
    if (event.failure == null && _hasSavedCreds) return;
    _authPromptOpen = true;
    unawaited(_askAuth(e, event));
  }

  Future<void> _askAuth(SessionEntry entry, AuthEvent event) async {
    final keyAuth =
        entry.host.authMethod == 'key' && entry.host.keyContent.isNotEmpty;
    if (!mounted) {
      _authPromptOpen = false;
      return;
    }
    final value = await showAppTextDialog(
      context,
      title: 'session.authRequired'.tr,
      label: keyAuth ? 'edit.passphrase'.tr : 'edit.password'.tr,
      hint: keyAuth ? 'edit.passphraseHint'.tr : null,
      confirmLabel: 'session.connect'.tr,
      secure: true,
      initialError: event.failure,
      trim: false,
    );
    _authPromptOpen = false;
    if (!mounted) return;
    final sessions = Get.find<SessionsController>();
    if (value == null) {
      sessions.disconnect(entry);
      return;
    }
    if (keyAuth) {
      await sessions.submitPassphrase(entry, value);
    } else {
      await sessions.submitPassword(entry, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final entry = _entry;
    final monitor = entry?.monitor;

    if (entry == null || monitor == null) {
      return AppPage(
        title: 'monitor.title'.tr,
        showBack: true,
        bordered: true,
        body: Center(
          child: Text(
            'monitor.sessionNotFound'.tr,
            style: TextStyle(color: t.mutedForeground),
          ),
        ),
      );
    }

    return Obx(() {
      final state = entry.state.value;
      final data = monitor.telemetry.value;
      final err = monitor.error.value;
      final isReady = state == SessionState.ready;
      final dotColor = switch (state) {
        SessionState.ready => err != null ? t.warning : t.teal,
        SessionState.connecting ||
        SessionState.hostkey ||
        SessionState.auth => t.warning,
        SessionState.disconnected => t.mutedForeground,
        SessionState.failed => t.destructive,
      };
      final osLabel = data?.osInfo.compactLabel ?? '';
      final subtitle = osLabel.isNotEmpty
          ? '${entry.host.hostname} · $osLabel'
          : entry.host.endpoint;

      return AppPage(
        title: entry.host.displayName,
        subtitle: subtitle,
        subtitleLeading: AppStatusDot(
          color: dotColor,
          size: 6,
          glow: isReady && err == null,
        ),
        showBack: true,
        bordered: true,
        actions: [
          if (data != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: AppBadge(
                  label: '${data.latencyMs}ms',
                  tone: data.latencyMs >= 200
                      ? AppBadgeTone.destructive
                      : (data.latencyMs >= 80
                            ? AppBadgeTone.warning
                            : AppBadgeTone.teal),
                  monospace: true,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: AppIconButton(
              icon: AppIcons.refresh,
              subtle: true,
              tooltip: 'common.refresh'.tr,
              onPressed: isReady ? monitor.refreshNow : null,
            ),
          ),
        ],
        body: MonitorContentView(
          monitor: monitor,
          onRunInTerminal: () => Navigator.maybeOf(context)?.maybePop(),
        ),
      );
    });
  }
}
