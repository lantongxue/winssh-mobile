import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'app.dart';
import 'engine/api.dart';
import 'engine/registry.dart';
import 'security/app_lock_storage.dart';
import 'state/app_lock_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 首帧前预加载启动密码状态，已启用时冷启动首帧即落锁，避免闪现主机/凭据内容。
  final lockSnapshot = await SharedPreferencesAppLockStorage.preload();
  Get.put(AppLockController(initialSnapshot: lockSnapshot), permanent: true);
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
