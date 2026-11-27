import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'native/api.dart';
import 'native/mock/mock_native.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // M1：mock 引擎边界（§11.1）。Rust 引擎经 frb 接入后在此替换注册。
  Native.register(await MockNativeApi.create());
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