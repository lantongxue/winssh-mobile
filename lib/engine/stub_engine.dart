import 'dart:io';
import 'dart:typed_data';

import 'api.dart';
import 'file_store_base.dart';
import 'stub/stub_easytier.dart';
import 'stub/stub_s3.dart';
import 'stub/stub_session.dart';
import 'stub/stub_sftp.dart';
import 'stub/stub_transfers.dart';
import 'stub/stub_webdav.dart';

/// SSH/SFTP/FTP/S3/WebDAV/传输占位引擎聚合（仅测试/离线预览）。
///
/// 本类提供不触网的 SSH/SFTP/FTP/S3/WebDAV/传输占位实现，供 widget/单元测试经
/// `DartEngineApi.forTest()` 注入；应用入口使用真实协议面
/// （`DartEngineApi.create()`，见 `engine/ssh|sftp|s3|webdav|transfers/`）。
class StubEngine {
  StubEngine({FileStore? fileStore})
    : fileStore = fileStore ?? createFileStore() {
    ssh = _StubSshApi(this);
    sftp = _StubSftpApi(this);
    ftp = _StubFtpApi(this);
    s3 = StubS3Api();
    webdav = StubWebdavApi();
    transfers = StubTransfersApi(
      this.fileStore,
      (id) => _fs[id],
      (id) => _ftpHosts[id]?.displayName ?? _opts[id]?.host ?? '',
      s3: s3,
      webdav: webdav,
      ftp: ftp,
    );
    easytier = StubEasyTierApi();
  }

  final FileStore fileStore;
  final TrustedHostStore trusted = TrustedHostStore();
  final Map<String, StubSshSession> _sessions = {};
  final Map<String, StubFs> _fs = {};
  final Map<String, ConnectOptions> _opts = {};
  final Map<String, HostRow> _ftpHosts = {};
  final Map<String, _StubFtpChannel> _ftpChannels = {};

  late final SshApi ssh;
  late final SftpApi sftp;
  late final FtpApi ftp;
  late final StubS3Api s3;
  late final StubWebdavApi webdav;
  late final TransfersApi transfers;
  late final EasyTierApi easytier;

  StubFs? fsFor(String sessionId) => _fs[sessionId];

  void registerSession(StubSshSession session, ConnectOptions opts) {
    _sessions[session.id] = session;
    _opts[session.id] = opts;
    _fs[session.id] = StubFs();
  }

  void registerFtpSession(String sessionId, HostRow host) {
    _ftpHosts[sessionId] = host;
    _fs.putIfAbsent(sessionId, StubFs.new);
  }
}

class _StubSshApi implements SshApi {
  _StubSshApi(this._engine);

  final StubEngine _engine;

  @override
  Future<SshSessionApi> connect(ConnectOptions options) async {
    final id = 's${_engine._sessions.length + 1}';
    final session = StubSshSession(_engine.trusted, options, id);
    _engine.registerSession(session, options);
    return session;
  }
}

class _StubSftpApi implements SftpApi {
  _StubSftpApi(this._engine);

  final StubEngine _engine;

  @override
  Future<SftpChannelApi> open(String sessionId) async {
    final fs = _engine.fsFor(sessionId);
    if (fs == null) throw StateError('unknown session: $sessionId');
    return StubSftpChannel(fs);
  }
}

class _StubFtpApi implements FtpApi {
  _StubFtpApi(this._engine);

  final StubEngine _engine;

  @override
  Future<FtpChannelApi> open(String sessionId, HostRow host) async {
    _engine.registerFtpSession(sessionId, host);
    final fs = _engine.fsFor(sessionId);
    if (fs == null) throw StateError('unknown FTP session: $sessionId');
    _engine._ftpChannels.remove(sessionId)?.close();
    final channel = _StubFtpChannel(fs, StubSftpChannel(fs));
    _engine._ftpChannels[sessionId] = channel;
    return channel;
  }

  @override
  Future<FtpChannelApi> openTransfer(HostRow host) async {
    final sessionId = 'ftp_transfer_${host.id}';
    _engine.registerFtpSession(sessionId, host);
    final fs = _engine.fsFor(sessionId);
    if (fs == null) throw StateError('unknown FTP session: $sessionId');
    _engine._ftpChannels.remove(sessionId)?.close();
    final channel = _StubFtpChannel(fs, StubSftpChannel(fs));
    _engine._ftpChannels[sessionId] = channel;
    return channel;
  }

  @override
  Future<FtpTestResult> testConnection(HostRow host) async =>
      const FtpTestResult(latencyMs: 1, itemCount: 0, currentDirectory: '/');

  @override
  HostRow? hostForSession(String sessionId) => _engine._ftpHosts[sessionId];

  @override
  void close(String sessionId) {
    _engine._ftpChannels.remove(sessionId)?.close();
    _engine._ftpHosts.remove(sessionId);
  }
}

class _StubFtpChannel implements FtpChannelApi {
  _StubFtpChannel(this._fs, this._delegate);

  final StubFs _fs;
  final StubSftpChannel _delegate;

  @override
  Future<String> realPath(String path) => _delegate.realPath(path);

  @override
  Future<List<RemoteEntry>> list(String path) => _delegate.list(path);

  @override
  Future<RemoteEntry> stat(String path) => _delegate.stat(path);

  @override
  Future<void> mkdir(String path) => _delegate.mkdir(path);

  @override
  Future<void> rename(String from, String to) => _delegate.rename(from, to);

  @override
  Future<void> remove(String path) => _delegate.remove(path);

  @override
  Future<void> removeDir(String path, {required bool recursive}) =>
      _delegate.removeDir(path, recursive: recursive);

  @override
  Future<void> download(
    String remotePath,
    String localPath, {
    void Function(int done, int total)? onProgress,
  }) async {
    final bytes = _fs.readBytes(remotePath);
    final file = File(localPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  Future<void> upload(
    String localPath,
    String remotePath, {
    void Function(int done, int total)? onProgress,
  }) async {
    final bytes = Uint8List.fromList(await File(localPath).readAsBytes());
    _fs.writeRemote(remotePath, bytes);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  void close() => _delegate.close();
}
