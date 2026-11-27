import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

enum AppToastType { success, error, info }

/// ui/Toast：liquid glass 短反馈不打断（§5.9，GlassToast 瞬态玻璃浮层）。
/// 图标一律 Lucide SVG（token 着色），语义色随类型；双端同一形态。
abstract final class AppToast {
  static void success(String message) => _show(message, AppToastType.success);
  static void error(String message) => _show(message, AppToastType.error);
  static void info(String message) => _show(message, AppToastType.info);

  static void _show(String message, AppToastType type) {
    final context = _toastContext();
    if (context == null) return;
    final t = context.tokens;
    final (icon, color, glassType) = switch (type) {
      AppToastType.success => (
        AppIcons.circleCheck,
        t.success,
        GlassToastType.success,
      ),
      AppToastType.error => (
        AppIcons.circleAlert,
        t.destructive,
        GlassToastType.error,
      ),
      AppToastType.info => (AppIcons.info, t.primary, GlassToastType.info),
    };
    GlassToast.show(
      context,
      message: message,
      type: glassType,
      icon: AppIcon(icon, size: AppIconSize.sm, color: color),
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
