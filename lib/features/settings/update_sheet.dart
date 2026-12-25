import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../state/update_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/sheet.dart';
import '../../ui/tokens.dart';
import '../../updater/update_models.dart';
import '../../utils/format.dart';

/// 弹出「发现新版本」更新弹层（手机底部抽屉 / 平板居中卡片，三套视觉体系自动适配）。
///
/// 下载状态来自全局 [UpdateController.downloadState]：关闭弹层后下载继续进行，
/// 重新打开立即续看进度与操作。
Future<void> showUpdateSheet(
  BuildContext context,
  AvailableUpdate update,
) async {
  final controller = Get.find<UpdateController>();
  if (controller.sheetOpen) return;
  controller.sheetOpen = true;
  try {
    await showAppSheet<void>(
      context,
      title: 'update.title'.tr,
      leading: AppIconTile(
        icon: AppIcons.downloadFill,
        color: context.tokens.sky,
      ),
      titleTrailing: AppBadge(
        label: 'v${update.version}',
        tone: AppBadgeTone.primary,
        monospace: true,
      ),
      maxHeightFraction: 0.86,
      maxWidth: 520,
      child: _UpdateSheetBody(update: update),
    );
  } finally {
    controller.sheetOpen = false;
  }
}

class _UpdateSheetBody extends StatelessWidget {
  const _UpdateSheetBody({required this.update});

  final AvailableUpdate update;

  @override
  Widget build(BuildContext context) {
    final c = Get.find<UpdateController>();
    final t = context.tokens;

    return Obx(() {
      final info = c.appInfo.value;
      final rawState = c.downloadState.value;
      // 仅在状态属于当前目标版本时展示对应进度，避免旧版本状态串显示。
      final state =
          rawState.version.isEmpty || rawState.version == update.version
          ? rawState
          : UpdateDownloadState.idle;

      final isAndroid = info.isAndroid;
      final isIos = info.isIos;
      final asset = update.asset;
      final hasVerifiedDownloadableAsset =
          isAndroid &&
          asset != null &&
          asset.url.isNotEmpty &&
          asset.sha256.isNotEmpty;

      final effectiveManualReason = _resolveManualReason(
        state: state,
        isAndroid: isAndroid,
        isIos: isIos,
        asset: asset,
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _VersionMetaStrip(
            currentVersion: info.version,
            update: update,
            showAssetSize: isAndroid && asset != null && asset.size > 0,
          ),
          if (state.phase != UpdatePhase.idle ||
              effectiveManualReason != null) ...[
            const SizedBox(height: AppSpacing.md),
            _StatusCard(
              state: state,
              manualReason: effectiveManualReason,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 88, maxHeight: 248),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: t.muted.withValues(alpha: t.isDark ? 0.55 : 0.72),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: t.cardBorder),
                ),
                child: SingleChildScrollView(
                  child: _ReleaseNotesView(notes: update.notes),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _ActionFooter(
            update: update,
            state: state,
            hasVerifiedDownloadableAsset: hasVerifiedDownloadableAsset,
            manualReason: effectiveManualReason,
          ),
        ],
      );
    });
  }

  UpdateManualReason? _resolveManualReason({
    required UpdateDownloadState state,
    required bool isAndroid,
    required bool isIos,
    required ReleaseAsset? asset,
  }) {
    if (state.phase == UpdatePhase.manual && state.manualReason != null) {
      return state.manualReason;
    }
    if (isIos) return UpdateManualReason.iosPlatform;
    if (!isAndroid) return UpdateManualReason.unsupportedPlatform;
    if (asset == null || asset.url.isEmpty) return UpdateManualReason.noAsset;
    if (asset.sha256.isEmpty) return UpdateManualReason.missingChecksum;
    return null;
  }
}

class _VersionMetaStrip extends StatelessWidget {
  const _VersionMetaStrip({
    required this.currentVersion,
    required this.update,
    required this.showAssetSize,
  });

