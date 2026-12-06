import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/tokens.dart';

/// 会话中心（V2）：活跃会话卡内嵌 2 行实时终端尾输出预览 + 一键 SFTP；断开会话保留供重连。
class SessionsPage extends StatelessWidget {
  const SessionsPage({super.key});

  static Color stateColor(BuildContext context, SessionState state) {
    final t = context.tokens;
    return switch (state) {
      SessionState.ready => t.teal,
      SessionState.connecting ||
      SessionState.hostkey ||
      SessionState.auth => t.warning,
      SessionState.disconnected => t.mutedForeground,
      SessionState.failed => t.destructive,
    };
  }

  static String stateLabel(SessionState state) => switch (state) {
    SessionState.ready => 'session.stateReady'.tr,
    SessionState.connecting => 'session.stateConnecting'.tr,
    SessionState.hostkey => 'session.stateHostkey'.tr,
    SessionState.auth => 'session.stateAuth'.tr,
    SessionState.disconnected => 'session.stateDisconnected'.tr,
    SessionState.failed => 'session.stateFailed'.tr,
  };

  @override
  Widget build(BuildContext context) {
    final sessions = Get.find<SessionsController>();
    final transfers = Get.find<TransfersController>();
    final shell = Get.find<ShellController>();
    final t = context.tokens;
    return AppPage(
      title: 'sessions.title'.tr,
      large: true,
      actions: [
        Obx(() {
          final count = transfers.activeCount;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              AppIconButton(
                icon: AppIcons.arrowUpDown,
                tooltip: 'transfers.title'.tr,
                onPressed: shell.openTransfers,
              ),
              if (count > 0)
                Positioned(
                  right: 4,
                  top: 4,
                  child: AppBadge(
                    label: '$count',
                    tone: AppBadgeTone.primary,
                    monospace: true,
                  ),
                ),
            ],
          );
        }),
        const SizedBox(width: AppSpacing.xs),
      ],
      body: Obx(() {
        if (sessions.entries.isEmpty) {
          return AppEmpty(
            icon: AppIcons.terminal,
            title: 'sessions.emptyTitle'.tr,
            message: 'sessions.emptyMessage'.tr,
          );
        }
        final active =
            sessions.entries
                .where(
                  (e) =>
                      e.state.value != SessionState.disconnected &&
                      e.state.value != SessionState.failed,
                )
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final inactive =
            sessions.entries
                .where(
                  (e) =>
                      e.state.value == SessionState.disconnected ||
                      e.state.value == SessionState.failed,
                )
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

        return ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.xl + DockInsetScope.of(context),
          ),
          children: [
            if (active.isNotEmpty) ...[
              _SectionHeading(
                '${'sessions.activeSection'.tr} · ${active.length}',
                color: t.mutedForeground,
              ),
              for (final e in active) _ActiveSessionCard(entry: e),
            ],
            if (inactive.isNotEmpty) ...[
              if (active.isNotEmpty) const SizedBox(height: AppSpacing.sm),
              _SectionHeading(
                '${'sessions.disconnectedSection'.tr} · ${inactive.length}',
                color: t.mutedForeground,
              ),
              for (final e in inactive) _InactiveSessionCard(entry: e),
            ],
          ],
        );
      }),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// V2 活跃会话卡片：发光状态点 + 快捷 SFTP + 底部 2 行实时终端预览盒。
class _ActiveSessionCard extends StatelessWidget {
  const _ActiveSessionCard({required this.entry});

  final SessionEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sessions = Get.find<SessionsController>();
    final shell = Get.find<ShellController>();
    final e = entry;

    return Obx(() {
      final state = e.state.value;
      final isReady = state == SessionState.ready;
      final minutes = DateTime.now().difference(e.createdAt).inMinutes;
      final lines = e.recentLines;
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: t.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => shell.openSession(e.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 11, 10, 9),
                  child: Row(
                    children: [
                      AppStatusDot(
                        color: SessionsPage.stateColor(context, state),
                        size: 9,
                        glow: isReady,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    e.host.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                AppBadge(
                                  label: 'sessions.duration'.trParams({
                                    'n': '$minutes',
                                  }),
                                  tone: isReady
                                      ? AppBadgeTone.teal
                                      : AppBadgeTone.warning,
                                  monospace: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${e.host.endpoint} · ${SessionsPage.stateLabel(state)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 11,
                                color: t.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isReady) ...[
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'session.openSftp'.tr,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => shell.openSftp(e.id),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: t.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: t.border),
                              ),
                              alignment: Alignment.center,
                              child: AppIcon(
                                AppIcons.folder,
                                size: 14,
                                color: t.coral,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'sessions.disconnect'.tr,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => sessions.disconnect(e),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: t.destructive.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: AppIcon(
                              AppIcons.power,
                              size: 14,
                              color: t.destructive,
                            ),
                          ),
                        ),
                      ),
                      AppIconButton(
                        icon: AppIcons.x,
                        size: 32,
                        iconSize: 14,
                        tooltip: 'sessions.close'.tr,
                        onPressed: () => sessions.close(e),
                      ),
                    ],
                  ),
                ),
                // V2 迷你终端尾输出预览框（恒深背景，一眼识别当前现场）。
                Container(
                  margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: t.previewBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.keycapBorder),
                  ),
                  child: lines.isEmpty
                      ? Text(
                          'sessions.noPreview'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10.5,
                            color: t.terminalFg.withValues(alpha: 0.45),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              Text(
                                lines[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10.5,
                                  height: 1.45,
                                  color: i == lines.length - 1
                                      ? t.terminalFg
                                      : t.terminalFg.withValues(alpha: 0.62),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _InactiveSessionCard extends StatelessWidget {
  const _InactiveSessionCard({required this.entry});

  final SessionEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sessions = Get.find<SessionsController>();
    final shell = Get.find<ShellController>();
    final e = entry;

    return Obx(() {
      final state = e.state.value;
      final minutes = DateTime.now().difference(e.createdAt).inMinutes;
      return Opacity(
        opacity: 0.82,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: t.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => shell.openSession(e.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(13, 11, 8, 11),
                child: Row(
                  children: [
                    AppStatusDot(
                      color: SessionsPage.stateColor(context, state),
                      size: 9,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.host.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: t.foreground.withValues(alpha: 0.85),
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${e.host.user} · ${'sessions.duration'.trParams({'n': '$minutes'})} · ${SessionsPage.stateLabel(state)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: t.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppButton(
                      label: 'sessions.reconnect'.tr,
                      icon: AppIcons.refresh,
                      variant: AppButtonVariant.secondary,
                      size: AppButtonSize.sm,
                      onPressed: () => sessions.reconnect(e),
                    ),
                    AppIconButton(
                      icon: AppIcons.x,
                      size: 32,
                      iconSize: 14,
                      tooltip: 'sessions.close'.tr,
                      onPressed: () => sessions.close(e),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
