import 'api.dart';
import 'file_store_base.dart';
import 'stub/stub_easytier.dart';
import 'stub/stub_s3.dart';
import 'stub/stub_session.dart';
import 'stub/stub_sftp.dart';
import 'stub/stub_transfers.dart';
import 'stub/stub_webdav.dart';

/// SSH/SFTP/S3/WebDAV/传输占位引擎聚合（仅测试/离线预览）。
///
/// 本类提供不触网的 SSH/SFTP/S3/WebDAV/传输占位实现，供 widget/单元测试经
/// `DartEngineApi.forTest()` 注入；应用入口使用真实协议面
/// （`DartEngineApi.create()`，见 `engine/ssh|sftp|s3|webdav|transfers/`）。
class StubEngine {
  StubEngine({FileStore? fileStore})
    : fileStore = fileStore ?? createFileStore() {
    ssh = _StubSshApi(this);
    sftp = _StubSftpApi(this);
    s3 = StubS3Api();
    webdav = StubWebdavApi();
    transfers = StubTransfersApi(
      this.fileStore,
      (id) => _fs[id],
      (id) => _opts[id]?.host ?? '',
      s3: s3,
      webdav: webdav,
    );
    easytier = StubEasyTierApi();
  }

  final FileStore fileStore;
  final TrustedHostStore trusted = TrustedHostStore();
  final Map<String, StubSshSession> _sessions = {};
  final Map<String, StubFs> _fs = {};
  final Map<String, ConnectOptions> _opts = {};

  late final SshApi ssh;
  late final SftpApi sftp;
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
