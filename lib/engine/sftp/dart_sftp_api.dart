/// SFTP 引擎入口：按会话打开独立 SFTP channel（design §3.5 / §5.5）。
library;

import '../api.dart';
import '../ssh/dart_ssh_api.dart';
import 'dart_sftp_channel.dart';

class DartSftpApi implements SftpApi {
  DartSftpApi(this._ssh);

  final DartSshApi _ssh;

  @override
  Future<SftpChannelApi> open(String sessionId) async {
    final client = await _ssh.openSftpClient(sessionId);
    return DartSftpChannel(client);
  }
}
