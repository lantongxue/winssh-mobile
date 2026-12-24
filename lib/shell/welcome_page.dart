import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

import '../domain/s3.dart';
import '../domain/webdav.dart';
import '../engine/api.dart';
import '../features/hosts/host_actions.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../ui/button.dart';
import '../ui/icons.dart';
import '../ui/os_icon.dart';
import '../ui/style.dart';
import '../ui/surface.dart';
import '../ui/tokens.dart';
import 'shell_controller.dart';

/// 常规壳内容栏根页（V3）：
/// - 有主机时呈现「最近连接 · 快速进入」舰队总览 2 列网格（活跃会话附带实时尾输出直跳）；
/// - 无主机时呈现品牌徽标冷启动引导（新建主机 + `.wspbak` 备份恢复）。
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hosts = Get.find<HostsController>();
    final sessions = Get.find<SessionsController>();
    final shell = Get.find<ShellController>();

    return Scaffold(
      backgroundColor: t.background,
      body: Obx(() {
        final recent = hosts.recentConnectable.take(4).toList(growable: false);
        if (recent.isEmpty) {
          return _EmptyWelcome(shell: shell);
        }
        final activeCount = sessions.activeCount;
        final totalHosts = hosts.hosts.length;
        final totalGroups = hosts.groups.length;
        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'welcome.recentTitle'.tr,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.35,
                                  ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'welcome.fleetSummary'.trParams({
                                'hosts': '$totalHosts',
                                'groups': '$totalGroups',
                                'active': '$activeCount',
                              }),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: t.mutedForeground),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      AppButton(
                        label: 'edit.newGroup'.tr,
                        icon: AppIcons.folderPlus,
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.sm,
                        onPressed: () => showCreateGroupDialog(context),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'hosts.add'.tr,
                        icon: AppIcons.plus,
                        size: AppButtonSize.sm,
                        onPressed: () => shell.openHostEdit(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 520 ? 2 : 1;
                      final cardWidth =
                          (constraints.maxWidth - (cols - 1) * 12) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final host in recent)
                            SizedBox(
                              width: cardWidth,
                              child: _FleetOverviewCard(
                                host: host,
                                groupName: hosts.groupNameOf(host.groupId),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _FleetOverviewCard extends StatelessWidget {
  const _FleetOverviewCard({required this.host, required this.groupName});

  final HostRow host;
  final String groupName;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bordered = !AppStyle.isMiuix(context);
    final sessions = Get.find<SessionsController>();
    final shell = Get.find<ShellController>();
    final radius = t.hostCardRadius;

    return Obx(() {
      final liveSession = sessions.activeSessionForHost(host.id);
      final isLive = liveSession != null;
      final groupLabel = groupName.isEmpty ? 'hosts.ungrouped'.tr : groupName;
      final s3Bucket = host.s3Settings.bucket.trim();
      final webdavRoot = host.webdavSettings.root.trim();
      final endpoint = host.isS3
          ? '${s3Bucket.isNotEmpty ? s3Bucket : 's3.allBuckets'.tr} · ${displayS3Endpoint(host.hostname)}'
          : host.isWebdav
          ? '${displayWebdavEndpoint(host.hostname)}${webdavRoot.isNotEmpty ? ' · $webdavRoot' : ''}'
          : host.isEasyTier
          ? host.hostname
          : (host.port == 22 || host.port <= 0
                ? '${host.user}@${host.hostname}'
                : host.endpoint);
      final borderSide = isLive
          ? BorderSide(color: t.tealRing)
          : (bordered ? BorderSide(color: t.cardBorder) : BorderSide.none);

      return AppSolidScope(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: t.cardShadow,
          ),
          child: Material(
            color: t.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: borderSide,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                if (liveSession != null) {
                  shell.openSession(liveSession.id);
                } else {
                  shell.connectHost(host);
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        OsPlatformTile(
                          kind: host.kind,
                          platform: host.platform,
                          connectable: host.connectable,
                          live: isLive,
                          s3RootMode: host.isS3 && s3Bucket.isEmpty,
                          size: 36,
                          radius: 10,
                        ),
                        if (isLive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: t.tealSoft,
                              borderRadius: BorderRadius.circular(
                                AppRadius.full,
                              ),
                            ),
                            child: Text(
                              'session.stateReady'.tr,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: t.teal,
                                height: 1.05,
                              ),
                            ),
                          )
                        else if (host.isS3)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: t.warningSoft,
                              borderRadius: BorderRadius.circular(
                                AppRadius.full,
                              ),
                            ),
                            child: Text(
                              'S3',
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: t.warning,
                                height: 1.05,
                              ),
                            ),
                          )
                        else if (host.isWebdav)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: t.tealSoft,
                              borderRadius: BorderRadius.circular(
                                AppRadius.full,
                              ),
                            ),
                            child: Text(
                              'WebDAV',
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: t.teal,
                                height: 1.05,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      host.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: t.foreground,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$endpoint · $groupLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11.5,
                        color: t.mutedForeground,
                      ),
                    ),
                    if (liveSession != null) ...[
                      const SizedBox(height: 10),
                      Obx(() {
                        final isS3 = liveSession.isS3;
                        final isWebdav = liveSession.isWebdav;
                        final tail = isS3
                            ? (liveSession.s3Path.value == '/' &&
                                      liveSession.host.s3Settings.bucket
                                          .trim()
                                          .isEmpty
                                  ? 's3.allBuckets'.tr
                                  : liveSession.s3DisplayPath)
                            : isWebdav
                            ? liveSession.webdavDisplayPath
                            : (liveSession.recentLines.isNotEmpty
                                  ? liveSession.recentLines.last
                                  : 'sessions.noPreview'.tr);
                        final prefix = isS3
                            ? 'S3 '
                            : isWebdav
                            ? 'DAV '
                            : r'$ ';
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: t.termMiniBg,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: t.dividerHairline),
                          ),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: prefix,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: isS3 ? t.warning : t.teal,
                                  ),
                                ),
                                TextSpan(
                                  text: tail,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 10.5,
                                    color: t.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }),
                    ],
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

class _EmptyWelcome extends StatelessWidget {
  const _EmptyWelcome({required this.shell});

  final ShellController shell;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      t.sky.withValues(alpha: 0.18),
                      t.primary.withValues(alpha: 0.05),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: SvgPicture.asset('assets/logo.svg', width: 72, height: 72),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'welcome.title'.tr,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'welcome.message'.tr,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: t.mutedForeground,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              AppButton(
                label: 'hosts.add'.tr,
                icon: AppIcons.plus,
                expanded: true,
                onPressed: () => shell.openHostEdit(),
              ),
              const SizedBox(height: 9),
              AppButton(
                label: 'hosts.restoreBackup'.tr,
                icon: AppIcons.upload,
                variant: AppButtonVariant.secondary,
                expanded: true,
                onPressed: shell.openBackup,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
