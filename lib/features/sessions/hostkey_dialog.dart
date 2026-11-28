import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/sessions_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 主机密钥确认对话框（§5.3 / §6.4）。
///
/// 终端页与「仅 SFTP」直连共用：任一入口收到 challenge 都由当前负责的
/// 页面调用一次（终端页优先；无终端页时 SFTP 页负责）。
void showHostKeyDialog(SessionEntry entry) {
  final ctx = Get.context;
  if (ctx == null) return;
  final sessions = Get.find<SessionsController>();
  final e = entry.hostKeyChallenge.value;
  if (e == null) return;
  final t = ctx.tokens;
  final changed = e.status == HostKeyStatus.changed;
  showAppDialog(
    ctx,
    title: changed
        ? 'session.hostkeyChangedTitle'.tr
        : 'session.hostkeyUnknownTitle'.tr,
    barrierDismissible: false,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (changed) ...[
          AppIcon(AppIcons.triangleAlert, size: 28, color: t.destructive),
          const SizedBox(height: AppSpacing.md),
          Text(
            'session.hostkeyChangedMessage'.tr,
            style: TextStyle(
              fontSize: AppFontSize.secondary,
              color: t.destructive,
            ),
          ),
        ] else
          Text(
            'session.hostkeyUnknownMessage'.trParams({
              'endpoint': '${entry.host.hostname}:${entry.host.port}',
            }),
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
        const SizedBox(height: AppSpacing.lg),
        Text(e.keyType, style: Theme.of(ctx).textTheme.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: SelectableText(
                e.fingerprintSha256,
                style: const TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: AppFontSize.secondary,
                ),
              ),
            ),
            AppIconButton(
              icon: AppIcons.copy,
              size: 36,
              iconSize: AppIconSize.sm,
              tooltip: 'common.copy'.tr,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: e.fingerprintSha256));
                AppToast.success('common.copied'.tr);
              },
            ),
          ],
        ),
      ],
    ),
    actions: [
      AppButton(
        label: 'common.cancel'.tr,
        variant: AppButtonVariant.ghost,
        size: AppButtonSize.sm,
        onPressed: () {
          Navigator.of(ctx).pop();
          sessions.respondHostKey(entry, false);
        },
      ),
      AppButton(
        label: changed
            ? 'session.hostkeyConnectAnyway'.tr
            : 'session.hostkeyTrust'.tr,
        variant: changed ? AppButtonVariant.danger : AppButtonVariant.primary,
        size: AppButtonSize.sm,
        onPressed: () {
          Navigator.of(ctx).pop();
          sessions.respondHostKey(entry, true);
        },
      ),
    ],
  );
}
