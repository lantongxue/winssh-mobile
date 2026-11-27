import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'native/api.dart';
import 'native/registry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // M0：io → 真实 Rust 引擎；web 预览 → mock（条件注册，§11.1）。
  Native.register(await createNativeApi());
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
    yield const LicenseEntryWithLineBreaks(
      ['lucide-icons'],
      'Lucide icons — ISC License. https://lucide.dev/license',
    );
  });
}