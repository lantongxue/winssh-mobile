import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../api.dart';

/// 占位 SSH 会话：完整状态机 + 回声 shell（开发/测试用，
/// dartssh2 接入后由真实实现替换，接口不变）。
///
/// 演示约定：任意非空密码/私钥通过；主机名 `changed.*` 模拟密钥变更高危路径。
class StubSshSession implements SshSessionApi {
  StubSshSession(this._trusted, this.options, this.id) {
    _start();
  }

  final TrustedHostStore _trusted;
  final ConnectOptions options;

  @override
  final String id;

  final _hostKey = StreamController<HostKeyEvent>.broadcast();
  final _auth = StreamController<AuthEvent>.broadcast();
  final _state = StreamController<SessionStateChange>.broadcast();
  final _data = StreamController<String>.broadcast();
  final _exit = StreamController<int?>.broadcast();
  final List<Timer> _timers = [];

  SessionState _currentState = SessionState.connecting;
  String? _lastFailure;
  bool _shellOpen = false;
  bool _disposed = false;
  int _execTick = 0;
  final Set<int> _killedPids = {};
  String _line = '';
  final StringBuffer _backlog = StringBuffer();
  static const _backlogCap = 256 * 1024; // §3.4：256KB 环形缓冲

  @override
  Stream<HostKeyEvent> get onHostKey => _hostKey.stream;
  @override
  Stream<AuthEvent> get onAuth => _auth.stream;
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
    _timers.add(
      Timer(Duration(milliseconds: ms), () {
        if (!_disposed) fn();
      }),
    );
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
    final record = _trusted.trustedFor(options.host, options.port);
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
    _trusted.touchTrust(options.host, options.port);
    _toAuth();
  }

  @override
  Future<void> respondHostKey(bool trust) async {
    if (_currentState != SessionState.hostkey) return;
    if (!trust) {
      _emitState(SessionState.failed, reason: 'hostkey-rejected');
      return;
    }
    _trusted.recordTrust(options.host, options.port, 'ED25519', _fingerprint);
    _toAuth();
  }

  void _toAuth() {
    _emitState(SessionState.auth);
    _auth.add(
      AuthEvent(
        methods: const [AuthMethodKind.password, AuthMethodKind.publickey],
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

  void _authFail(String reason) {
    _lastFailure = reason;
    _emitState(SessionState.auth);
    _auth.add(
      AuthEvent(
        methods: const [AuthMethodKind.password, AuthMethodKind.publickey],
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
      out = 'stub shell: help ls pwd whoami uname clear echo exit';
    } else if (cmd == 'ls') {
      out = 'app  backup.tar.gz  big.iso  config.yml  current  deploy.log  releases  shared';
    } else if (cmd == 'pwd') {
      out = '/home/deploy';
    } else if (cmd == 'whoami') {
      out = options.username;
    } else if (cmd == 'uname' || cmd == 'uname -a') {
      out =
          'Linux $_shortHost 6.8.0-45-generic #45-Ubuntu SMP x86_64 GNU/Linux';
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
  Future<SshExecResult> exec(
    String command, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_disposed || _currentState != SessionState.ready) {
      throw const EngineException('连接已断开');
    }
    if (options.host.startsWith('nonlinux.')) {
      return const SshExecResult(stdout: '##end\n', exitCode: 0);
    }
    if (command.startsWith('kill ')) {
      final parts = command.trim().split(RegExp(r'\s+'));
      final pid = int.tryParse(parts.last);
      if (pid != null) _killedPids.add(pid);
      return const SshExecResult(stdout: '', exitCode: 0);
    }
    if (command.contains('##status') && command.contains('##stat')) {
      final match = RegExp(r'pid=(\d+)').firstMatch(command);
      final pid = int.tryParse(match?.group(1) ?? '') ?? 2841;
      return SshExecResult(
        stdout: _stubProcessDetailOutput(pid),
        exitCode: 0,
      );
    }
    if (command.contains('##mem')) {
      return SshExecResult(
        stdout: _stubMonitorOutput(includeProcs: command.contains('##proc')),
        exitCode: 0,
      );
    }
    return const SshExecResult(stdout: '', exitCode: 0);
  }

  String _stubMonitorOutput({required bool includeProcs}) {
    _execTick++;
    final u1 = 4198920.0 + _execTick * 3.0;
    final u2 = u1 + 0.3;
    final step = _execTick * 120;
    final rx = 142600000000 + _execTick * 3800000;
    final tx = 88300000000 + _execTick * 920000;
    final sb = StringBuffer()
      ..writeln('##hz')
      ..writeln('100 4')
      ..writeln('##window')
      ..writeln('${u1.toStringAsFixed(2)} ${(includeProcs ? u2 : u1).toStringAsFixed(2)}')
      ..writeln('##uptime')
      ..writeln('${u2.toStringAsFixed(2)} 120000.00')
      ..writeln('##load')
      ..writeln('0.82 0.94 1.15 2/142 5102')
      ..writeln('##os')
      ..writeln('Linux 6.8.0-49-generic')
      ..writeln('x86_64')
      ..writeln('Ubuntu 24.04.1 LTS')
      ..writeln('##cpu')
      ..writeln('cpu  ${10000 + step} 200 ${3000 + step ~/ 3} ${26000 + step * 2} 600 0 120 0 0 0')
      ..writeln('cpu0 ${2600 + step} 50 ${800 + step ~/ 4} ${6400 + step} 120 0 30 0 0 0')
      ..writeln('cpu1 ${2200 + step} 40 ${700 + step ~/ 4} ${6800 + step} 100 0 25 0 0 0')
      ..writeln('cpu2 ${2800 + step} 60 ${900 + step ~/ 4} ${6000 + step} 180 0 35 0 0 0')
      ..writeln('cpu3 ${2400 + step} 50 ${600 + step ~/ 4} ${6800 + step} 200 0 30 0 0 0')
      ..writeln('@@');
    if (includeProcs) {
      sb
        ..writeln('cpu  ${10075 + step} 200 ${3024 + step ~/ 3} ${26190 + step * 2} 608 0 123 0 0 0')
        ..writeln('cpu0 ${2632 + step} 50 ${810 + step ~/ 4} ${6440 + step} 122 0 31 0 0 0')
        ..writeln('cpu1 ${2215 + step} 40 ${706 + step ~/ 4} ${6862 + step} 102 0 25 0 0 0')
        ..writeln('cpu2 ${2845 + step} 60 ${912 + step ~/ 4} ${6025 + step} 182 0 36 0 0 0')
        ..writeln('cpu3 ${2420 + step} 50 ${606 + step ~/ 4} ${6856 + step} 202 0 30 0 0 0');
    }
    sb
      ..writeln('##mem')
      ..writeln('MemTotal:       33554432 kB')
      ..writeln('MemFree:         7864320 kB')
      ..writeln('MemAvailable:   12687769 kB')
      ..writeln('Buffers:          942080 kB')
      ..writeln('Cached:          3981312 kB')
      ..writeln('SwapTotal:       4194304 kB')
      ..writeln('SwapFree:        3774874 kB')
      ..writeln('##net')
      ..writeln('Inter-|   Receive | Transmit')
      ..writeln(' face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed')
      ..writeln('    lo: 12000 100 0 0 0 0 0 0 12000 100 0 0 0 0 0 0')
      ..writeln('  eth0: $rx 900000 0 0 0 0 0 0 $tx 650000 0 0 0 0 0 0')
      ..writeln('##disk')
      ..writeln('Filesystem 1024-blocks Used Available Capacity Mounted on')
      ..writeln('/dev/nvme0n1p2 209715200 143025766 66689434 68% /')
      ..writeln('/dev/nvme1n1 1073741824 944892805 128849019 88% /data');
    if (includeProcs) {
      final rows = [
        (2841, 18.4, 'R', 421888, 'nginx', 'www-data', '/usr/sbin/nginx -g daemon off;'),
        (1912, 9.6, 'R', 4928307, 'postgres', 'postgres', 'postgres: writer process -D /var/lib/postgresql/data'),
        (3409, 5.2, 'R', 2097152, 'order-worker', 'app', '/srv/order-worker/bin/worker --concurrency=16'),
        (1604, 2.1, 'S', 2936012, 'redis-server', 'redis', 'redis-server *:6379 --appendonly yes'),
      ].where((r) => !_killedPids.contains(r.$1)).toList();
      sb.writeln('##proc');
      for (final r in rows) {
        sb.writeln('${r.$1}\t${r.$2}\t${r.$3}\t${r.$4}\t${r.$5}');
      }
      sb.writeln('##ps');
      for (final r in rows) {
        sb.writeln('${r.$1} ${r.$6} ${r.$7}');
      }
      sb
        ..writeln('##proccount')
        ..writeln('${138 + rows.length}');
    }
    sb.writeln('##end');
    return sb.toString();
  }

  String _stubProcessDetailOutput(int pid) {
    if (_killedPids.contains(pid)) {
      return '##missing\n##end\n';
    }
    _execTick++;
    final u1 = 4198920.0 + _execTick * 2.0;
    final utime = 12000 + _execTick * 35;
    final stime = 3200 + _execTick * 8;
    return '''
##hz
100 4
##window
${u1.toStringAsFixed(2)} ${u1.toStringAsFixed(2)}
##uptime
${u1.toStringAsFixed(2)} 120000.00
##memtotal
33554432
##stat
$pid (nginx) R 2801 2801 2801 0 -1 4194560 0 0 0 0 $utime $stime 0 0 20 0 16 0 264200000 680000000 105472 18446744073709551615
@@
##status
Name:	nginx
State:	R (running)
PPid:	2801
Threads:	16
VmSize:	664062 kB
VmRSS:	421888 kB
VmSwap:	0 kB
##io
read_bytes: ${84000000 + _execTick * 2100000}
write_bytes: ${32000000 + _execTick * 840000}
##fd
284
##cwd
ok:/etc/nginx
##meta
1
##exe
ok:/usr/sbin/nginx
##cmdline
/usr/sbin/nginx
-g
daemon off;
-c
/etc/nginx/nginx.conf
##limits
65535
##user
www-data www-data
##parent
nginx
##cgroup
0::/system.slice/docker-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef.scope
0::/system.slice/nginx.service
##ports
tcp	0.0.0.0:80
tcp	0.0.0.0:443
##end
''';
  }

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
    _state.close();
    _data.close();
    _exit.close();
  }
}

/// TOFU 信任记录内存仓（仅占位实现用；真实引擎落 trusted_hosts 表）。
class TrustedHostStore {
  final List<TrustedHostEntry> trusted = [];

  TrustedHostEntry? trustedFor(String hostname, int port) {
    for (final t in trusted) {
      if (t.hostname == hostname && t.port == port) return t;
    }
    return null;
  }

  void recordTrust(
    String hostname,
    int port,
    String keyType,
    String fingerprint,
  ) {
    final existing = trustedFor(hostname, port);
    final nowStr = _nowStr();
    if (existing != null) {
      trusted.remove(existing);
      trusted.add(
        TrustedHostEntry(
          hostname: hostname,
          port: port,
          keyType: keyType,
          fingerprint: fingerprint,
          createdAt: existing.createdAt,
          lastSeen: nowStr,
        ),
      );
    } else {
      trusted.add(
        TrustedHostEntry(
          hostname: hostname,
          port: port,
          keyType: keyType,
          fingerprint: fingerprint,
          createdAt: nowStr,
          lastSeen: nowStr,
        ),
      );
    }
  }

  void touchTrust(String hostname, int port) {
    final existing = trustedFor(hostname, port);
    if (existing == null) return;
    trusted.remove(existing);
    trusted.add(
      TrustedHostEntry(
        hostname: existing.hostname,
        port: existing.port,
        keyType: existing.keyType,
        fingerprint: existing.fingerprint,
        createdAt: existing.createdAt,
        lastSeen: _nowStr(),
      ),
    );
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
