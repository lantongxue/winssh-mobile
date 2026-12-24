import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'button.dart';
import 'icon.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Spinner：统一加载指示器。
class AppSpinner extends StatelessWidget {
  const AppSpinner({super.key, this.size = 20, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FCircularProgress。
    if (AppStyle.isForui(context)) {
      final fSize = size <= 14
          ? FCircularProgressSizeVariant.xs
          : size <= 16
          ? FCircularProgressSizeVariant.sm
          : size <= 20
          ? FCircularProgressSizeVariant.md
          : FCircularProgressSizeVariant.lg;
      return ForuiThemeBridge(
        child: FCircularProgress(
          size: fSize,
          style: color == null
              ? const FCircularProgressStyleDelta.context()
              : FCircularProgressStyleDelta.delta(
                  iconStyle: IconThemeDataDelta.delta(color: color),
                ),
        ),
      );
    }
    // HyperOS 体系：原版 MiuixInfiniteProgressIndicator（环形轨道旋转点）。
    if (AppStyle.isMiuix(context)) {
      return MiuixInfiniteProgressIndicator(
        color: color ?? MiuixTheme.of(context).colors.primary,
        size: size,
      );
    }
    // 经典体系：M3 CircularProgressIndicator。
    if (AppStyle.isClassic(context)) {
      return SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: color ?? Theme.of(context).colorScheme.primary,
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: color ?? Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

/// ui/Empty：空态（图标 + 标题 + 说明 + 可选动作）。
class AppEmpty extends StatelessWidget {
  const AppEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final String icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 40, color: t.mutedForeground),
            const SizedBox(height: AppSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: t.foreground),
            ),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: actionLabel!,
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.sm,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// ui/Skeleton：首屏加载占位（呼吸微光，reduceMotion 直切静态）。
class AppSkeleton extends StatefulWidget {
  const AppSkeleton({
    super.key,
    this.width = double.infinity,
    this.height = 16,
    this.radius = AppRadius.sm,
  });

  final double width;
  final double height;
  final double radius;

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations == true;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final v = reduce ? 0.5 : Curves.easeInOut.transform(_controller.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            color: Color.lerp(t.muted, t.accent, v),
          ),
        );
      },
    );
  }
}

/// ui/Progress：双体系传输进度条（Classic V2 渐变胶囊轨道 / Miuix 线性进度）。
class AppProgress extends StatelessWidget {
  const AppProgress({
    super.key,
    this.value,
    this.height = 6,
    this.color,
    this.gradientEnd,
  });

  final double? value;
  final double height;
  final Color? color;
  final Color? gradientEnd;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FDeterminateProgress / FProgress。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: value == null
            ? FProgress(
                style: FProgressStyleDelta.delta(
                  constraints: BoxConstraints.tightFor(height: height),
                  fillDecoration: color == null
                      ? null
                      : DecorationDelta.shapeDelta(color: color),
                ),
              )
            : FDeterminateProgress(
                value: value!.clamp(0.0, 1.0),
                style: FDeterminateProgressStyleDelta.delta(
                  constraints: BoxConstraints.tightFor(height: height),
                  fillDecoration: color == null
                      ? null
                      : DecorationDelta.shapeDelta(color: color),
                ),
              ),
      );
    }
    // HyperOS 体系：原版 MiuixLinearProgressIndicator（圆头胶囊轨道 + 1250ms 线性循环）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      return MiuixLinearProgressIndicator(
        progress: value,
        height: height,
        colors: color == null
            ? null
            : MiuixProgressIndicatorColors(
                foregroundColor: color!,
                disabledForegroundColor: mc.disabledPrimarySlider,
                backgroundColor: mc.secondaryContainer,
              ),
      );
    }
    // 经典体系（V2 现代极简）：圆角凹槽轨道 + 渐变填充。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      final v = value;
      if (v == null) {
        return SizedBox(
          height: height,
          child: LinearProgressIndicator(
            color: color ?? t.primarySolid,
            backgroundColor: t.muted,
            minHeight: height,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
        );
      }
      final clamped = v.clamp(0.0, 1.0);
      final start = color ?? t.primarySolid;
      final end = gradientEnd ?? t.sky;
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: t.muted,
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
        clipBehavior: Clip.antiAlias,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: clamped,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [start, end]),
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: LinearProgressIndicator(
        value: value,
        color: color ?? Theme.of(context).colorScheme.primary,
        minHeight: height,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
    );
  }
}
