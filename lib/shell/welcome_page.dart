import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../ui/button.dart';
import '../ui/icons.dart';
import '../ui/tokens.dart';
import 'shell_controller.dart';

/// 常规壳内容栏根页（V2）：官方品牌徽标 + 克制光晕 + 引导与快速添加主机。
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    return Scaffold(
      backgroundColor: t.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      t.sky.withValues(alpha: 0.18),
                      t.primary.withValues(alpha: 0.05),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    'assets/app-icon.png',
                    width: 72,
                    height: 72,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'welcome.title'.tr,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'welcome.message'.tr,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: t.mutedForeground,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              AppButton(
                label: 'hosts.add'.tr,
                icon: AppIcons.plus,
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.sm,
                onPressed: () => shell.openHostEdit(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
