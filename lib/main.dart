import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app.dart';
import 'engine/api.dart';
import 'engine/registry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Liquid Glass 设计语言（§7.0）：预热着色器后再启动，避免首帧白闪。
  // 玻璃主题 wrap 在 WinSshApp.build 内（测试入口共享）；关闭调试期性能监控回调避免额外开销。
  await LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  // 真实 Dart 引擎：dartssh2 + sqlite3 + pointycastle（§3.5）。
  Engine.register(await createEngineApi());
  _registerAssetLicenses();
  runApp(const WinSshApp());
}

/// 内嵌终端字体 JetBrains Mono（OFL）许可登记，关于页可查。
/// UI 图标为 Cupertino（随 Flutter SDK），UI 字体为系统字体，无额外资产许可。
void _registerAssetLicenses() {
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString(
      'assets/fonts/licenses/OFL-jetbrains-mono.txt',
    );
    yield LicenseEntryWithLineBreaks(['fonts/jetbrains-mono'], text);
  });
}
