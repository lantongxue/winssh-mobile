import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:xterm/xterm.dart' hide TerminalController;

import '../../engine/api.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/field.dart';
import '../../ui/header.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/key_bar.dart';
import '../../ui/menu.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/theme.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../monitor/monitor_view.dart';
import '../monitor/terminal_monitor_strip.dart';
import 'terminal_controller.dart';

export 'terminal_controller.dart';

/// 终端页（§5.4 核心屏幕）：状态机容器，连接过程不阻塞页面。
///
/// 性能隔离：
/// - 键盘高度仅由底部 [_TerminalKeyBar] 订阅，键盘弹起/收起动画零触发终端重建；
/// - 顶栏（状态/OSC 标题）、断开横幅、终端视图（RepaintBoundary 独立层）分块订阅，
///   OSC 标题变更不重建 TerminalView。
class TerminalPage extends StatelessWidget {
  const TerminalPage({super.key});

  void _showMenu(BuildContext context, TerminalController c) {
    final t = context.tokens;
    final ready = c.entry.state.value == SessionState.ready;
    final isRegular =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;
    showAppMenu(context, [
      AppMenuEntry(
        id: 'sftp',
        label: 'session.openSftp'.tr,
        icon: AppIcons.folder,
        iconColor: t.coral,
        onTap: c.openSftp,
      ),
      AppMenuEntry(
        id: 'monitor',
        label: (isRegular && c.monitorPaneOpen.value)
            ? 'monitor.closePane'.tr
            : 'monitor.open'.tr,
        icon: AppIcons.activity,
        iconColor: t.teal,
        onTap: isRegular ? c.toggleMonitorPane : c.openMonitor,
      ),
      if (ready)
        AppMenuEntry(
          id: 'disconnect',
          label: 'sessions.disconnect'.tr,
          icon: AppIcons.power,
          iconColor: t.destructive,
          onTap: c.disconnect,
        )
      else
        AppMenuEntry(
          id: 'reconnect',
          label: 'sessions.reconnect'.tr,
          icon: AppIcons.refresh,
          iconColor: t.teal,
          onTap: c.reconnect,
        ),
      AppMenuEntry(
        id: 'copy',
        label: 'session.copyAll'.tr,
        icon: AppIcons.copy,
        iconColor: t.mutedForeground,
        onTap: c.copyAll,
      ),
      AppMenuEntry(
        id: 'fontSize',
        label: 'session.fontSize'.tr,
        icon: AppIcons.type,
        iconColor: t.sky,
        onTap: () => c.showFontSizeSheet(context),
      ),
      AppMenuEntry(
        id: 'scheme',
        label: 'session.scheme'.tr,
        icon: AppIcons.palette,
        iconColor: t.teal,
        onTap: () => c.showSchemeSheet(context),
      ),
      AppMenuEntry(
        id: 'info',
        label: 'session.info'.tr,
        icon: AppIcons.info,
        iconColor: t.mutedForeground,
        onTap: () => c.showSessionInfo(context),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TerminalController>();
    final t = context.tokens;
    return Obx(() {
      // 外层仅订阅配色变化（hostRevision + settings.terminalScheme），不订阅 OSC 标题与键盘高度。
      c.entry.hostRevision.value;
      final scheme = c.scheme;
      final surfaceBg = scheme?.background ?? t.terminalBg;
      final surfaceFg = scheme?.foreground ?? t.terminalFg;
      final lightSurface = scheme?.isLight ?? false;
      final headerBg = scheme?.background ?? t.terminalChrome;
      final header = _TerminalHeader(
        controller: c,
        headerBg: headerBg,
        surfaceFg: surfaceFg,
        lightSurface: lightSurface,
        onMenu: (ctx) => _showMenu(ctx, c),
      );
      final customHeader =
          AppStyle.isMiuix(context) || AppStyle.isForui(context);
      final isRegular =
          MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;
      final openMonitorAction = isRegular ? c.toggleMonitorPane : c.openMonitor;
      final terminalPane = Column(
        children: [
          TerminalMonitorStrip(
            entry: c.entry,
            surfaceBg: surfaceBg,
            surfaceFg: surfaceFg,
            onTap: openMonitorAction,
          ),
          _DisconnectBanner(controller: c),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _TerminalCanvas(
                  controller: c,
                  surfaceBg: surfaceBg,
                  surfaceFg: surfaceFg,
                  lightSurface: lightSurface,
                ),
                _StateOverlay(controller: c),
              ],
            ),
          ),
        ],
      );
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
          appBar: customHeader ? null : header,
          body: Column(
            children: [
              if (customHeader) header,
              Expanded(
                child: Obx(() {
                  // 无论是否宽屏都先读 monitorPaneOpen，避免短屏短路跳过 Rx 订阅。
                  final paneOpen = c.monitorPaneOpen.value;
                  final showSplit =
                      isRegular && paneOpen && c.entry.monitor != null;
                  if (!showSplit) return terminalPane;
                  return Row(
                    children: [
                      Expanded(child: terminalPane),
                      VerticalDivider(width: 1, color: t.border),
                      SizedBox(
                        width: 340,
                        child: _TerminalMonitorSplitPane(controller: c),
                      ),
                    ],
                  );
                }),
              ),
            ],
          ),
          bottomNavigationBar: _TerminalKeyBar(controller: c),
        ),
      );
    });
  }
}

