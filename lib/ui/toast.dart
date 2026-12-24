import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

enum AppToastType { success, error, info }

/// ui/Toast：短反馈不打断当前操作。
/// 图标使用 Cupertino 字形，语义色按消息类型驱动。
abstract final class AppToast {
  /// HyperOS 体系全局 Snackbar 队列，由 [AppMiuixToastHost] 挂载消费。
  static final MiuixSnackbarHostState _miuixSnackbarState =
      MiuixSnackbarHostState();
  static int _miuixHostCount = 0;

  /// Forui 体系全局 FToaster 上下文，由 [AppForuiToastHost] 挂载维护。
  static BuildContext? _foruiToastContext;

  static void success(String message) => _show(message, AppToastType.success);
  static void error(String message) => _show(message, AppToastType.error);
  static void info(String message) => _show(message, AppToastType.info);

  static void _show(String message, AppToastType type) {
    final context = _toastContext();
    if (context == null) return;
    // Forui 体系：原版 FToaster + showFToast + FToast（1px 描边浮卡 + 语义图标）。
    if (AppStyle.isForui(context)) {
      final t = context.tokens;
      final icon = switch (type) {
        AppToastType.success => AppIcons.circleCheck,
        AppToastType.error => AppIcons.circleAlert,
        AppToastType.info => AppIcons.info,
      };
      final variant = type == AppToastType.error
          ? FToastVariant.destructive
          : FToastVariant.primary;
      final iconColor = switch (type) {
        AppToastType.success => t.teal,
        AppToastType.error => t.destructive,
        AppToastType.info => t.foreground,
      };
      final hostCtx = _foruiToastContext;
      if (hostCtx != null && hostCtx.mounted) {
        showFToast(
          context: hostCtx,
          variant: variant,
          alignment: FToastAlignment.topCenter,
          duration: const Duration(milliseconds: 2200),
          icon: AppIcon(icon, size: AppIconSize.sm, color: iconColor),
          title: Text(message),
        );
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          duration: const Duration(milliseconds: 2200),
          content: ForuiThemeBridge(
            child: FToast(
              variant: variant,
              icon: AppIcon(icon, size: AppIconSize.sm, color: iconColor),
              title: Text(message),
            ),
          ),
        ),
      );
      return;
    }
    // HyperOS 体系：原版 MiuixSnackbar（超椭圆 + 支持水平滑出关闭）。
    if (AppStyle.isMiuix(context)) {
      if (_miuixHostCount > 0) {
        _miuixSnackbarState.showSnackbar(
          message,
          duration: const MiuixSnackbarDuration.custom(2200),
        );
        return;
      }
      final mc = MiuixTheme.of(context).colors;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: mc.surfaceContainer,
          elevation: 4,
          shape: const MiuixSquircleBorder(
            cornerRadius: MiuixSnackbarDefaults.cornerRadius,
          ),
          duration: const Duration(milliseconds: 2200),
          content: MiuixText(
            message,
            style: MiuixTheme.of(context).textStyles.body2,
            color: mc.onSurfaceContainer,
          ),
        ),
      );
      return;
    }
    final icon = switch (type) {
      AppToastType.success => AppIcons.circleCheck,
      AppToastType.error => AppIcons.circleAlert,
      AppToastType.info => AppIcons.info,
    };
    // 经典体系：V2 悬浮胶囊 toast（menuSurface + borderStrong 描边，visual-v2 .toast）。
    if (AppStyle.isClassic(context)) {
      final t = AppTokens.of(context);
      final accent = switch (type) {
        AppToastType.success => t.teal,
        AppToastType.error => t.destructive,
        AppToastType.info => t.primary,
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: t.menuSurface,
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.full),
            side: BorderSide(color: t.borderStrong),
          ),
          duration: const Duration(milliseconds: 2200),
          content: Row(
            children: [
              AppIcon(icon, size: AppIconSize.sm, color: accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: t.foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    // 视觉值异常时也回退到 Material SnackBar。
    final t = AppTokens.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.menuSurface,
        duration: const Duration(milliseconds: 2200),
        content: Row(
          children: [
            AppIcon(icon, size: AppIconSize.sm, color: t.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  /// Toast 经 Overlay.of(context) 插入。新版 Overlay.of 基于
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

/// Forui 体系全局 Toast 宿主：挂载原版 [FToaster]，
/// 并暴露层内 context 供 [AppToast] 调用 [showFToast]。
class AppForuiToastHost extends StatelessWidget {
  const AppForuiToastHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FToaster(child: _ForuiToastHostAnchor(child: child));
  }
}

class _ForuiToastHostAnchor extends StatefulWidget {
  const _ForuiToastHostAnchor({required this.child});

  final Widget child;

  @override
  State<_ForuiToastHostAnchor> createState() => _ForuiToastHostAnchorState();
}

class _ForuiToastHostAnchorState extends State<_ForuiToastHostAnchor> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppToast._foruiToastContext = context;
  }

  @override
  void dispose() {
    if (identical(AppToast._foruiToastContext, context)) {
      AppToast._foruiToastContext = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppToast._foruiToastContext = context;
    return widget.child;
  }
}

/// HyperOS 体系全局 Toast 宿主：生命周期内挂载原版 [MiuixSnackbarHost]。
class AppMiuixToastHost extends StatefulWidget {
  const AppMiuixToastHost({super.key});

  @override
  State<AppMiuixToastHost> createState() => _AppMiuixToastHostState();
}

class _AppMiuixToastHostState extends State<AppMiuixToastHost> {
  @override
  void initState() {
    super.initState();
    AppToast._miuixHostCount++;
  }

  @override
  void dispose() {
    AppToast._miuixHostCount--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MiuixSnackbarHost(state: AppToast._miuixSnackbarState);
  }
}
