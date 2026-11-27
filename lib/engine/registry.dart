/// 引擎入口注册（design-v1.md §3.5）。
///
/// 当前返回内存占位引擎（MockEngineApi）：UI/交互可用，协议/存储/备份待
/// Dart 引擎（dartssh2 + sqlite3 + pointycastle）按 design §12 落地后同接口替换。
/// 测试直接注入隔离实例，不经此入口。
library;

import 'api.dart';
import 'mock/mock_native.dart';

Future<EngineApi> createEngineApi() => MockEngineApi.create();
