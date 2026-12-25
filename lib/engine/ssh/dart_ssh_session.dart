/// 真实 SSH 会话（dartssh2，design §3.3–3.5 / §5.3 / §6.4）。
///
/// 状态机与事件契约与占位实现逐字相同，UI 层零改动：
///   connecting → hostkey(unknown/changed) → auth → ready
/// 主机密钥 TOFU 记录写 `trusted_hosts` 表（与桌面端同一 schema），
/// 指纹格式 `SHA256:<base64>` 与 `ssh-keygen -lf` / 桌面端一致。
///
/// 数据面：
/// - 流式 UTF-8 解码（跨包保留半个码点，非法字节 → U+FFFD）；
/// - 8–16ms 合帧（默认 12ms）后交付 onData；合帧缓冲超阈值时暂停
///   dartssh2 channel 订阅，把背压一路传回 TCP（§3.4）；
/// - 最近 256KB 输出环形缓冲供重开页面回放。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart' as ssh2;

import '../../db/repositories.dart';
import '../../db/rows.dart';
import '../api.dart';
import 'socks5_ssh_socket.dart';

/// 单条 SSH 会话：连接、主机密钥 TOFU、认证、shell、重连与探活。
///
/// 官方 dartssh2 的认证是「客户端自动推进」模型：transport ready 后立即请求
/// 认证，密码经 `onPasswordRequest` 拉取、公钥身份在构造时固定。为保持
/// [SshSessionApi] 的「connect → 事件 → UI 提交凭据」语义：
/// - 已保存凭据经 [ConnectOptions] 在构造时注入；
/// - 密码认证由 `onPasswordRequest` 等待 UI 提交（返回 Future）；
/// - 认证失败后用户改提交新凭据时，内部重连一次（主机密钥已信任，无感）；
/// - 公钥在连接构造前解析；运行期换钥同样走内部重连。
class DartSshSession implements SshSessionApi {
  DartSshSession({
    required this.id,
    required this.options,
    required TrustedHostRepository trustedHosts,
    this.onDispose,
  }) : _trusted = trustedHosts {
    _prepareCredentials();
    _start();
  }

  @override
  final String id;

  final ConnectOptions options;
  final TrustedHostRepository _trusted;
  final void Function(String sessionId)? onDispose;

  // ── 事件流 ──────────────────────────────────────────────────

  final _hostKeyCtrl = StreamController<HostKeyEvent>.broadcast();
  final _authCtrl = StreamController<AuthEvent>.broadcast();
  final _stateCtrl = StreamController<SessionStateChange>.broadcast();
  final _dataCtrl = StreamController<String>.broadcast();
  final _exitCtrl = StreamController<int?>.broadcast();

  /// 连接/状态变化唤醒：`openSftpClient` 等等待者据此重查 client。
  final _linkCtrl = StreamController<void>.broadcast();

  @override
  Stream<HostKeyEvent> get onHostKey => _hostKeyCtrl.stream;
  @override
  Stream<AuthEvent> get onAuth => _authCtrl.stream;
  @override
  Stream<SessionStateChange> get onState => _stateCtrl.stream;
  @override
  Stream<String> get onData => _dataCtrl.stream;
  @override
  Stream<int?> get onExit => _exitCtrl.stream;

  // ── 连接 / 认证状态 ─────────────────────────────────────────

  ssh2.SSHClient? _client;
  ssh2.SSHSession? _shell;
  StreamSubscription<Uint8List>? _stdoutSub;
  SessionState _state = SessionState.connecting;

  /// 连接尝试代际：teardown / 重连会 +1，迟到回调据此丢弃。
  int _epoch = 0;

  bool _disposed = false;
  bool _restarting = false;
  bool _userDisconnecting = false;
  bool _openingShell = false;
  bool _exitEmitted = false;
  bool _hostKeyRejected = false;

  Completer<bool>? _hostKeyCompleter;
  Completer<String?>? _passwordWaiter;
  String? _pendingPassword;
  String? _savedPassword;

  /// 本连接注入的私钥身份；`_identitiesKey` 用于判断是否已生效。
  List<ssh2.SSHIdentity>? _identities;
  String _identitiesKeyPem = '';
  String? _identitiesPassphrase;

