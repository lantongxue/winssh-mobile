import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

enum AppToastType { success, error, info }

/// ui/Toast：短反馈不打断（§5.9），经 GetX snackbar 统一呈现。
abstract final class AppToast {
  static void success(String message) => _show(message, AppToastType.success);
  static void error(String message) => _show(message, AppToastType.error);
  static void info(String message) => _show(message, AppToastType.info);

  static void _show(String message, AppToastType type) {
    final context = Get.context;
    if (context == null) return;
    final t = context.tokens;
    final (icon, color) = switch (type) {
      AppToastType.success => (AppIcons.circleCheck, t.success),
      AppToastType.error => (AppIcons.circleAlert, t.destructive),
      AppToastType.info => (AppIcons.info, t.primary),
    };
    Get.showSnackbar(
      GetSnackBar(
        messageText: Row(
          children: [
            AppIcon(icon, size: AppIconSize.sm, color: color),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: AppFontSize.secondary,
                  color: t.foreground,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: t.popover,
        borderColor: t.border,
        borderWidth: 1,
        borderRadius: AppRadius.md,
        margin: const EdgeInsets.all(AppSpacing.lg),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(milliseconds: 2200),
        animationDuration: AppMotion.fast,
        isDismissible: true,
        dismissDirection: DismissDirection.horizontal,
        boxShadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
    );
  }
}