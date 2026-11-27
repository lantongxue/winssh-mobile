/// web 预览注册：mock 引擎（无 FFI，§11.1 测试策略同源）。
library;

import 'api.dart';
import 'mock/mock_native.dart';

Future<NativeApi> createNativeApi() => MockNativeApi.create();