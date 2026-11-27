import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'l10n/translations.dart';
import 'routes.dart';
import 'shell/root_shell.dart';
import 'ui/theme.dart';

/// GetMaterialApp：GetX 承担路由 / DI / 状态 / i18n。
/// 主题双端同源（§7.0）；外观默认跟随系统，设置页可强制。
class WinSshApp extends StatelessWidget {
  const WinSshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: 'WinSSH Pro',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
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
      getPages: rootPages(),
      defaultTransition: Transition.cupertino,
      popGesture: true,
    );
  }
}