  /// 私钥解析失败文案（'需要口令' / '口令错误' / '私钥无效'），认证事件带回。
  String? _keyError;
  String? _lastAuthFailure;
  bool _authAttempted = false;
  bool _authFailed = false;
  String _lastAuthMethod = '';

  // ── 数据合帧 ────────────────────────────────────────────────

  /// 密码套件偏好：dartssh2 纯 Dart 的 AES-GCM 实测仅约 1.4MB/s，
  /// ChaCha20-Poly1305 与 AES-CTR 约 32MB/s。若按默认列表（GCM 优先），
  /// 与 OpenSSH 协商到 GCM 会让终端输出和大文件传输慢一个数量级。
  /// 因此 ChaCha20-Poly1305（AEAD）置顶，其次 AES-CTR（配 EtM
  /// HMAC-SHA256），AES-GCM 仅作兼容兜底。
  static const _algorithms = ssh2.SSHAlgorithms(
    cipher: [
      ssh2.SSHCipherType.chacha20poly1305,
      ssh2.SSHCipherType.aes256ctr,
      ssh2.SSHCipherType.aes128ctr,
      ssh2.SSHCipherType.aes256gcm,
      ssh2.SSHCipherType.aes128gcm,
    ],
  );

  static const _backlogCap = 256 * 1024; // §3.4：256KB 环形缓冲
  static const _batchIntervalMs = 8; // 8ms 合帧（匹配 120Hz 刷新周期）
  static const _pauseThreshold = 256 * 1024; // 合帧缓冲上限（背压阈值）

  final StringBuffer _backlog = StringBuffer();
  final StringBuffer _pending = StringBuffer();
  Timer? _flushTimer;
  bool _stdoutPaused = false;

  /// 流式 UTF-8 解码器：跨包多字节字符不会被打断成 U+FFFD。
  late final ByteConversionSink _utf8Sink = const Utf8Decoder(
    allowMalformed: true,
  ).startChunkedConversion(_DecodeSink(_onDecoded));

  SessionState get state => _state;
  bool get isReady => _state == SessionState.ready;

  /// 在同一 SSH 连接上打开 SFTP 子系统（独立 channel）。
  ///
  /// 未认证完成时等待（仅 SFTP 直连在主密钥/认证交互完成后自然返回）；
  /// 认证失败后等待用户重新提交凭据的内部重连，直到 ready 或最终断开
  /// （failed/disconnected 时抛「连接已断开」）。
  Future<ssh2.SftpClient> openSftpClient() async {
    while (true) {
      if (_disposed) throw const EngineException('连接已关闭');
      final client = _client;
      if (client != null && !client.isClosed) {
        try {
          await client.authenticated;
        } catch (_) {
          if (identical(_client, client)) _discardClient();
          if (_disposed) throw const EngineException('连接已关闭');
          if (_state == SessionState.failed ||
              _state == SessionState.disconnected) {
            throw const EngineException('连接已断开');
          }
          continue; // 认证失败已丢弃连接：等内部重连的下一条连接。
        }
        if (client.isClosed || !identical(_client, client)) continue;
        return client.sftp();
      }
      if (_state == SessionState.failed ||
          _state == SessionState.disconnected) {
        throw const EngineException('连接已断开');
      }
      try {
        await _linkCtrl.stream.first;
      } on StateError {
        throw const EngineException('连接已关闭');
      }
    }
  }

  // ── 启动 / 连接 ─────────────────────────────────────────────

  void _prepareCredentials() {
    if (options.password.isNotEmpty) {
      _pendingPassword = options.password;
      _lastAuthMethod = 'password';
    }
    _savedPassword = options.password.isEmpty ? null : options.password;
    if (options.privateKeyPem.isNotEmpty) {
      _lastAuthMethod = 'key';
      _parseIdentity(
        options.privateKeyPem,
        options.privateKeyPassphrase,
        reportFailure: false,
      );
    }
  }

  /// 解析私钥；失败只记录 [_keyError]，认证事件里提示（不提前断连）。
  void _parseIdentity(
    String pem,
    String passphrase, {
    required bool reportFailure,
  }) {
    try {
      _identities = ssh2.SSHKeyPair.fromPem(
        pem,
        passphrase.isEmpty ? null : passphrase,
      );
      _identitiesKeyPem = pem;
      _identitiesPassphrase = passphrase.isEmpty ? null : passphrase;
      _keyError = null;
    } catch (e) {
      _identities = null;
      _identitiesKeyPem = pem;
      _identitiesPassphrase = passphrase.isEmpty ? null : passphrase;
      _keyError = _keyErrorText(e);
      if (reportFailure) _emitAuthFailure(_keyError!);
    }
  }

