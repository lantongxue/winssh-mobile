/// SSH 引擎聚合：会话注册表 + SFTP 通道入口（design §3.5）。
///
/// 会话全局存活（关闭由 [SessionsController] 显式驱动），SFTP 与传输
/// 通过 sessionId 在同一 SSH 连接上各开独立 channel（dartssh2 多路复用）。
library;

import 'package:dartssh2/dartssh2.dart' as ssh2;

import '../../db/database.dart';
import '../../db/repositories.dart';
import '../api.dart';
import 'dart_ssh_session.dart';

class DartSshApi implements SshApi {
  DartSshApi(this._dbService);

  final DatabaseService _dbService;
  final Map<String, DartSshSession> _sessions = {};
  int _seq = 0;

  @override
  Future<SshSessionApi> connect(ConnectOptions options) async {
    final id = 's${++_seq}';
    final session = DartSshSession(
      id: id,
      options: options,
      trustedHosts: TrustedHostRepository(_dbService.db),
      onDispose: _sessions.remove,
    );
    _sessions[id] = session;
    return session;
  }

  DartSshSession? session(String sessionId) => _sessions[sessionId];

  String hostLabel(String sessionId) =>
      _sessions[sessionId]?.options.host ?? '';

  /// 打开该会话上的 SFTP 子系统（等待认证完成；失败原样抛出）。
  Future<ssh2.SftpClient> openSftpClient(String sessionId) async {
    final session = _sessions[sessionId];
    if (session == null) {
      throw const EngineException('会话不存在或已关闭');
    }
    return session.openSftpClient();
  }
}
