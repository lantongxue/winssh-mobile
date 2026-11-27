import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../api.dart';
import 'mock_store.dart';

/// mock SSH 会话：完整状态机 + 回声 shell（M1 开发/测试用，
/// 引擎接入后由 russh 实现替换，接口不变）。
///
/// 演示约定：任意非空密码/私钥通过；用户名 `otp` 走 keyboard-interactive；
/// 主机名 `changed.*` 模拟密钥变更高危路径。
class MockSshSession implements SshSessionApi {
  MockSshSession(this._store, this.options, this.id) {
    _start();
  }

  final MockStore _store;
  final ConnectOptions options;

  @override
  final String id;

  final _hostKey = StreamController<HostKeyEvent>.broadcast();
  final _auth = StreamController<AuthEvent>.broadcast();
  final _interactive = StreamController<InteractiveEvent>.broadcast();
  final _state = StreamController<SessionStateChange>.broadcast();
  final _data = StreamController<String>.broadcast();
  final _exit = StreamController<int?>.broadcast();
  final List<Timer> _timers = [];

  SessionState _currentState = SessionState.connecting;
  String? _lastFailure;
  bool _shellOpen = false;
  bool _disposed = false;
  String _line = '';
  final StringBuffer _backlog = StringBuffer();
  static const _backlogCap = 256 * 1024; // §3.4：256KB 环形缓冲

  @override
  Stream<HostKeyEvent> get onHostKey => _hostKey.stream;
  @override
  Stream<AuthEvent> get onAuth => _auth.stream;
  @override
  Stream<InteractiveEvent> get onInteractive => _interactive.stream;
  @override
  Stream<SessionStateChange> get onState => _state.stream;
  @override
  Stream<String> get onData => _data.stream;
  @override
  Stream<int?> get onExit => _exit.stream;

  String get _shortHost => options.host.split('.').first;

  String get _prompt =>
      '${options.username}@$_shortHost:~${options.username == 'root' ? '#' : '\$'} ';

  String get _fingerprint {
    final suffix = options.host.startsWith('changed.') ? ':changed' : '';
    final digest = sha256.convert(
      utf8.encode('${options.host}:${options.port}$suffix'),
    );
    return 'SHA256:${base64Url.encode(digest.bytes).replaceAll('=', '')}';
  }

  void _later(int ms, void Function() fn) {
    if (_disposed) return;
    _timers.add(Timer(Duration(milliseconds: ms), () {
      if (!_disposed) fn();
    }));
  }

  void _emitState(SessionState state, {String? reason}) {
    _currentState = state;
    if (!_state.isClosed) {
      _state.add(SessionStateChange(state, reason: reason));
    }
  }

  void _emitData(String data) {
    _backlog.write(data);
    if (_backlog.length > _backlogCap) {
      final text = _backlog.toString();
      _backlog
        ..clear()
        ..write(text.substring(text.length - _backlogCap));
    }
    if (!_data.isClosed) _data.add(data);
  }

  void _start() {
    _emitState(SessionState.connecting);
    _later(400, _checkHostKey);
  }

  void _checkHostKey() {
    final record = _store.trustedFor(options.host, options.port);
    if (record == null) {
      _emitState(SessionState.hostkey);
      _hostKey.add(
        HostKeyEvent(
          status: HostKeyStatus.unknown,
          keyType: 'ED25519',
          fingerprintSha256: _fingerprint,
        ),
      );
      return;
    }
    if (record.fingerprint != _fingerprint) {
      _emitState(SessionState.hostkey);
      _hostKey.add(
        HostKeyEvent(
          status: HostKeyStatus.changed,
          keyType: 'ED25519',
          fingerprintSha256: _fingerprint,
        ),
      );
      return;
    }
    _store.touchTrust(options.host, options.port);
    _toAuth();
  }

  @override
  Future<void> respondHostKey(bool trust) async {
    if (_currentState != SessionState.hostkey) return;
    if (!trust) {
      _emitState(SessionState.failed, reason: 'hostkey-rejected');
      return;
    }
    _store.recordTrust(options.host, options.port, 'ED25519', _fingerprint);
    _toAuth();
  }

  void _toAuth() {
    _emitState(SessionState.auth);
    if (options.username == 'otp') {
      _interactive.add(
        const InteractiveEvent(
          name: 'keyboard-interactive',
          instruction: 'Two-factor authentication',
          prompts: [InteractivePrompt(prompt: 'Verification code: ', echo: true)],
        ),
      );
      return;
    }
    _auth.add(
      AuthEvent(
        methods: const [
          AuthMethodKind.password,
          AuthMethodKind.publickey,
          AuthMethodKind.keyboardInteractive,
        ],
        failure: _lastFailure,
      ),
    );
  }

