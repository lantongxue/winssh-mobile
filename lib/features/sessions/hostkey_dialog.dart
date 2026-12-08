import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 主机密钥确认对话框（V2 §3.1/3.2：顶部 40×40 语义盾牌徽标 + 凹陷等宽指纹盒 + 等宽主次按钮）。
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
    icon: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: AppIcon(
        changed ? AppIcons.shieldAlert : AppIcons.shieldCheck,
        size: 21,
        color: accent,
      ),
    ),
    title: changed
        ? 'session.hostkeyChangedTitle'.tr
        : 'session.hostkeyUnknownTitle'.tr,
    titleColor: changed ? t.destructive : null,
    borderColor: changed ? t.destructive.withValues(alpha: 0.45) : null,
    equalWidthActions: true,
    barrierDismissible: false,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
              color: t.mutedForeground,
              height: 1.5,
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppSolidScope(
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: t.recessed,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: changed
                    ? t.destructive.withValues(alpha: 0.35)
                    : t.cardBorder,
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
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        Clipboard.setData(
                          ClipboardData(text: e.fingerprintSha256),
                        );
                        AppToast.success('common.copied'.tr);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(AppIcons.copy, size: 13, color: t.primary),
                            const SizedBox(width: 4),
                            Text(
                              'common.copy'.tr,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: t.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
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
              expanded: true,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, true);
              },
            ),
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.primary,
              size: AppButtonSize.sm,
              expanded: true,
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
              expanded: true,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, false);
              },
            ),
            AppButton(
              label: 'session.hostkeyTrust'.tr,
              variant: AppButtonVariant.primary,
              size: AppButtonSize.sm,
              expanded: true,
              onPressed: () {
                Navigator.of(ctx).pop();
                sessions.respondHostKey(entry, true);
              },
            ),
          ],
  );
}