class _TerminalHeader extends StatelessWidget implements PreferredSizeWidget {
  const _TerminalHeader({
    required this.controller,
    required this.headerBg,
    required this.surfaceFg,
    required this.lightSurface,
    required this.onMenu,
  });

  final TerminalController controller;
  final Color headerBg;
  final Color surfaceFg;
  final bool lightSurface;
  final void Function(BuildContext) onMenu;

  @override
  Size get preferredSize => const Size.fromHeight(61);

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    return Obx(() {
      final state = c.entry.state.value;
      final title = c.entry.terminalTitle.value;
      final isReady = state == SessionState.ready;
      final dotColor = switch (state) {
        SessionState.ready => t.teal,
        SessionState.connecting ||
        SessionState.hostkey ||
        SessionState.auth => t.warning,
        SessionState.disconnected => t.mutedForeground,
        SessionState.failed => t.destructive,
      };
      return AppHeader(
        title: c.entry.host.displayName,
        subtitle:
            '${c.entry.host.endpoint} · ${TerminalController.stateLabelOf(state)}${title != null ? ' · $title' : ''}',
        subtitleLeading: AppStatusDot(color: dotColor, size: 6, glow: isReady),
        showBack: true,
        bordered: true,
        backgroundColor: headerBg,
        foregroundColor: surfaceFg,
        actions: [
          AppIconButton(
            icon: AppIcons.keyboard,
            size: 38,
            iconSize: 18,
            color: surfaceFg,
            tooltip: 'session.focusKeyboard'.tr,
            onPressed: c.focusTerminal,
          ),
          Builder(
            builder: (menuContext) => AppIconButton(
              icon: AppIcons.ellipsisVertical,
              size: 38,
              iconSize: 18,
              color: surfaceFg,
              onPressed: () => onMenu(menuContext),
            ),
          ),
        ],
      );
    });
  }
}

