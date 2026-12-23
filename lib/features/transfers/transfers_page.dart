import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/downloads_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// 传输页（V2）：进行中与已完成分层卡片、方向语义色方角徽标、速率与剩余时间等宽展示。
class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TransfersController>();
    final t = context.tokens;
    return AppPage(
      title: 'transfers.title'.tr,
      subtitle: 'transfers.subtitle'.tr,
      showBack: true,
      bordered: true,
      actions: [
        Obx(
          () => AppButton(
            label: 'transfers.clear'.tr,
            variant: AppButtonVariant.ghost,
            size: AppButtonSize.sm,
            disabled: c.tasks.isEmpty,
            onPressed: () {
              c.clearFinished();
              AppToast.success('transfers.cleared'.tr);
            },
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
      ],
      body: Obx(() {
        if (c.tasks.isEmpty) {
          return AppEmpty(
            icon: AppIcons.arrowUpDown,
            title: 'transfers.emptyTitle'.tr,
            message: 'transfers.emptyMessage'.tr,
          );
        }
        final sorted = c.sorted;
        final active = sorted
            .where(
              (p) =>
                  p.state == TransferState.running ||
                  p.state == TransferState.queued,
            )
            .toList();
        final finished = sorted
            .where(
              (p) =>
                  p.state != TransferState.running &&
                  p.state != TransferState.queued,
            )
            .toList();
        final items = <Object>[
          if (active.isNotEmpty) ...[
            '${'transfers.inProgress'.tr} · ${active.length}',
            ...active,
          ],
          if (finished.isNotEmpty) ...[
            '${'transfers.finished'.tr} · ${finished.length}',
            ...finished,
          ],
        ];
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            if (item is String) {
              return Padding(
                padding: EdgeInsets.only(top: i > 0 ? AppSpacing.sm : 0),
                child: _SectionTitle(item, color: t.mutedForeground),
              );
            }
            return _TransferCard(task: item as TransferProgress);
          },
        );
      }),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.color});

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

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.task});

  final TransferProgress task;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = Get.find<TransfersController>();
    final downloads = Get.find<DownloadsController>();
    final p = task;

    final (icon, accent, bg) = switch (p.state) {
      TransferState.done => (
        AppIcons.circleCheck,
        t.success,
        t.success.withValues(alpha: 0.14),
      ),
      TransferState.failed => (
        AppIcons.circleX,
        t.destructive,
        t.destructive.withValues(alpha: 0.14),
      ),
      TransferState.running => (
        p.direction == TransferDirection.down
            ? AppIcons.download
            : AppIcons.upload,
        p.direction == TransferDirection.down ? t.primary : t.warning,
        (p.direction == TransferDirection.down ? t.primary : t.warning)
            .withValues(alpha: 0.14),
      ),
      TransferState.queued => (
        p.direction == TransferDirection.down
            ? AppIcons.download
            : AppIcons.upload,
        t.warning,
        t.warning.withValues(alpha: 0.14),
      ),
      TransferState.cancelled => (
        AppIcons.circleX,
        t.mutedForeground,
        t.well,
      ),
    };

    final eta = p.bytesPerSec > 0
        ? Fmt.eta(((p.total - p.done) / p.bytesPerSec).ceil())
        : '';

    return AppSolidScope(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(
            color: p.state == TransferState.failed
                ? t.destructive.withValues(alpha: 0.30)
                : t.cardBorder,
          ),
          boxShadow: t.cardShadow,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: AppIcon(icon, size: 17, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              AppBadge(
                                label: p.isS3 ? 'S3' : 'SFTP',
                                tone: p.isS3
                                    ? AppBadgeTone.warning
                                    : AppBadgeTone.muted,
                                monospace: true,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  p.state == TransferState.failed
                                      ? '${'transfers.failed'.tr} · ${p.error ?? ''}'
                                      : p.hostLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: p.state == TransferState.failed
                                        ? null
                                        : 'JetBrains Mono',
                                    fontSize: 11.5,
                                    color: p.state == TransferState.failed
                                        ? t.destructive
                                        : t.mutedForeground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    switch (p.state) {
                      TransferState.running => Text(
                        '${(p.fraction * 100).round()}%',
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.direction == TransferDirection.up
                              ? t.warning
                              : t.primary,
                        ),
                      ),
                      TransferState.queued => AppBadge(
                        label: 'transfers.queued'.tr,
                        tone: AppBadgeTone.warning,
                      ),
                      TransferState.failed || TransferState.cancelled =>
                        AppButton(
                          label: 'transfers.retry'.tr,
                          icon: AppIcons.refresh,
                          variant: AppButtonVariant.secondary,
                          size: AppButtonSize.sm,
                          onPressed: () => c.retry(p.id),
                        ),
                      TransferState.done => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (p.direction == TransferDirection.down)
                            AppIconButton(
                              icon: AppIcons.share,
                              tinted: true,
                              size: 34,
                              iconSize: 15,
                              color: t.onPrimaryContainer,
                              tooltip: 'transfers.share'.tr,
                              onPressed: () => downloads.share(p.localPath),
                            ),
                          const SizedBox(width: 4),
                          AppIconButton(
                            icon: AppIcons.trash,
                            size: 34,
                            iconSize: 15,
                            tooltip: 'transfers.delete'.tr,
                            onPressed: () {
                              c.remove(p.id);
                              AppToast.success('transfers.deleted'.tr);
                            },
                          ),
                        ],
                      ),
                    },
                  ],
                ),
                if (p.state == TransferState.running) ...[
                  const SizedBox(height: 11),
                  AppProgress(
                    value: p.fraction,
                    height: 6,
                    color: p.direction == TransferDirection.down
                        ? t.primarySolid
                        : t.warning,
                    gradientEnd: p.direction == TransferDirection.down
                        ? t.sky
                        : t.coral,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${Fmt.bytes(p.done)} / ${Fmt.bytes(p.total)}'
                          '${p.partTotal != null && p.partTotal! > 1 ? ' · ${'transfers.partProgress'.trParams({'cur': '${p.partIndex ?? 0}', 'total': '${p.partTotal}'})}' : ''}'
                          ' · ${Fmt.bytes(p.bytesPerSec)}/s'
                          '${eta.isEmpty ? '' : ' · ${'transfers.eta'.trParams({'t': eta})}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 11,
                            color: t.mutedForeground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'transfers.cancel'.tr,
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.sm,
                        onPressed: () => c.cancel(p.id),
                      ),
                    ],
                  ),
                ] else if (p.state == TransferState.queued) ...[
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Text(
                        Fmt.bytes(p.total),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          color: t.mutedForeground,
                        ),
                      ),
                      const Spacer(),
                      AppButton(
                        label: 'transfers.cancel'.tr,
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.sm,
                        onPressed: () => c.cancel(p.id),
                      ),
                    ],
                  ),
                ] else if (p.state == TransferState.done) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${'transfers.done'.tr} · ${Fmt.bytes(p.total)}',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11,
                      color: t.success,
                    ),
                  ),
                ] else if (p.state == TransferState.cancelled) ...[
                  const SizedBox(height: 6),
                  Text(
                    'transfers.cancelled'.tr,
                    style: TextStyle(fontSize: 11, color: t.mutedForeground),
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