  static String _keyErrorText(Object e) {
    if (e is ssh2.SSHKeyDecryptError) {
      return e.message.toLowerCase().contains('encrypted') ? '需要口令' : '口令错误';
    }
    return '私钥无效';
  }

  void _start() {
    if (_disposed) return;
    _emitState(SessionState.connecting);
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final epoch = ++_epoch;
    _authFailed = false;
    _hostKeyRejected = false;
    _exitEmitted = false;
    // 只要本连接准备了凭据（含解析失败的私钥），认证失败就该归因到凭据，
    // 而不是「服务器不支持」。
    _authAttempted = _identitiesKeyPem.isNotEmpty ||
        _pendingPassword != null ||
        _lastAuthMethod.isNotEmpty;

    if (_lastAuthMethod.isEmpty && _identities != null) {
      _lastAuthMethod = 'key';
    }
    if (!_disposed) _emitState(SessionState.connecting);

    ssh2.SSHSocket? socket;
    try {
      final timeout = Duration(milliseconds: options.connectTimeoutMs);
      final proxy = options.socks5Proxy;
      if (proxy != null && proxy.host.isNotEmpty) {
        socket = await Socks5SshSocket.connect(
          proxyHost: proxy.host,
          proxyPort: proxy.port,
          targetHost: options.host,
          targetPort: options.port,
          username: proxy.username,
          password: proxy.password,
          timeout: timeout,
        );
      } else {
        socket = await ssh2.SSHSocket.connect(
          options.host,
          options.port,
          timeout: timeout,
        );
      }
    } catch (e) {
      if (epoch != _epoch || _disposed) return;
      _fail(_networkErrorText(e) ?? '网络错误');
      return;
    }
    if (epoch != _epoch || _disposed) {
      socket.destroy();
      return;
    }

    final client = ssh2.SSHClient(
      socket,
      username: options.username,
      identities: _identities,
      algorithms: _algorithms,
      onVerifyHostKey: (type, fingerprint) =>
          _verifyHostKey(epoch, type, fingerprint),
      onPasswordRequest: () => _onPasswordRequest(epoch),
      keepAliveInterval: options.keepaliveSecs > 0
          ? Duration(seconds: options.keepaliveSecs)
          : null,
      ident: 'WinSSH_Pro_App',
    );
    _client = client;

    unawaited(
      client.authenticated.then((_) {
        if (epoch != _epoch || _disposed || !identical(_client, client)) {
          return;
        }
        _onAuthenticated();
      }).catchError((Object e, StackTrace _) {
        if (epoch != _epoch || _disposed || !identical(_client, client)) {
          return;
        }
        _onAuthError(e);
      }),
    );

    unawaited(
      client.done.then(
        (_) => _onConnectionClosed(epoch, client),
        onError: (Object _, StackTrace _) => _onConnectionClosed(epoch, client),
      ),
    );
  }

  // ── 主机密钥（TOFU，§6.4）────────────────────────────────────

  Future<bool> _verifyHostKey(
    int epoch,
    String type,
    Uint8List fingerprintBytes,
  ) async {
    if (_disposed || epoch != _epoch) return false;
    final fingerprint = utf8.decode(fingerprintBytes, allowMalformed: true);
    final existing = _trusted.findByHost(options.host, options.port);

    if (existing == null || existing.fingerprint != fingerprint) {
      final status = existing == null
          ? HostKeyStatus.unknown
          : HostKeyStatus.changed;
      _emitState(SessionState.hostkey);
      final completer = _hostKeyCompleter = Completer<bool>();
      if (!_hostKeyCtrl.isClosed) {
        _hostKeyCtrl.add(
          HostKeyEvent(
            status: status,
            keyType: type,
            fingerprintSha256: fingerprint,
          ),
        );
      }
      final trusted = await completer.future;
      if (_hostKeyCompleter == completer) _hostKeyCompleter = null;
      if (_disposed || epoch != _epoch) return false;
      if (!trusted) {
        if (_userDisconnecting) return false;
        _hostKeyRejected = true;
        _emitState(SessionState.failed, reason: 'hostkey-rejected');
        return false;
      }
      final now = _nowStr();
      if (existing == null) {
        _trusted.insert(
          TrustedHostRow(
            id: 'th-${options.host}-${DateTime.now().microsecondsSinceEpoch}',
            hostname: options.host,
            port: options.port,
            keyType: type,
            fingerprint: fingerprint,
            createdAt: now,
            lastSeen: now,
          ),
        );
      } else {
        _trusted.updateFingerprint(
          options.host,
          options.port,
          keyType: type,
          fingerprint: fingerprint,
          lastSeen: now,
        );
      }
    }
    // 已信任主机静默通过；last_seen 在认证成功后刷新（§6.4）。

    _enterAuth();
    return true;
  }

