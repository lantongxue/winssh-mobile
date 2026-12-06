import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:xterm/xterm.dart' hide TerminalController;

import '../../engine/api.dart';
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

/// 终端页（§5.4 核心屏幕）：状态机容器，连接过程不阻塞页面。
/// 终端 surface 默认恒深（§7.4）；挑定配色方案后整面（页头/状态栏/导航栏）
/// 跟随方案底色，浅色方案下状态栏内容随之转深。
class TerminalPage extends StatelessWidget {
  const TerminalPage({super.key});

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
        id: 'scheme',
        label: 'session.scheme'.tr,
        icon: AppIcons.palette,
        onTap: () => c.showSchemeSheet(context),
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
    return Obx(() {
      final state = c.entry.state.value;
      final title = c.entry.terminalTitle.value;
      // 配色订阅：会话内主机偏好变更（hostRevision）+ 全局配色变更
      // （c.scheme 内读 settings.terminalScheme）。
      c.entry.hostRevision.value;
      final scheme = c.scheme;
      final surfaceBg = scheme?.background ?? t.terminalBg;
      final surfaceFg = scheme?.foreground ?? t.terminalFg;
      final lightSurface = scheme?.isLight ?? false;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (lightSurface
                    ? SystemUiOverlayStyle.dark
                    : SystemUiOverlayStyle.light)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: surfaceBg,
                  systemNavigationBarIconBrightness: lightSurface
                      ? Brightness.dark
                      : Brightness.light,
                ),
        child: Scaffold(
          backgroundColor: surfaceBg,
          appBar: AppHeader(
            title: c.entry.host.displayName,
            subtitle:
                '${c.entry.host.endpoint} · ${TerminalController.stateLabelOf(state)}${title != null ? ' · $title' : ''}',
            showBack: true,
            backgroundColor: surfaceBg,
            foregroundColor: surfaceFg,
            actions: [
              if (state == SessionState.ready)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: 'session.openSftp'.tr,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: c.openSftp,
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(
                            color: (lightSurface ? t.primary : t.sky)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: (lightSurface ? t.primary : t.sky)
                                  .withValues(alpha: 0.30),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(
                                AppIcons.folder,
                                size: 13,
                                color: lightSurface ? t.primary : t.sky,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'session.sftpShort'.tr,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: lightSurface ? t.primary : t.sky,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              AppIconButton(
                icon: AppIcons.keyboard,
                color: surfaceFg,
                tooltip: 'session.focusKeyboard'.tr,
                onPressed: c.focusTerminal,
              ),
              Builder(
                builder: (menuContext) => AppIconButton(
                  icon: AppIcons.ellipsisVertical,
                  color: surfaceFg,
                  onPressed: () => _showMenu(menuContext, c),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              if (c.bannerVisible.value)
                Container(
                  margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: t.destructive.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: t.destructive.withValues(alpha: 0.35),
                    ),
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
                            fontWeight: FontWeight.w500,
                            color: t.destructive,
                          ),
                        ),
                      ),
                      AppButton(
                        label: 'session.reconnect'.tr,
                        size: AppButtonSize.sm,
                        variant: AppButtonVariant.danger,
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
                    // 供一套跟随终端面的 material_ui Theme（默认深；浅色方案随方案）。
                    mui.Theme(
                      data: mui.ThemeData(
                        brightness: lightSurface
                            ? Brightness.light
                            : Brightness.dark,
                        colorScheme: lightSurface
                            ? mui.ColorScheme.light(
                                primary: t.primary,
                                surface: surfaceBg,
                                onSurface: surfaceFg,
                              )
                            : mui.ColorScheme.dark(
                                primary: t.primary,
                                surface: surfaceBg,
                                onSurface: surfaceFg,
                              ),
                      ),
                      child: TerminalView(
                        c.terminal,
                        theme: buildTerminalTheme(t, scheme: scheme),
                        textStyle: TerminalStyle(
                          fontSize: c.settings.terminalFontSize.value,
                          height: 18 / 13, // 行高 18pt @ 13pt（§7.3）
                          fontFamily: 'JetBrains Mono',
                          // 桌面端 CJK 回退（宋体点阵不平滑）；移动端 null
                          // 走 xterm 默认表。见 SystemFonts。
                          fontFamilyFallback:
                              SystemFonts.terminalFallback ??
                              const TerminalStyle().fontFamilyFallback,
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
        ),
      );
    });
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
    // 终端面文字色随生效配色（父级 Obx 订阅配色变更后会重建本组件）。
    final surfaceFg = c.scheme?.foreground ?? t.terminalFg;
    // 独立 Obx：认证失败更新时 state 不变（auth→auth），父级 Obx
    // 只读 state 不会重建；auth 分支经 showAuthCard 订阅挑战值，
    // 失败文案才及时渲染（M0 认证走查发现）。
    return Obx(() {
      final state = c.entry.state.value;
      switch (state) {
        case SessionState.ready:
        case SessionState.disconnected:
          return const SizedBox.shrink();
        case SessionState.connecting:
        case SessionState.hostkey:
          return _CenterMessage(
            controller: c,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSpinner(color: t.primary),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  TerminalController.stateLabelOf(state),
                  style: TextStyle(
                    fontSize: AppFontSize.secondary,
                    color: surfaceFg,
                  ),
                ),
              ],
            ),
          );
        case SessionState.auth:
          if (c.showAuthCard) return _AuthCard(controller: c);
          return _CenterMessage(
            controller: c,
            child: AppSpinner(color: t.primary),
          );
        case SessionState.failed:
          return _CenterMessage(
            controller: c,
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
                    color: surfaceFg,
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
    });
  }
}

class _CenterMessage extends StatelessWidget {
  const _CenterMessage({required this.controller, required this.child});

  final TerminalController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bg = controller.scheme?.background ?? context.tokens.terminalBg;
    return Container(
      color: bg.withValues(alpha: 0.85),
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
    final keyAuth =
        c.entry.host.authMethod == 'key' && c.entry.host.keyContent.isNotEmpty;
    return _CenterMessage(
      controller: c,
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
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: t.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: AppIcon(
                        AppIcons.lock,
                        size: 16,
                        color: t.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.entry.host.endpoint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontFamily: 'JetBrains Mono',
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'session.authRequired'.tr,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: t.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: c.authPasswordCtrl,
                  label: keyAuth ? 'edit.passphrase'.tr : 'edit.password'.tr,
                  secure: true,
                  autofocus: true,
                  onSubmitted: (_) => c.submitAuth(),
                ),
                Obx(
                  () => AppCheckboxLabel(
                    value: c.savePassword.value,
                    label: keyAuth
                        ? 'edit.rememberPassphrase'.tr
                        : 'edit.savePassword'.tr,
                    onChanged: (v) => c.savePassword.value = v,
                  ),
                ),
                if (failure != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: AppIcon(
                          AppIcons.circleX,
                          size: 14,
                          color: t.destructive,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'session.lastFailure'.trParams({'reason': failure}),
                          style: TextStyle(
                            fontSize: AppFontSize.caption,
                            color: t.destructive,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Obx(
                  () => AppButton(
                    label: 'session.connect'.tr,
                    expanded: true,
                    loading: c.authBusy.value,
                    onPressed: c.submitAuth,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