  final String currentVersion;
  final AvailableUpdate update;
  final bool showAssetSize;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final date = _formatPublishedDate(update.publishedAt);
    final asset = update.asset;

    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'update.available'.trParams({'version': update.version}),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        AppBadge(
          label: 'v$currentVersion → v${update.version}',
          tone: AppBadgeTone.muted,
          monospace: true,
        ),
        if (showAssetSize && asset != null)
          AppBadge(
            label: Fmt.bytes(asset.size),
            tone: AppBadgeTone.sky,
            monospace: true,
          ),
        if (date != null)
          Text(
            date,
            style: TextStyle(
              fontSize: 11.5,
              color: t.mutedForeground,
              fontFamily: 'JetBrains Mono',
            ),
          ),
      ],
    );
  }

  String? _formatPublishedDate(String raw) {
    if (raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return null;
    final y = parsed.year.toString().padLeft(4, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    final d = parsed.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.state,
    required this.manualReason,
  });

  final UpdateDownloadState state;
  final UpdateManualReason? manualReason;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.verifying) {
      final isVerifying = state.phase == UpdatePhase.verifying;
      final progressText = isVerifying
          ? 'update.verifying'.tr
          : (state.total != null && state.total! > 0
                ? 'update.downloadingTotal'.trParams({
                    'downloaded': Fmt.bytes(state.downloaded),
                    'total': Fmt.bytes(state.total!),
                    'speed': '${Fmt.bytes(state.speed)}/s',
                  })
                : 'update.downloading'.trParams({
                    'size': Fmt.bytes(state.downloaded),
                    'speed': '${Fmt.bytes(state.speed)}/s',
                  }));
      final pct = state.fraction != null
          ? '${(state.fraction! * 100).round()}%'
          : null;

      return Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: t.primary.withValues(alpha: t.isDark ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: t.primary.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    progressText,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: t.foreground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!isVerifying && pct != null)
                  Text(
                    pct,
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'JetBrains Mono',
                      fontWeight: FontWeight.w600,
                      color: t.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppProgress(
              value: isVerifying ? null : state.fraction,
              height: 6,
            ),
          ],
        ),
      );
    }

    if (state.phase == UpdatePhase.ready) {
      return _BannerRow(
        icon: AppIcons.circleCheckFill,
        color: t.success,
        bg: t.success.withValues(alpha: t.isDark ? 0.14 : 0.10),
        text: 'update.ready'.tr,
      );
    }

    if (state.phase == UpdatePhase.installing) {
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: t.muted,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            AppSpinner(size: 15, color: t.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                'update.installing'.tr,
                style: TextStyle(fontSize: 12.5, color: t.foreground),
              ),
            ),
          ],
        ),
      );
    }

    if (state.phase == UpdatePhase.failed) {
      return _BannerRow(
        icon: AppIcons.circleAlertFill,
        color: t.destructive,
        bg: t.destructive.withValues(alpha: t.isDark ? 0.14 : 0.10),
        text: state.errorMessage ?? 'update.downloadFailed'.tr,
      );
    }

    if (manualReason != null) {
      final isInfo = manualReason == UpdateManualReason.iosPlatform;
      final accent = isInfo ? t.sky : t.warning;
      return _BannerRow(
        icon: isInfo ? AppIcons.infoFill : AppIcons.triangleAlertFill,
        color: accent,
        bg: accent.withValues(alpha: t.isDark ? 0.14 : 0.10),
        text: _manualReasonText(manualReason!),
      );
    }

    return const SizedBox.shrink();
  }

  String _manualReasonText(UpdateManualReason reason) => switch (reason) {
    UpdateManualReason.iosPlatform => 'update.manual.ios'.tr,
    UpdateManualReason.noAsset => 'update.noAsset'.tr,
    UpdateManualReason.missingChecksum => 'update.manual.missingChecksum'.tr,
    UpdateManualReason.installPermissionDenied =>
      'update.manual.permissionDenied'.tr,
    UpdateManualReason.unsupportedPlatform => 'update.manual.unsupported'.tr,
  };
}

class _BannerRow extends StatelessWidget {
  const _BannerRow({
    required this.icon,
    required this.color,
    required this.bg,
    required this.text,
  });

