import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:xterm/xterm.dart' hide TerminalController;

import '../../native/api.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/field.dart';
import '../../ui/header.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/key_bar.dart';
import '../../ui/menu.dart';
import '../../ui/surface.dart';
import '../../ui/theme.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'terminal_controller.dart';

export 'terminal_controller.dart';

/// 终端页（§5.4 核心屏幕）：状态机容器，连接过程不阻塞页面；
/// 终端 surface 恒深色（§7.4），状态栏内容强制浅色。
class TerminalPage extends StatelessWidget {
  const TerminalPage({super.key});

  TerminalTheme _terminalTheme(AppTokens t) => TerminalTheme(
        cursor: TerminalPalette.cursor,
        selectionCursor: TerminalPalette.cursor,
        selection: TerminalPalette.selection,
        foreground: TerminalPalette.foreground,
        background: TerminalPalette.background,
        black: TerminalPalette.black,
        white: TerminalPalette.white,
        red: TerminalPalette.red,
        green: TerminalPalette.green,
        yellow: TerminalPalette.yellow,
        blue: TerminalPalette.blue,
        magenta: TerminalPalette.magenta,
        cyan: TerminalPalette.cyan,
        brightBlack: TerminalPalette.brightBlack,
        brightRed: TerminalPalette.brightRed,
        brightGreen: TerminalPalette.brightGreen,
        brightYellow: TerminalPalette.brightYellow,
        brightBlue: TerminalPalette.brightBlue,
        brightMagenta: TerminalPalette.brightMagenta,
        brightCyan: TerminalPalette.brightCyan,
        brightWhite: TerminalPalette.brightWhite,
        searchHitBackground: t.primary.withValues(alpha: 0.3),
        searchHitBackgroundCurrent: t.primary.withValues(alpha: 0.5),
        searchHitForeground: TerminalPalette.foreground,
      );

