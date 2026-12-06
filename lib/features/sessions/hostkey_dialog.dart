import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 主机密钥确认对话框（V2 视觉升级：语义盾牌徽标 + 凹陷等宽指纹盒 + 防误触主次按钮）。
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
  final accent = changed ? t.destructive : t.primary;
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
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: AppIcon(
            changed ? AppIcons.shieldAlert : AppIcons.shieldCheck,
            size: 22,
            color: accent,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (changed)
          Text(
            'session.hostkeyChangedMessage'.tr,
            style: TextStyle(
              fontSize: AppFontSize.secondary,
              color: t.destructive,
              height: 1.5,
            ),
          )
        else
          Text(
            'session.hostkeyUnknownMessage'.trParams({
              'endpoint': '${entry.host.hostname}:${entry.host.port}',
            }),
            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(height: 1.5),
          ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: t.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: changed
                  ? t.destructive.withValues(alpha: 0.35)
                  : t.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppBadge(
                    label: e.keyType.toUpperCase(),
                    tone: changed
                        ? AppBadgeTone.destructive
                        : AppBadgeTone.primary,
                    monospace: true,
                  ),
                  const Spacer(),
                  AppIconButton(
                    icon: AppIcons.copy,
                    size: 28,
                    iconSize: 14,
                    color: t.primary,
                    tooltip: 'common.copy'.tr,
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: e.fingerprintSha256),
                      );
                      AppToast.success('common.copied'.tr);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SelectableText(
                e.fingerprintSha256,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11.5,
                  height: 1.5,
                  color: t.foreground,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    actions: changed
        ? [
            // 高危变更路径：默认主按钮为「取消」，「仍然连接」降级为次级危险钮。
            AppButton(
              label: 'session.hostkeyConnectAnyway'.tr,
              variant: AppButtonVariant.danger,
              size: AppButtonSize.sm,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, true);
              },
            ),
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.primary,
              size: AppButtonSize.sm,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, false);
              },
            ),
          ]
        : [
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.secondary,
              size: AppButtonSize.sm,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, false);
              },
            ),
            AppButton(
              label: 'session.hostkeyTrust'.tr,
              variant: AppButtonVariant.primary,
              size: AppButtonSize.sm,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, true);
              },
            ),
          ],
  );
}