  final String icon;
  final Color color;
  final Color bg;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(
              icon,
              size: 15,
              color: color,
              preserveColor: true,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: color, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionFooter extends StatelessWidget {
  const _ActionFooter({
    required this.update,
    required this.state,
    required this.hasVerifiedDownloadableAsset,
    required this.manualReason,
  });

  final AvailableUpdate update;
  final UpdateDownloadState state;
  final bool hasVerifiedDownloadableAsset;
  final UpdateManualReason? manualReason;

  @override
  Widget build(BuildContext context) {
    final c = Get.find<UpdateController>();
    final hasReadyPackage =
        state.packagePath != null && state.packagePath!.isNotEmpty;

    final Widget primaryButton;
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.verifying ||
        state.phase == UpdatePhase.installing) {
      primaryButton = AppButton(
        label: 'update.working'.tr,
        loading: true,
        disabled: true,
        expanded: true,
      );
    } else if (state.phase == UpdatePhase.ready && hasReadyPackage) {
      primaryButton = AppButton(
        label: 'update.install'.tr,
        icon: AppIcons.check,
        expanded: true,
        onPressed: () => unawaited(c.installReady()),
      );
    } else if (manualReason == UpdateManualReason.installPermissionDenied &&
        hasReadyPackage) {
      primaryButton = AppButton(
        label: 'update.retryInstall'.tr,
        icon: AppIcons.check,
        expanded: true,
        onPressed: () => unawaited(c.installReady()),
      );
    } else if (hasVerifiedDownloadableAsset && manualReason == null) {
      primaryButton = AppButton(
        label: state.phase == UpdatePhase.failed
            ? 'common.retry'.tr
            : 'update.download'.tr,
        icon: AppIcons.download,
        expanded: true,
        onPressed: () => unawaited(c.startDownload(update)),
      );
    } else {
      primaryButton = AppButton(
        label: 'update.openRelease'.tr,
        icon: AppIcons.externalLink,
        expanded: true,
        disabled: update.externalPageUrl.isEmpty,
        onPressed: () => unawaited(c.openReleasePage(update)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        primaryButton,
        const SizedBox(height: AppSpacing.sm),
        if (state.phase == UpdatePhase.downloading)
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'update.cancelDownload'.tr,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  expanded: true,
                  onPressed: c.cancelDownload,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'update.backgroundDownload'.tr,
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.sm,
                  expanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          )
        else if (manualReason == UpdateManualReason.installPermissionDenied &&
            hasReadyPackage)
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'update.openRelease'.tr,
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.sm,
                  expanded: true,
                  disabled: update.externalPageUrl.isEmpty,
                  onPressed: () => unawaited(c.openReleasePage(update)),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'update.later'.tr,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  expanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'update.skip'.tr,
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.sm,
                  expanded: true,
                  disabled: state.isBusy,
                  onPressed: () {
                    unawaited(c.skipVersion(update.version));
                    Navigator.of(context).pop();
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'update.later'.tr,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  expanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// 轻量发版日志 Markdown 渲染器（支持标题、列表、粗体、行内代码、链接文本）。
class _ReleaseNotesView extends StatelessWidget {
  const _ReleaseNotesView({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final trimmed = notes.trim();
    if (trimmed.isEmpty) {
      return Text(
        'update.noNotes'.tr,
        style: TextStyle(fontSize: 13, color: t.mutedForeground, height: 1.5),
      );
    }

    final lines = trimmed.split('\n');
    final children = <Widget>[];
    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final stripped = line.trim();
      if (stripped.isEmpty) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: 6));
        }
        continue;
      }

      if (stripped.startsWith('### ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(
              stripped.substring(4).trim(),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: t.foreground,
                height: 1.4,
              ),
            ),
          ),
        );
      } else if (stripped.startsWith('## ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              stripped.substring(3).trim(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: t.foreground,
                height: 1.35,
              ),
            ),
          ),
        );
      } else if (stripped.startsWith('# ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              stripped.substring(2).trim(),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: t.foreground,
                height: 1.35,
              ),
            ),
          ),
        );
      } else if (stripped.startsWith('- ') || stripped.startsWith('* ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: t.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _inlineSpan(stripped.substring(2).trim(), t),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: t.foreground,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text.rich(
              _inlineSpan(stripped, t),
              style: TextStyle(
                fontSize: 12.5,
                color: t.mutedForeground,
                height: 1.5,
              ),
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  TextSpan _inlineSpan(String text, AppTokens t) {
    final pattern = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`|\[([^\]]+)\]\(([^)]+)\)');
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: match.group(1),
            style: TextStyle(fontWeight: FontWeight.w600, color: t.foreground),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2),
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11.5,
              color: t.primary,
            ),
          ),
        );
      } else if (match.group(3) != null) {
        spans.add(
          TextSpan(
            text: match.group(3),
            style: TextStyle(color: t.primary),
          ),
        );
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(children: spans);
  }
}
