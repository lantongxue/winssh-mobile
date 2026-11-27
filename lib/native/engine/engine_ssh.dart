/// SSH 会话包装：frb 单流 SessionEvent 解复用回契约的六条 broadcast Stream
/// （与 mock 同口径：无监听者时丢弃，重开页面经 backlog() 回放）。
library;

import 'dart:async';

import '../api.dart';
import '../frb/api/ssh.dart' as frb_ssh;
import '../frb/api/types.dart' as frb;
import 'mappers.dart';

class EngineSshApi implements SshApi {
  @override
  Future<SshSessionApi> connect(ConnectOptions options) => guard(() async {
    final handle = await frb_ssh.sshConnect(
      options: connectOptionsToFrb(options),
    );
    return EngineSshSession(handle);
  });
}

class EngineSshSession implements SshSessionApi {
  EngineSshSession(this._handle) {
    // 构造即挂事件流：Rust 侧事件在 sink 注册前排入有界队列，不丢首帧。
    _sub = _handle.events().listen(
      _dispatch,
      onError: (Object _) {},
      onDone: _closeStreams,
    );
  }

  final frb_ssh.SessionHandle _handle;
  late final StreamSubscription<frb.SessionEvent> _sub;

  final _hostKey = StreamController<HostKeyEvent>.broadcast();
  final _auth = StreamController<AuthEvent>.broadcast();
  final _interactive = StreamController<InteractiveEvent>.broadcast();
  final _state = StreamController<SessionStateChange>.broadcast();
  final _data = StreamController<String>.broadcast();
  final _exit = StreamController<int?>.broadcast();

  @override
  String get id => _handle.id();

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

  void _dispatch(frb.SessionEvent event) {
    switch (event) {
      case frb.SessionEvent_State(:final state, :final reason):
        _state.add(SessionStateChange(sessionState(state), reason: reason));
      case frb.SessionEvent_HostKey(
        :final status,
        :final keyType,
        :final fingerprintSha256,
      ):
        _hostKey.add(
          HostKeyEvent(
            status: hostKeyStatus(status),
            keyType: keyType,
            fingerprintSha256: fingerprintSha256,
          ),
        );
      case frb.SessionEvent_Auth(:final methods, :final failure):
        _auth.add(
          AuthEvent(
            methods: methods.map(authMethodKind).toList(),
            failure: failure,
          ),
        );
      case frb.SessionEvent_Interactive(
        :final name,
        :final instruction,
        :final prompts,
      ):
        _interactive.add(
          InteractiveEvent(
            name: name,
            instruction: instruction,
            prompts: prompts.map(interactivePromptFromFrb).toList(),
          ),
        );
      case frb.SessionEvent_Data(:final data):
        _data.add(data);
      case frb.SessionEvent_Exit(:final code):
        _exit.add(code);
    }
  }

  @override
  Future<void> respondHostKey(bool trust) =>
      guard(() => _handle.respondHostKey(trust: trust));

  @override
  Future<void> authPassword(String password) =>
      guard(() => _handle.authPassword(password: password));

  @override
  Future<void> authKey(String privateKeyPem, {String? passphrase}) => guard(
    () => _handle.authKey(privateKeyPem: privateKeyPem, passphrase: passphrase),
  );

  @override
  Future<void> respondInteractive(List<String> answers) =>
      guard(() => _handle.respondInteractive(answers: answers));

  @override
  Future<void> openShell(int cols, int rows) =>
      guard(() => _handle.openShell(cols: cols, rows: rows));

  @override
  void write(String data) => _handle.write(data: data);

  @override
  void resize(int cols, int rows) => _handle.resize(cols: cols, rows: rows);

  @override
  Future<void> reconnect() => guard(() => _handle.reconnect());

  @override
  void disconnect() => _handle.disconnect();

  @override
  Future<bool> probe() => guard(() => _handle.probe());

  @override
  Future<String> backlog() => guard(() => _handle.backlog());

  @override
  void dispose() {
    _sub.cancel();
    _handle.dispose();
    _closeStreams();
  }

  void _closeStreams() {
    _hostKey.close();
    _auth.close();
    _interactive.close();
    _state.close();
    _data.close();
    _exit.close();
  }
}