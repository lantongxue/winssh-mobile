import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'l10n/translations.dart';
import 'routes.dart';
import 'shell/root_shell.dart';
import 'state/settings_controller.dart';
import 'ui/style.dart';
import 'ui/theme.dart';
import 'ui/toast.dart';

/// GetMaterialApp：GetX 承担路由 / DI / 状态 / i18n。
/// 主题双端同源（§7.0）；外观默认跟随系统，设置页可强制。
/// 视觉体系（§7.7）经 SettingsController.visualStyle 静态 Rx 驱动 Obx 重建
/// theme/darkTheme（classic 默认 / glass 可选），与明暗正交。
/// LiquidGlassWidgets.wrap 在此提供玻璃主题（GlassTheme）与明暗桥接，
/// 使所有页面 / 测试入口共享同一 liquid glass 设计语言（玻璃体系）。
class WinSshApp extends StatelessWidget {
  const WinSshApp({super.key});

  static final List<GetPage<dynamic>> _pages = rootPages();
  static final GlassThemeData _glassTheme = buildGlassTheme();

  @override
  Widget build(BuildContext context) {
    return LiquidGlassWidgets.wrap(
      theme: _glassTheme,
      // 按真机实测帧耗时自动护航（降级先卸 frost 保透镜与高光，再降 standard/minimal）。
      adaptiveQuality: true,
      adaptiveConfig: const GlassAdaptiveScopeConfig(frostStep: true),
      // 玻璃明暗跟随 App 主题（GetMaterialApp themeMode），而非仅 OS。
      brightnessResolver: Theme.maybeBrightnessOf,
      child: Obx(() {
        final vs = SettingsController.visualStyle.value;
        return GetMaterialApp(
          title: 'WinSSH',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(Brightness.light, style: vs),
          darkTheme: buildAppTheme(Brightness.dark, style: vs),
          themeMode: ThemeMode.system,
          translations: AppTranslations(),
          locale: Get.deviceLocale,
          fallbackLocale: const Locale('en'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            // xterm fork 的选择工具条走 material_ui 本地化（与 SDK 版并存）。
            mui.GlobalMaterialLocalizations.delegate,
          ],
          initialRoute: Routes.root,
          getPages: _pages,
          defaultTransition: Transition.cupertino,
          popGesture: true,
          // 1. 注入与当前 Theme 明暗同步的 MiuixTheme（原版 lightColorScheme/darkColorScheme）；
          // 2. 系统字体兜底：GlassScaffold / MiuixScaffold / 弹层无 Material DefaultTextStyle，
          //    此处提供正文样式避免调试黄下划线，且不覆盖库组件自身局部样式；
          // 3. HyperOS 体系挂载原生 MiuixSnackbarHost 承载 AppToast。
          builder: (context, child) {
            final content = DefaultTextStyle(
              style: Theme.of(context).textTheme.bodyMedium!,
              child: child ?? const SizedBox.shrink(),
            );
            return MiuixThemeBridge(
              child: vs == VisualStyle.miuix
                  ? Stack(
                      children: [
                        content,
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: MediaQuery.paddingOf(context).bottom + 72,
                          child: const AppMiuixToastHost(),
                        ),
                      ],
                    )
                  : content,
            );
          },
        );
      }),
    );
  }
}
