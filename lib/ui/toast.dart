import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'tokens.dart';

enum AppToastType { success, error, info }

/// ui/Toast：liquid glass 短反馈不打断（§5.9，GlassToast 瞬态玻璃浮层）。
/// 图标用 Cupertino 字形，语义色由 GlassToastType 原生驱动；双端同一形态。
abstract final class AppToast {
  static void success(String message) => _show(message, AppToastType.success);
  static void error(String message) => _show(message, AppToastType.error);
  static void info(String message) => _show(message, AppToastType.info);

  static void _show(String message, AppToastType type) {
    final context = _toastContext();
    if (context == null) return;
    final (icon, glassType) = switch (type) {
      AppToastType.success => (AppIcons.circleCheck, GlassToastType.success),
      AppToastType.error => (AppIcons.circleAlert, GlassToastType.error),
      AppToastType.info => (AppIcons.info, GlassToastType.info),
    };
    // 经典体系：M3 snackbar（inverseSurface 面、8 圆角、floating）。
    if (AppStyle.isClassic(context)) {
      final t = AppTokens.of(context);
      final accent = switch (type) {
        AppToastType.success => t.success,
        AppToastType.error => t.destructive,
        AppToastType.info => t.primary,
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: t.inverseSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          duration: const Duration(milliseconds: 2200),
          content: Row(
            children: [
              AppIcon(icon, size: AppIconSize.sm, color: accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: t.inverseOnSurface),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    GlassToast.show(
      context,
      message: message,
      type: glassType,
      icon: AppIcon(icon, size: AppIconSize.sm),
      position: GlassToastPosition.bottom,
      duration: const Duration(milliseconds: 2200),
    );
  }

  /// GlassToast 经 Overlay.of(context) 插入。新版 Overlay.of 基于
  /// _RenderTheaterMarker（位于 entry 内容层），Navigator / _Theater / entry
  /// 自身 context 均在 marker 之上而不可用。自根 Navigator 向下钻取首个
  /// Overlay.maybeOf 命中的 context（即 marker 之下的页面内容），稳健且
  /// Theme/token 可解析。
  static BuildContext? _toastContext() {
    final root = Get.key.currentState?.context;
    if (root is! Element) return null;
    BuildContext? found;
    void visit(Element e) {
      if (found != null) return;
      if (Overlay.maybeOf(e) != null) {
        found = e;
        return;
      }
      e.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return found;
  }
}