  void _showMenu(BuildContext context, TerminalController c) {
    final ready = c.entry.state.value == SessionState.ready;
    showAppMenu(context, [
      AppMenuEntry(
        id: 'sftp',
        label: 'session.openSftp'.tr,
        icon: AppIcons.folder,
        onTap: c.openSftp,
      ),
      if (ready)
        AppMenuEntry(
          id: 'disconnect',
          label: 'sessions.disconnect'.tr,
          icon: AppIcons.power,
          onTap: c.disconnect,
        )
      else
        AppMenuEntry(
          id: 'reconnect',
          label: 'sessions.reconnect'.tr,
          icon: AppIcons.refresh,
          onTap: c.reconnect,
        ),
      AppMenuEntry(
        id: 'copy',
        label: 'session.copyAll'.tr,
        icon: AppIcons.copy,
        onTap: c.copyAll,
      ),
      AppMenuEntry(
        id: 'fontSize',
        label: 'session.fontSize'.tr,
        icon: AppIcons.type,
        onTap: () => c.showFontSizeSheet(context),
      ),
      AppMenuEntry(
        id: 'info',
        label: 'session.info'.tr,
        icon: AppIcons.info,
        onTap: () => c.showSessionInfo(context),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TerminalController>();
    final t = context.tokens;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: t.terminalBg,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Obx(() {
        final state = c.entry.state.value;
        final title = c.entry.terminalTitle.value;
        return Scaffold(
          backgroundColor: t.terminalBg,
          appBar: AppHeader(
            title: c.entry.host.displayName,
            subtitle:
                '${c.entry.host.endpoint} · ${TerminalController.stateLabelOf(state)}${title != null ? ' · $title' : ''}',
            showBack: true,
            backgroundColor: t.terminalBg,
            foregroundColor: t.terminalFg,
            actions: [
              AppIconButton(
                icon: AppIcons.keyboard,
                color: t.terminalFg,
                tooltip: 'session.focusKeyboard'.tr,
                onPressed: c.focusTerminal,
              ),
              Builder(
                builder: (menuContext) => AppIconButton(
                  icon: AppIcons.ellipsisVertical,
                  color: t.terminalFg,
                  onPressed: () => _showMenu(menuContext, c),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              if (c.bannerVisible.value)
                Container(
                  color: t.destructive.withValues(alpha: 0.15),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      AppIcon(
                        AppIcons.wifiOff,
                        size: AppIconSize.sm,
                        color: t.destructive,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'session.disconnectedBanner'.tr,
                          style: TextStyle(
                            fontSize: AppFontSize.secondary,
                            color: t.destructive,
                          ),
                        ),
                      ),
                      AppButton(
                        label: 'session.reconnect'.tr,
                        size: AppButtonSize.sm,
                        variant: AppButtonVariant.secondary,
                        onPressed: c.reconnect,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // xterm fork 内部选择工具条用 material_ui 控件：
                    // 供一套深色 material_ui Theme，避免回退默认浅色观感。
                    mui.Theme(
                      data: mui.ThemeData(
                        brightness: Brightness.dark,
                        colorScheme: mui.ColorScheme.dark(
                          primary: t.primary,
                          surface: t.terminalBg,
                          onSurface: t.terminalFg,
                        ),
                      ),
                      child: TerminalView(
                        c.terminal,
                        theme: _terminalTheme(t),
                        textStyle: TerminalStyle(
                          fontSize: c.settings.terminalFontSize.value,
                          height: 18 / 13, // 行高 18pt @ 13pt（§7.3）
                          fontFamily: 'JetBrains Mono',
                          fontFamilyFallback: const ['Noto Sans SC'],
                        ),
                        focusNode: c.focusNode,
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        keyboardType: TextInputType.visiblePassword,
                        enableSuggestions: false,
                        deleteDetection: true,
                      ),
                    ),
                    _StateOverlay(controller: c),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: keyboardUp
              ? KeyBar(
                  controller: c.keyBar,
                  onSend: c.sendKey,
                  onPaste: c.paste,
                  onCollapse: c.collapseKeyboard,
                )
              : null,
        );
      }),
    );
  }
}

/// 各状态在终端区域内联呈现（§5.3），不阻塞页面。
class _StateOverlay extends StatelessWidget {
  const _StateOverlay({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    final state = c.entry.state.value;
    switch (state) {
      case SessionState.ready:
      case SessionState.disconnected:
        return const SizedBox.shrink();
      case SessionState.connecting:
      case SessionState.hostkey:
        return _CenterMessage(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSpinner(color: t.primary),
              const SizedBox(height: AppSpacing.lg),
              Text(
                TerminalController.stateLabelOf(state),
                style: TextStyle(
                  fontSize: AppFontSize.secondary,
                  color: t.terminalFg,
                ),
              ),
            ],
          ),
        );
      case SessionState.auth:
        if (c.showInteractiveCard) return _InteractiveCard(controller: c);
        if (c.showAuthCard) return _AuthCard(controller: c);
        return _CenterMessage(
          child: AppSpinner(color: t.primary),
        );
      case SessionState.failed:
        return _CenterMessage(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(AppIcons.circleAlert, size: 32, color: t.destructive),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'session.failedMessage'.trParams({
                  'reason': c.entry.reason.value ?? '',
                }),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppFontSize.secondary,
                  color: t.terminalFg,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'session.retry'.tr,
                icon: AppIcons.refresh,
                size: AppButtonSize.sm,
                onPressed: c.reconnect,
              ),
            ],
          ),
        );
    }
  }
}

class _CenterMessage extends StatelessWidget {
  const _CenterMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.tokens.terminalBg.withValues(alpha: 0.85),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// 认证卡片：终端区域内居中卡片，非全屏弹窗（§5.3）。
class _AuthCard extends StatelessWidget {
  const _AuthCard({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    final failure = c.entry.authChallenge.value?.failure;
    return _CenterMessage(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AppSurface(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.entry.host.endpoint,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'session.authRequired'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: c.authPasswordCtrl,
                  label: 'edit.password'.tr,
                  secure: true,
                  autofocus: true,
                  onSubmitted: (_) => c.submitAuth(),
                ),
                Obx(() => AppCheckboxLabel(
                      value: c.savePassword.value,
                      label: 'edit.savePassword'.tr,
                      onChanged: (v) => c.savePassword.value = v,
                    )),
                const SizedBox(height: AppSpacing.sm),
                Obx(() => AppButton(
                      label: 'session.connect'.tr,
                      expanded: true,
                      loading: c.authBusy.value,
                      onPressed: c.submitAuth,
                    )),
                if (failure != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'session.lastFailure'.trParams({'reason': failure}),
                    style: TextStyle(
                      fontSize: AppFontSize.caption,
                      color: t.destructive,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// keyboard-interactive 问答表单（服务器 prompts 驱动，§5.3）。
class _InteractiveCard extends StatelessWidget {
  const _InteractiveCard({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final challenge = c.entry.interactiveChallenge.value!;
    return _CenterMessage(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: AppSurface(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  challenge.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (challenge.instruction.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    challenge.instruction,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                for (var i = 0; i < challenge.prompts.length; i++) ...[
                  AppTextField(
                    controller: c.interactiveCtrls[i],
                    label: challenge.prompts[i].prompt,
                    secure: !challenge.prompts[i].echo,
                    keyboardType: challenge.prompts[i].echo
                        ? TextInputType.number
                        : null,
                    autofocus: i == 0,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                Obx(() => AppButton(
                      label: 'session.connect'.tr,
                      expanded: true,
                      loading: c.interactiveBusy.value,
                      onPressed: c.submitInteractive,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}