/// 引擎入口注册（design-v1.md §3.5）。
///
/// 返回真实 Dart 引擎（`DartEngineApi`）：SQLite 数据层 + .wspbak 备份 +
/// 占位 SSH/SFTP/传输。数据持久化与备份恢复已接入真实逻辑（design §6 / §6.5）；
/// SSH/SFTP/传输待 dartssh2 接入后同接口替换。
/// 测试直接注入隔离实例，不经此入口。
library;

import 'api.dart';
import 'dart_engine.dart';

Future<EngineApi> createEngineApi() => DartEngineApi.create();