class _DisconnectBanner extends StatelessWidget {
  const _DisconnectBanner({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    return Obx(() {
      if (!c.bannerVisible.value) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: t.destructive.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: t.destructive.withValues(alpha: 0.35)),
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
            AppSolidScope(
              child: AppButton(
                label: 'session.reconnect'.tr,
                size: AppButtonSize.sm,
                variant: AppButtonVariant.danger,
                onPressed: c.reconnect,
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _TerminalCanvas extends StatelessWidget {
  const _TerminalCanvas({
    required this.controller,
    required this.surfaceBg,
    required this.surfaceFg,
    required this.lightSurface,
  });

  final TerminalController controller;
  final Color surfaceBg;
  final Color surfaceFg;
  final bool lightSurface;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    return Obx(() {
      final fontSize = c.settings.terminalFontSize.value;
      final scheme = c.scheme;
      return RepaintBoundary(
        child: mui.Theme(
          data: mui.ThemeData(
            brightness: lightSurface ? Brightness.light : Brightness.dark,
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
              fontSize: fontSize,
              height: 18 / 13, // 行高 18pt @ 13pt（§7.3）
              fontFamily: 'JetBrains Mono',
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
      );
    });
  }
}

/// 键盘高度隔离层：仅键盘弹起态渲染扩展键栏，动画过程不触动终端画布重建。
class _TerminalKeyBar extends StatelessWidget {
  const _TerminalKeyBar({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (!keyboardUp) return const SizedBox.shrink();
    return RepaintBoundary(
      child: KeyBar(
        controller: controller.keyBar,
        onSend: controller.sendKey,
        onPaste: controller.paste,
        onCollapse: controller.collapseKeyboard,
      ),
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
    final surfaceFg = c.scheme?.foreground ?? t.terminalFg;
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

/// 认证卡片：终端区域内居中卡片，非全屏弹窗（§5.3 / V2 §3.3）。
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
    final cardContent = Column(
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
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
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
    );
    final Widget card = AppStyle.isMiuix(context)
        ? MiuixCard(
            cornerRadius: 24,
            insideMargin: const EdgeInsets.all(AppSpacing.xl),
            child: cardContent,
          )
        : AppStyle.isForui(context)
        ? AppSurface(
            radius: 14,
            color: t.menuSurface,
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: cardContent,
          )
        : AppSurface(
            radius: 22,
            color: t.menuSurface,
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: cardContent,
          );
    return Container(
      color: t.scrim,
      alignment: Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: card,
        ),
      ),
    );
  }
}

/// 平板横屏（RegularShell >= 600dp）终端右侧性能监控分屏面板。
/// 经终端页 [⋯] 二级菜单或迷你性能条展开/收起，不在终端标题栏增加按钮。
class _TerminalMonitorSplitPane extends StatelessWidget {
  const _TerminalMonitorSplitPane({required this.controller});

  final TerminalController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final monitor = controller.entry.monitor!;

    return ColoredBox(
      color: t.background,
      child: Column(
        children: [
          Obx(() {
            final data = monitor.telemetry.value;
            final err = monitor.error.value;
            final ready = controller.entry.state.value == SessionState.ready;
            final dotColor = ready
                ? (err != null ? t.warning : t.teal)
                : t.mutedForeground;
            return Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: t.recessed,
                border: Border(bottom: BorderSide(color: t.dividerHairline)),
              ),
              child: Row(
                children: [
                  AppStatusDot(color: dotColor, size: 7, glow: ready && err == null),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'monitor.title'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: t.foreground,
                      ),
                    ),
                  ),
                  if (data != null) ...[
                    AppBadge(
                      label: '${data.latencyMs}ms',
                      tone: data.latencyMs >= 200
                          ? AppBadgeTone.destructive
                          : (data.latencyMs >= 80
                                ? AppBadgeTone.warning
                                : AppBadgeTone.teal),
                      monospace: true,
                    ),
                    const SizedBox(width: 4),
                  ],
                  AppIconButton(
                    icon: AppIcons.refresh,
                    size: 30,
                    iconSize: 14,
                    tooltip: 'common.refresh'.tr,
                    onPressed: ready ? monitor.refreshNow : null,
                  ),
                  AppIconButton(
                    icon: AppIcons.x,
                    size: 30,
                    iconSize: 14,
                    tooltip: 'monitor.closePane'.tr,
                    onPressed: controller.toggleMonitorPane,
                  ),
                ],
              ),
            );
          }),
          Expanded(
            child: MonitorContentView(
              monitor: monitor,
              compact: true,
              onRunInTerminal: controller.focusTerminal,
            ),
          ),
        ],
      ),
    );
  }
}