  @override
  Future<void> authPassword(String password) async {
    _later(350, () {
      if (password.isEmpty) {
        _authFail('密码错误');
      } else {
        _ready();
      }
    });
  }

  @override
  Future<void> authKey(String privateKeyPem, {String? passphrase}) async {
    _later(350, () {
      if (privateKeyPem.isEmpty) {
        _authFail('私钥无效');
      } else if (passphrase == 'wrong') {
        _authFail('口令错误');
      } else {
        _ready();
      }
    });
  }

  @override
  Future<void> respondInteractive(List<String> answers) async {
    _later(350, () {
      final code = answers.isEmpty ? '' : answers.first;
      if (code.length == 6 && int.tryParse(code) != null) {
        _ready();
      } else {
        _authFail('验证码错误');
      }
    });
  }

  void _authFail(String reason) {
    _lastFailure = reason;
    _emitState(SessionState.auth);
    _auth.add(
      AuthEvent(
        methods: const [
          AuthMethodKind.password,
          AuthMethodKind.publickey,
          AuthMethodKind.keyboardInteractive,
        ],
        failure: reason,
      ),
    );
  }

  void _ready() {
    _lastFailure = null;
    _emitState(SessionState.ready);
  }

  @override
  Future<void> openShell(int cols, int rows) async {
    if (_currentState != SessionState.ready) return;
    _shellOpen = true;
    _emitData(
      'Last login: Tue Nov 25 09:12:44 2026 from 10.0.0.2\r\n'
      'Welcome to Ubuntu 24.04.1 LTS (GNU/Linux 6.8.0-45-generic x86_64)\r\n'
      '\r\n'
      '$_prompt',
    );
  }

  @override
  void write(String data) {
    if (_currentState != SessionState.ready || !_shellOpen) return;
    for (final ch in data.split('')) {
      switch (ch) {
        case '\r':
          _runLine();
        case '\x03': // Ctrl+C
          _line = '';
          _emitData('^C\r\n$_prompt');
        case '\x7f': // Backspace
          if (_line.isNotEmpty) {
            _line = _line.substring(0, _line.length - 1);
            _emitData('\b \b');
          }
        default:
          _line += ch;
          _emitData(ch);
      }
    }
  }

  void _runLine() {
    final cmd = _line.trim();
    _line = '';
    var out = '';
    if (cmd.isEmpty) {
      out = '';
    } else if (cmd == 'help') {
      out = 'mock shell: help ls pwd whoami uname clear echo exit';
    } else if (cmd == 'ls') {
      out = 'app  backup.tar.gz  big.iso  config.yml  current  deploy.log  releases  shared';
    } else if (cmd == 'pwd') {
      out = '/home/deploy';
    } else if (cmd == 'whoami') {
      out = options.username;
    } else if (cmd == 'uname' || cmd == 'uname -a') {
      out = 'Linux $_shortHost 6.8.0-45-generic #45-Ubuntu SMP x86_64 GNU/Linux';
    } else if (cmd == 'clear') {
      _emitData('\x1b[2J\x1b[H$_prompt');
      return;
    } else if (cmd.startsWith('echo ')) {
      out = cmd.substring(5);
    } else if (cmd == 'exit') {
      _emitData('\r\nlogout\r\n');
      _shellOpen = false;
      _exit.add(0);
      _emitState(SessionState.disconnected, reason: 'exit');
      return;
    } else {
      out = 'bash: ${cmd.split(' ').first}: command not found';
    }
    _emitData('\r\n${out.isEmpty ? '' : '$out\r\n'}$_prompt');
  }

  @override
  void resize(int cols, int rows) {}

  @override
  Future<void> reconnect() async {
    _timers
      ..forEach((t) => t.cancel())
      ..clear();
    _shellOpen = false;
    _line = '';
    _lastFailure = null;
    _start(); // backlog 保留（§5.4：旧输出不清空）
  }

  @override
  void disconnect() {
    _shellOpen = false;
    _emitState(SessionState.disconnected, reason: 'user');
  }

  @override
  Future<bool> probe() async => _currentState == SessionState.ready;

  @override
  Future<String> backlog() async => _backlog.toString();

  @override
  void dispose() {
    _disposed = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _hostKey.close();
    _auth.close();
    _interactive.close();
    _state.close();
    _data.close();
    _exit.close();
  }
}