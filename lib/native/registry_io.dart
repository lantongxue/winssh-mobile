/// io 注册：真实引擎。dataDir = App 私有文档目录（§6.1）。
library;

import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'engine/engine_native.dart';

Future<NativeApi> createNativeApi() async {
  final dir = await getApplicationDocumentsDirectory();
  return EngineNativeApi.create(dataDir: dir.path);
}