import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'features/lock/app_lock_gate.dart';
import 'l10n/translations.dart';
import 'routes.dart';
import 'shell/root_shell.dart';
import 'state/settings_controller.dart';
import 'ui/style.dart';
import 'ui/theme.dart';
import 'ui/toast.dart';
import 'ui/tokens.dart';

/// GetMaterialApp：GetX 承担路由 / DI / 状态 / i18n。
/// 主题双端同源（§7.0）；外观默认跟随系统，设置页可强制。
/// 视觉体系（§7.7）经 SettingsController.visualStyle 静态 Rx 驱动 Obx 重建
/// theme/darkTheme（miuix 默认 / forui / classic 可选），与明暗正交。
class WinSshApp extends StatelessWidget {
  const WinSshApp({super.key});

  static final List<GetPage<dynamic>> _pages = rootPages();

  @override
  Widget build(BuildContext context) {
    return Obx(() {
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
          // Forui 体系原生组件本地化。
          FLocalizations.delegate,
        ],
        initialRoute: Routes.root,
        getPages: _pages,
        defaultTransition: Transition.cupertino,
        popGesture: true,
        // 1. 注入与当前 Theme 明暗同步的 MiuixTheme 与 Forui FTheme；
        // 2. 系统字体兜底：MiuixScaffold / FScaffold / 弹层无 Material DefaultTextStyle，
        //    此处提供正文样式避免调试黄下划线，且不覆盖库组件自身局部样式；
        // 3. HyperOS 体系挂载原生 MiuixSnackbarHost；Forui 体系挂载原生 FToaster。
        builder: (context, child) {
          final brightness = Theme.of(context).brightness;
          final t = context.tokens;
          final content = DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!,
            child: child ?? const SizedBox.shrink(),
          );
          final gated = AppLockGate(child: content);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemUiOverlayStyleFor(
              brightness,
              navigationBarColor: t.background,
            ),
            child: MiuixThemeBridge(
              child: ForuiThemeBridge.root(
                brightness: brightness,
                child: switch (vs) {
                  VisualStyle.forui => AppForuiToastHost(child: gated),
                  VisualStyle.miuix => Stack(
                    children: [
                      gated,
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: MediaQuery.paddingOf(context).bottom + 72,
                        child: const AppMiuixToastHost(),
                      ),
                    ],
                  ),
                  VisualStyle.classic => gated,
                },
              ),
            ),
          );
        },
      );
    });
  }
}