  @override
  Future<void> respondHostKey(bool trust) async {
    if (_state != SessionState.hostkey) return;
    final completer = _hostKeyCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(trust);
    }
  }

  // ── 认证（§5.3：仅密码 / 私钥，k-i 移出 V1）──────────────────

  void _enterAuth() {
    if (_disposed) return;
    _emitState(SessionState.auth);
    _emitAuth(_keyError ?? _lastAuthFailure);
  }

  void _emitAuth(String? failure) {
    if (_authCtrl.isClosed) return;
    _authCtrl.add(
      AuthEvent(
        methods: const [AuthMethodKind.password, AuthMethodKind.publickey],
        failure: failure,
      ),
    );
  }

  void _emitAuthFailure(String failure) {
    _authFailed = true;
    _lastAuthFailure = failure;
    if (_state != SessionState.auth) _emitState(SessionState.auth);
    _emitAuth(failure);
  }

  /// dartssh2 密码回调：优先用已保存/本次提交的密码；没有则等 UI 提交。
  Future<String?> _onPasswordRequest(int epoch) async {
    if (_disposed || epoch != _epoch) return null;
    final pending = _pendingPassword;
    if (pending != null && pending.isNotEmpty) {
      _pendingPassword = null;
      _authAttempted = true;
      _lastAuthMethod = 'password';
      return pending;
    }
    // 已配置私钥且没有可用的密码：不要无限等待，直接跳过密码法，
    // 让认证以「私钥失败」收口（UI 再弹出认证卡片供改试密码）。
    if (_identities != null || _identitiesKeyPem.isNotEmpty) {
      return null;
    }
    final waiter = _passwordWaiter = Completer<String?>();
    final value = await waiter.future;
    if (_passwordWaiter == waiter) _passwordWaiter = null;
    if (_disposed || epoch != _epoch) return null;
    if (value != null && value.isNotEmpty) {
      _authAttempted = true;
      _lastAuthMethod = 'password';
    }
    return value;
  }

  @override
  Future<void> authPassword(String password) async {
    if (_disposed || _state == SessionState.ready) return;
    _lastAuthMethod = 'password';
    _lastAuthFailure = null;
    _keyError = null;

    if (_state == SessionState.connecting || _state == SessionState.hostkey) {
      // 握手/TOFU 未结束：先记下密码，等认证阶段回调取用，不打断连接。
      _pendingPassword = password;
      _savedPassword = password;
      _authAttempted = true;
      _identities = null;
      _identitiesKeyPem = '';
      _identitiesPassphrase = null;
      return;
    }

    final waiter = _passwordWaiter;
    if (waiter != null && !waiter.isCompleted) {
      _pendingPassword = null;
      _savedPassword = password;
      _authAttempted = true;
      waiter.complete(password);
      return;
    }
    final client = _client;
    if (client != null &&
        !client.isClosed &&
        !_authFailed &&
        _state == SessionState.auth) {
      // 认证尚未走到密码回调：交给回调。
      _pendingPassword = password;
      _savedPassword = password;
      return;
    }

    // 无可用连接（认证失败 / 已断开）：内部重连后重试。
    _pendingPassword = password;
    _savedPassword = password;
    _identities = null;
    _identitiesKeyPem = '';
    _identitiesPassphrase = null;
    await _restart();
  }

  @override
  Future<void> authKey(String privateKeyPem, {String? passphrase}) async {
    if (_disposed || _state == SessionState.ready) return;
    _lastAuthMethod = 'key';
    _lastAuthFailure = null;

    List<ssh2.SSHIdentity>? identities;
    try {
      identities = ssh2.SSHKeyPair.fromPem(
        privateKeyPem,
        (passphrase == null || passphrase.isEmpty) ? null : passphrase,
      );
    } catch (e) {
      _emitAuthFailure(_keyErrorText(e));
      return;
    }

    final alreadyActive =
        _identities != null &&
        _identitiesKeyPem == privateKeyPem &&
        _identitiesPassphrase ==
            ((passphrase == null || passphrase.isEmpty) ? null : passphrase);
    _identities = identities;
    _identitiesKeyPem = privateKeyPem;
    _identitiesPassphrase =
        (passphrase == null || passphrase.isEmpty) ? null : passphrase;
    _keyError = null;
    _pendingPassword = null;
    _savedPassword = null;

    if (_state == SessionState.connecting || _state == SessionState.hostkey) {
      // 握手/TOFU 中：不做重启（会重弹主机密钥），新私钥在下次重连生效。
      return;
    }

    final client = _client;
    if (alreadyActive &&
        client != null &&
        !client.isClosed &&
        !_authFailed &&
        _state == SessionState.auth) {
      return; // 同一把钥匙正在尝试，等结果。
    }
    await _restart();
  }

  void _onAuthenticated() {
    _authFailed = false;
    _lastAuthFailure = null;
    _keyError = null;
    _trusted.touchLastSeen(options.host, options.port, _nowStr());
    _emitState(SessionState.ready);
  }

  void _onAuthError(Object error) {
    if (_disposed || _hostKeyRejected || _userDisconnecting) return;
    // 认证失败/握手失败后连接已无用途：释放 channel 与 socket，重试时重连。
    _discardClient();

    // 连接层面的错误（DNS/拒绝/超时/握手）落 failed，不进认证卡片。
    final network = _networkErrorText(error, orNull: true);
    if (network != null) {
      _fail(network);
      return;
    }

    if (!_authAttempted) {
      // 没有可提交的密码/私钥 → 服务器大概率只支持 keyboard-interactive。
      _emitState(
        SessionState.failed,
        reason: '服务器不支持密码/私钥认证（可能仅 keyboard-interactive）',
      );
      return;
    }

    final message = switch (_lastAuthMethod) {
      'password' => '密码错误',
      'key' => _keyError ?? '私钥认证失败',
      _ => '认证失败',
    };
    _emitAuthFailure(message);
  }

  void _discardClient() {
    final client = _client;
    _client = null;
    _shell = null;
    if (client != null) {
      unawaited(client.close().catchError((Object _) {}));
    }
    if (!_linkCtrl.isClosed) _linkCtrl.add(null);
  }

  // ── shell ───────────────────────────────────────────────────

  @override
  Future<void> openShell(int cols, int rows) async {
    final client = _client;
    if (client == null || _state != SessionState.ready) return;
    final width = cols <= 0 ? 80 : cols;
    final height = rows <= 0 ? 24 : rows;
    final existing = _shell;
    if (existing != null) {
      existing.resizeTerminal(width, height);
      return;
    }
    if (_openingShell) return;
    _openingShell = true;
    try {
      final shell = await client.shell(
        pty: ssh2.SSHPtyConfig(width: width, height: height),
      );
      if (_disposed || !identical(_client, client)) {
        shell.close();
        return;
      }
      _shell = shell;
      _stdoutSub = shell.stdout.listen(
        _utf8Sink.add,
        onError: (Object _) {},
        onDone: () {},
      );
      unawaited(
        shell.done.then((_) {
          if (_disposed) return;
          if (_shell == shell) _shell = null;
          if (_restarting || _userDisconnecting) return;
          if (client.isClosed) {
            // 连接断开由 done 统一收口；这里不伪造 exit。
            return;
          }
          if (_exitEmitted) return;
          _exitEmitted = true;
          if (!_exitCtrl.isClosed) _exitCtrl.add(shell.exitCode);
          _emitState(SessionState.disconnected, reason: 'exit');
        }),
      );
    } catch (e) {
      if (_disposed) return;
      final network = _networkErrorText(e, orNull: true);
      _emitState(
        SessionState.failed,
        reason: network ?? '无法打开终端会话',
      );
    } finally {
      _openingShell = false;
    }
  }

  @override
  void write(String data) {
    final shell = _shell;
    if (shell == null || _state != SessionState.ready) return;
    shell.write(Uint8List.fromList(utf8.encode(data)));
  }

  @override
  void resize(int cols, int rows) {
    final shell = _shell;
    if (shell == null) return;
    shell.resizeTerminal(
      cols <= 0 ? 80 : cols,
      rows <= 0 ? 24 : rows,
    );
  }

  // ── 数据合帧 / backlog ─────────────────────────────────────

  void _onDecoded(String text) {
    if (text.isEmpty || _disposed) return;
    _pending.write(text);
    if (_pending.length >= _pauseThreshold && !_stdoutPaused) {
      // 背压：暂缓读取 channel，TCP 窗口随之收紧。
      _stdoutPaused = true;
      _stdoutSub?.pause();
    }
    _flushTimer ??= Timer(
      const Duration(milliseconds: _batchIntervalMs),
      _flushPending,
    );
  }

  void _flushPending() {
    _flushTimer = null;
    if (_disposed) return;
    if (_pending.isEmpty) {
      _resumeStdout();
      return;
    }
    final text = _pending.toString();
    _pending.clear();
    _appendBacklog(text);
    if (!_dataCtrl.isClosed) _dataCtrl.add(text);
    _resumeStdout();
  }

  void _resumeStdout() {
    if (!_stdoutPaused) return;
    _stdoutPaused = false;
    _stdoutSub?.resume();
  }

  void _appendBacklog(String text) {
    _backlog.write(text);
    if (_backlog.length <= _backlogCap) return;
    final kept = _backlog.toString();
    var start = kept.length - _backlogCap;
    // 别从代理对中间切：起始落在低代理时退一位保留整个码点。
    if (start > 0) {
      final unit = kept.codeUnitAt(start);
      if (unit >= 0xDC00 && unit <= 0xDFFF) start--;
    }
    _backlog
      ..clear()
      ..write(kept.substring(start));
  }

  @override
  Future<String> backlog() async => _backlog.toString();

  // ── 生命周期 ───────────────────────────────────────────────

  @override
  Future<void> reconnect() async {
    if (_disposed) return;
    _userDisconnecting = false;
    _authFailed = false;
    _lastAuthFailure = null;
    _pendingPassword = _savedPassword;
    await _restart();
  }

  @override
  void disconnect() {
    if (_disposed) return;
    _userDisconnecting = true;
    _passwordWaiter?.complete(null);
    _passwordWaiter = null;
    _hostKeyCompleter?.complete(false);
    _hostKeyCompleter = null;
    _emitState(SessionState.disconnected, reason: 'user');
    final client = _client;
    _client = null;
    _shell = null;
    _stdoutSub?.cancel();
    _stdoutSub = null;
    if (client != null) {
      unawaited(client.disconnect().catchError((Object _) {}));
    }
  }

  @override
  Future<bool> probe() async {
    final client = _client;
    if (client == null || client.isClosed || _state != SessionState.ready) {
      return false;
    }
    try {
      await client.ping().timeout(const Duration(seconds: 8));
      return !client.isClosed;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<SshExecResult> exec(
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = _client;
    if (_disposed ||
        client == null ||
        client.isClosed ||
        _state != SessionState.ready) {
      throw const EngineException('连接已断开');
    }

    ssh2.SSHSession? session;
    try {
      session = await client.execute(command).timeout(timeout);
      final outFuture = session.stdout
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final errFuture = session.stderr
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final results = await Future.wait([
        outFuture,
        errFuture,
        session.done,
      ]).timeout(timeout);
      return SshExecResult(
        stdout: results[0] as String,
        stderr: results[1] as String,
        exitCode: session.exitCode,
      );
    } on TimeoutException {
      session?.close();
      throw const EngineException('采集超时');
    } catch (e) {
      session?.close();
      if (e is EngineException) rethrow;
      final network = _networkErrorText(e, orNull: true);
      throw EngineException(network ?? '命令执行失败：$e');
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    _flushTimer?.cancel();
    _flushTimer = null;
    try {
      _utf8Sink.close();
    } catch (_) {}
    _passwordWaiter?.complete(null);
    _passwordWaiter = null;
    _hostKeyCompleter?.complete(false);
    _hostKeyCompleter = null;
    _stdoutSub?.cancel();
    _stdoutSub = null;
    final shell = _shell;
    _shell = null;
    if (shell != null) {
      try {
        shell.close();
      } catch (_) {}
    }
    final client = _client;
    _client = null;
    if (client != null) {
      unawaited(client.close().catchError((Object _) {}));
    }
    if (!_linkCtrl.isClosed) {
      _linkCtrl.add(null); // 唤醒 openSftpClient 等待者（随后见 _disposed）。
      _linkCtrl.close();
    }
    _hostKeyCtrl.close();
    _authCtrl.close();
    _stateCtrl.close();
    _dataCtrl.close();
    _exitCtrl.close();
    onDispose?.call(id);
  }

  // ── 内部收口 ───────────────────────────────────────────────

  Future<void> _restart() async {
    if (_disposed) return;
    _userDisconnecting = false;
    await _teardown();
    if (_disposed) return;
    _emitState(SessionState.connecting);
    await _connect();
  }

  Future<void> _teardown() async {
    _restarting = true;
    _epoch++;
    _flushTimer?.cancel();
    _flushTimer = null;
    _stdoutSub?.cancel();
    _stdoutSub = null;
    final shell = _shell;
    _shell = null;
    if (shell != null) {
      try {
        shell.close();
      } catch (_) {}
    }
    _passwordWaiter?.complete(null);
    _passwordWaiter = null;
    _hostKeyCompleter?.complete(false);
    _hostKeyCompleter = null;
    final client = _client;
    _client = null;
    if (client != null) {
      try {
        await client.close().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    _restarting = false;
  }

  void _onConnectionClosed(int epoch, ssh2.SSHClient client) {
    if (_disposed || epoch != _epoch || !identical(_client, client)) return;
    if (_restarting || _userDisconnecting) return;
    if (_authFailed) return; // 认证失败等待用户重试，不报断线。
    _client = null;
    if (_state == SessionState.ready) {
      _emitState(SessionState.disconnected, reason: 'connection-lost');
    } else if (_state == SessionState.connecting ||
        _state == SessionState.hostkey ||
        _state == SessionState.auth) {
      _fail('连接中断');
    }
  }

  void _fail(String reason) {
    if (_disposed) return;
    _emitState(SessionState.failed, reason: reason);
  }

  void _emitState(SessionState state, {String? reason}) {
    if (_disposed) return;
    if (!_linkCtrl.isClosed) _linkCtrl.add(null);
    _state = state;
    if (!_stateCtrl.isClosed) {
      _stateCtrl.add(SessionStateChange(state, reason: reason));
    }
  }

  /// 网络/握手错误 → 人话（§10 错误处理）。
  String? _networkErrorText(Object error, {bool orNull = false}) {
    if (error is SocketException) {
      final message = error.message.toLowerCase();
      if (message.contains('failed host lookup') ||
          message.contains('name or service not known')) {
        return '无法解析主机名';
      }
      return switch (error.osError?.errorCode) {
        110 || 111 => '连接被拒绝',
        101 => '网络不可达',
        113 => '主机不可达',
        _ => message.contains('timed out') ? '连接超时' : '网络错误',
      };
    }
    if (error is ssh2.SSHHandshakeError) {
      return 'SSH 握手失败：${error.message}';
    }
    if (error is ssh2.SSHHostkeyError) {
      return _state == SessionState.failed ? null : '主机密钥校验失败';
    }
    if (error is ssh2.SSHDisconnectError) {
      return '服务器断开连接：${error.message}';
    }
    if (error is ssh2.SSHAuthAbortError) {
      final Object? reason = error.reason;
      if (reason is SocketException) return _networkErrorText(reason);
      if (reason is ssh2.SSHError) {
        return orNull ? null : '连接中断';
      }
      return null;
    }
    if (orNull) return null;
    return '网络错误';
  }

  static String _nowStr() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
  }
}

/// 把解码后的字符串转交 [_onDecoded]（chunked conversion 的落点）。
class _DecodeSink implements Sink<String> {
  _DecodeSink(this._onText);

  final void Function(String) _onText;

  @override
  void add(String data) => _onText(data);

  @override
  void close() {}
}
