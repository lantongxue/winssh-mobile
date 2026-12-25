import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/s3.dart';
import '../../domain/webdav.dart';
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
import '../../ui/surface.dart';
import '../../ui/tokens.dart';

/// 会话中心（V2）：活跃会话数胶囊 + 活跃会话卡内嵌 2 行实时终端尾输出预览 + 一键 SFTP；
/// 断开会话保留供重连。采用 ListView.builder 懒加载并移除 Opacity saveLayer。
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
      titleTrailing: Obx(() {
        final active = sessions.activeCount;
        if (active == 0) return const SizedBox.shrink();
        return AppBadge(
          label: '$active ${'hosts.filterActive'.tr}',
          tone: AppBadgeTone.teal,
        );
      }),
      actions: [
        Obx(() {
          final count = transfers.activeCount;
          return Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AppIconButton(
                  icon: AppIcons.arrowUpDown,
                  subtle: true,
                  tooltip: 'transfers.title'.tr,
                  onPressed: shell.openTransfers,
                ),
                if (count > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: IgnorePointer(
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 17,
                          minHeight: 17,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.primarySolid,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                          border: Border.all(color: t.background, width: 1.8),
                        ),
                        child: Text(
                          count > 99 ? '99+' : '$count',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: t.primaryForeground,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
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
        final active = sessions.liveEntries.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final inactive = sessions.inactiveEntries.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

        final items = <_SessionListItem>[
          if (active.isNotEmpty) ...[
            _SectionItem('${'sessions.activeSection'.tr} · ${active.length}'),
            for (final e in active) _ActiveItem(e),
          ],
          if (inactive.isNotEmpty) ...[
            _SectionItem(
              '${'sessions.disconnectedSection'.tr} · ${inactive.length}',
              topPad: active.isNotEmpty ? 8 : 0,
            ),
            for (final e in inactive) _InactiveItem(e),
          ],
        ];

        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.xl + DockInsetScope.of(context),
          ),
          itemCount: items.length,
          itemBuilder: (context, index) => switch (items[index]) {
            _SectionItem(:final title, :final topPad) => _SectionHeading(
              title,
              color: t.mutedForeground,
              topPad: topPad,
            ),
            _ActiveItem(:final entry) => _ActiveSessionCard(entry: entry),
            _InactiveItem(:final entry) => _InactiveSessionCard(entry: entry),
          },
        );
      }),
    );
  }
}

sealed class _SessionListItem {
  const _SessionListItem();
}

final class _SectionItem extends _SessionListItem {
  const _SectionItem(this.title, {this.topPad = 0});
  final String title;
  final double topPad;
}

final class _ActiveItem extends _SessionListItem {
  const _ActiveItem(this.entry);
  final SessionEntry entry;
}

