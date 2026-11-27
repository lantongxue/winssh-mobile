import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../state/downloads_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// 传输页（§5.6）：进度/速度/剩余时间、取消/重试、完成分享/删除。
class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TransfersController>();
    return AppPage(
      title: 'transfers.title'.tr,
      showBack: true,
      actions: [
        Obx(() => AppButton(
              label: 'transfers.clear'.tr,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              disabled: c.tasks.isEmpty,
              onPressed: () {
                c.clearFinished();
                AppToast.success('transfers.cleared'.tr);
              },
            )),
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
        final list = c.sorted;
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) => _TransferRow(task: list[i]),
        );
      }),
    );
  }
}

class _TransferRow extends StatelessWidget {
  const _TransferRow({required this.task});

  final TransferProgress task;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = Get.find<TransfersController>();
    final downloads = Get.find<DownloadsController>();
    final p = task;
    final directionIcon =
        p.direction == TransferDirection.down ? AppIcons.arrowDown : AppIcons.arrowUp;
    final stateColor = switch (p.state) {
      TransferState.done => t.success,
      TransferState.failed => t.destructive,
      TransferState.running => t.primary,
      TransferState.queued => t.warning,
      TransferState.cancelled => t.mutedForeground,
    };
    final eta = p.bytesPerSec > 0
        ? Fmt.eta(((p.total - p.done) / p.bytesPerSec).ceil())
        : '';
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(directionIcon, size: AppIconSize.md, color: stateColor),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.fileName,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    Text(
                      p.hostLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              switch (p.state) {
                TransferState.running ||
                TransferState.queued =>
                  AppButton(
                    label: 'transfers.cancel'.tr,
                    variant: AppButtonVariant.secondary,
                    size: AppButtonSize.sm,
                    onPressed: () => c.cancel(p.id),
                  ),
                TransferState.failed ||
                TransferState.cancelled =>
                  AppButton(
                    label: 'transfers.retry'.tr,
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
                          size: 36,
                          iconSize: AppIconSize.sm,
                          tooltip: 'transfers.share'.tr,
                          onPressed: () => downloads.share(p.localPath),
                        ),
                      AppIconButton(
                        icon: AppIcons.trash,
                        size: 36,
                        iconSize: AppIconSize.sm,
                        tooltip: 'transfers.delete'.tr,
                        onPressed: () async {
                          if (p.localPath.isNotEmpty) {
                            await downloads.delete(p.localPath);
                          }
                          AppToast.success('transfers.deleted'.tr);
                        },
                      ),
                    ],
                  ),
              },
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          switch (p.state) {
            TransferState.running => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppProgress(value: p.fraction),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Text(
                        '${(p.fraction * 100).round()}% · ${Fmt.bytes(p.done)}/${Fmt.bytes(p.total)}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      const Spacer(),
                      Text(
                        '${Fmt.bytes(p.bytesPerSec)}/s${eta.isEmpty ? '' : ' · ${'transfers.eta'.trParams({'t': eta})}'}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ],
              ),
            TransferState.queued => Text(
                'transfers.queued'.tr,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: t.warning),
              ),
            TransferState.done => Text(
                '${'transfers.done'.tr} · ${Fmt.bytes(p.total)}',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: t.success),
              ),
            TransferState.failed => Text(
                '${'transfers.failed'.tr} · ${p.error ?? ''}',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: t.destructive),
              ),
            TransferState.cancelled => Text(
                'transfers.cancelled'.tr,
                style: Theme.of(context).textTheme.labelSmall,
              ),
          },
        ],
      ),
    );
  }
}