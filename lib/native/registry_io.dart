/// io 注册：真实引擎。dataDir = App 私有文档目录（§6.1）。
library;

import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'engine/engine_native.dart';

Future<NativeApi> createNativeApi() async {
  final dir = await getApplicationDocumentsDirectory();
  // iOS 为静态链接（libwinssh_engine.a force_load 进 Runner），
  // 符号在主进程镜像内，走 process()；其余 io 平台走默认 dylib 加载。
  final external = Platform.isIOS
      ? ExternalLibrary.process(iKnowHowToUseIt: true)
      : null;
  return EngineNativeApi.create(
    dataDir: dir.path,
    externalLibrary: external,
  );
}