final class _InactiveItem extends _SessionListItem {
  const _InactiveItem(this.entry);
  final SessionEntry entry;
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text, {required this.color, this.topPad = 0});

  final String text;
  final Color color;
  final double topPad;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 4, top: 4 + topPad, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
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
      final isS3 = e.isS3;
      final isFtp = e.isFtp;
      final isWebdav = e.isWebdav;
      final isStorage = e.isStatelessStorage;
      final _ = e.hostRevision.value;
      final minutes = DateTime.now().difference(e.createdAt).inMinutes;
      final lines = e.recentLines;
      final s3Path = e.s3Path.value;
      final s3Count = e.s3Entries.length;
      final webdavPath = e.webdavPath.value;
      final webdavCount = e.webdavEntries.length;
      final ftpPath = e.ftpPath.value;
      final ftpCount = e.ftpEntries.length;
      final itemCount = isS3
          ? s3Count
          : isFtp
          ? ftpCount
          : webdavCount;
      final webdavAuth =
          e.webdavDetectedAuth.value ?? e.host.webdavSettings.auth;
      final isS3RootList =
          isS3 && e.host.s3Settings.bucket.trim().isEmpty && s3Path == '/';
      final liveTelemetry = e.existingMonitor?.telemetry.value;
      final monitorSummary = liveTelemetry != null
          ? ' · CPU ${liveTelemetry.cpuPercent.round()}% · MEM ${liveTelemetry.mem.usedPercent.round()}%'
          : '';
      final subtitle = isS3
          ? '${'s3.preset.${e.host.s3Settings.preset}'.tr} · ${displayS3Endpoint(e.host.hostname)}'
          : isFtp
          ? '${e.host.ftpSettings.security.label} · ${e.host.endpoint}'
          : isWebdav
          ? displayWebdavEndpoint(e.host.hostname)
          : '${e.host.endpoint} · ${SessionsPage.stateLabel(state)}$monitorSummary';

      return AppSolidScope(
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: t.cardBorder),
            boxShadow: t.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.topGlow)),
            ),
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
                            color: isS3
                                ? t.warning
                                : isWebdav
                                ? t.teal
                                : SessionsPage.stateColor(context, state),
                            size: 8,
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
                                    if (isS3) ...[
                                      const SizedBox(width: 6),
                                      const AppBadge(
                                        label: 'S3',
                                        tone: AppBadgeTone.warning,
                                        monospace: true,
                                      ),
                                    ] else if (isFtp) ...[
                                      const SizedBox(width: 6),
                                      AppBadge(
                                        label:
                                            e.host.ftpSettings.security.label,
                                        tone: AppBadgeTone.teal,
                                        monospace: true,
                                      ),
                                    ] else if (isWebdav) ...[
                                      const SizedBox(width: 6),
                                      AppBadge(
                                        label: webdavAuthLabel(webdavAuth),
                                        tone: AppBadgeTone.teal,
                                        monospace: true,
                                      ),
                                    ],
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
                                  subtitle,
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
                          if (!isStorage && isReady) ...[
                            const SizedBox(width: 6),
                            Tooltip(
                              message: 'monitor.open'.tr,
                              child: Material(
                                color: t.well,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: BorderSide(color: t.cardBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => shell.openMonitor(e.id),
                                  child: SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: AppIcon(
                                        AppIcons.activity,
                                        size: 14,
                                        color: t.teal,
                                        preserveColor: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Tooltip(
                              message: 'session.openSftp'.tr,
                              child: Material(
                                color: t.well,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: BorderSide(color: t.cardBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => shell.openSftp(e.id),
                                  child: SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: AppIcon(
                                        AppIcons.folder,
                                        size: 14,
                                        color: t.coral,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (!isStorage) ...[
                            const SizedBox(width: 5),
                            Tooltip(
                              message: 'sessions.disconnect'.tr,
                              child: Material(
                                color: t.destructive.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => sessions.disconnect(e),
                                  child: SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: AppIcon(
                                        AppIcons.power,
                                        size: 14,
                                        color: t.destructive,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 5),
                          AppIconButton(
                            icon: AppIcons.x,
                            size: 30,
                            iconSize: 14,
                            tooltip: 'sessions.close'.tr,
                            onPressed: () => sessions.close(e),
                          ),
                        ],
                      ),
                    ),
                    if (isS3 || isWebdav || isFtp)
                      Container(
                        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: t.recessed,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: t.cardBorder),
                        ),
                        child: Row(
                          children: [
                            AppIcon(
                              isS3
                                  ? (isS3RootList
                                        ? AppIcons.hardDrive
                                        : AppIcons.folderOpen)
                                  : isFtp
                                  ? AppIcons.folderOpen
                                  : (webdavPath == '/'
                                        ? AppIcons.cloud
                                        : AppIcons.folderOpen),
                              size: 13.5,
                              color: isS3 ? t.warning : t.teal,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                isS3
                                    ? (isS3RootList
                                          ? 's3.allBuckets'.tr
                                          : e.s3DisplayPath)
                                    : isFtp
                                    ? ftpPath
                                    : webdavPath,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 11,
                                  color: t.foreground,
                                ),
                              ),
                            ),
                            if (itemCount > 0) ...[
                              const SizedBox(width: 8),
                              Text(
                                'sftp.itemsCount'.trParams({'n': '$itemCount'}),
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10.5,
                                  color: t.mutedForeground,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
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
                                            : t.terminalFg.withValues(
                                                alpha: 0.62,
                                              ),
                                      ),
                                    ),
                                ],
                              ),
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
      // 直接以柔和文字色呈现已断开态，避免 Opacity Widget 触发整卡 saveLayer。
      return AppSolidScope(
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: t.cardBorder),
            boxShadow: t.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.topGlow)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => shell.openSession(e.id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
                  child: Row(
                    children: [
                      AppStatusDot(
                        color: SessionsPage.stateColor(context, state),
                        size: 8,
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
                                    color: t.foreground.withValues(alpha: 0.72),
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
                        size: 30,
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
        ),
      );
    });
  }
}
