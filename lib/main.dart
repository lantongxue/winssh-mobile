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
  // 玻璃主题 wrap 在 WinSshApp.build 内（测试入口共享）。
  await LiquidGlassWidgets.initialize();
  // 当前返回内存占位引擎；Dart 引擎落地后同接口替换（§3.5）。
  Engine.register(await createEngineApi());
  _registerAssetLicenses();
  runApp(const WinSshApp());
}

/// 内嵌字体（OFL）与 Lucide 图标（ISC）许可登记，关于页可查。
void _registerAssetLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final family in ['inter', 'noto-sans-sc', 'jetbrains-mono']) {
      final text = await rootBundle.loadString(
        'assets/fonts/licenses/OFL-$family.txt',
      );
      yield LicenseEntryWithLineBreaks(['fonts/$family'], text);
    }
    yield const LicenseEntryWithLineBreaks([
      'lucide-icons',
    ], 'Lucide icons — ISC License. https://lucide.dev/license');
  });
}
