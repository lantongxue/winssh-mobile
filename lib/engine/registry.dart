/// 引擎入口注册（design-v1.md §3.5）。
///
/// 返回真实 Dart 引擎（`DartEngineApi`）：dartssh2 SSH/SFTP、ftpconnect FTP/FTPS、传输 +
/// SQLite 数据层 + .wspbak 备份/同步。
/// 测试直接注入隔离实例，不经此入口。
library;

import 'api.dart';
import 'dart_engine.dart';

Future<EngineApi> createEngineApi() => DartEngineApi.create();
