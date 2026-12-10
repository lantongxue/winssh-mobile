/// RFC 1928 / RFC 1929 SOCKS5 代理隧道实现，适配 `dartssh2` 的 [ssh2.SSHSocket]。
///
/// 关键实现细节：
/// - 仅对底层 [Socket] 执行一次 `listen`，避免单订阅流重复订阅报错；
/// - 握手完成后把同包中已到达的尾随字节（如 SSH 服务端 `SSH-2.0-...` banner）
///   原样前置推入输出流，不丢包、不阻塞。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart' as ssh2;

class Socks5SshSocket implements ssh2.SSHSocket {
  Socks5SshSocket._(this._socket, this._stream);

  final Socket _socket;
  final Stream<Uint8List> _stream;

  @override
  Stream<Uint8List> get stream => _stream;

  @override
  StreamSink<List<int>> get sink => _socket;

  @override
  Future<void> close() => _socket.close();

  @override
  Future<void> flush() => _socket.flush();

  @override
  void destroy() => _socket.destroy();

  @override
  Future<void> get done => _socket.done;

  /// 通过 SOCKS5 代理 [proxyHost]:[proxyPort] 连接到目标 [targetHost]:[targetPort]。
  static Future<ssh2.SSHSocket> connect({
    required String proxyHost,
    required int proxyPort,
    required String targetHost,
    required int targetPort,
    String username = '',
    String password = '',
    Duration? timeout,
  }) async {
    final socket = await Socket.connect(
      proxyHost,
      proxyPort,
      timeout: timeout,
    );

    final reader = _SocketByteReader(socket);

    Future<T> withTimeout<T>(Future<T> future) {
      if (timeout == null) return future;
      return future.timeout(timeout);
    }

    try {
      // 1. 认证方法协商（RFC 1928 §3）
      final useAuth = username.isNotEmpty || password.isNotEmpty;
      socket.add(
        Uint8List.fromList([
          0x05,
          useAuth ? 2 : 1,
          0x00, // No authentication
          if (useAuth) 0x02, // Username/Password
        ]),
      );
      await withTimeout(socket.flush());

      final greetingReply = await withTimeout(reader.readExact(2));
      if (greetingReply[0] != 0x05) {
        throw const SocketException('SOCKS5 代理响应协议版本无效');
      }
      final chosenMethod = greetingReply[1];
      if (chosenMethod == 0xFF) {
        throw const SocketException('SOCKS5 代理拒绝了认证方式');
      }

      // 2. 用户名/密码子协商（RFC 1929）
      if (chosenMethod == 0x02) {
        final userBytes = utf8.encode(username);
        final passBytes = utf8.encode(password);
        if (userBytes.length > 255 || passBytes.length > 255) {
          throw const SocketException('SOCKS5 代理用户名或密码过长');
        }
        socket.add(
          Uint8List.fromList([
            0x01,
            userBytes.length,
            ...userBytes,
            passBytes.length,
            ...passBytes,
          ]),
        );
        await withTimeout(socket.flush());

        final authReply = await withTimeout(reader.readExact(2));
        if (authReply[0] != 0x01 || authReply[1] != 0x00) {
          throw const SocketException('SOCKS5 代理身份认证失败');
        }
      } else if (chosenMethod != 0x00) {
        throw SocketException('SOCKS5 代理选择了不支持的认证方式: 0x${chosenMethod.toRadixString(16)}');
      }

      // 3. CONNECT 请求（RFC 1928 §4）
      final addrBytes = _encodeTargetAddress(targetHost);
      socket.add(
        Uint8List.fromList([
          0x05,
          0x01, // CMD = CONNECT
          0x00, // RSV
          ...addrBytes,
          (targetPort >> 8) & 0xFF,
          targetPort & 0xFF,
        ]),
      );
      await withTimeout(socket.flush());

      // 4. CONNECT 响应（RFC 1928 §6）
      final header = await withTimeout(reader.readExact(4));
      if (header[0] != 0x05) {
        throw const SocketException('SOCKS5 连接响应协议版本无效');
      }
      if (header[1] != 0x00) {
        throw SocketException(_replyErrorMessage(header[1]));
      }

      final atyp = header[3];
      final int addrLen;
      switch (atyp) {
        case 0x01:
          addrLen = 4; // IPv4
        case 0x03:
          addrLen = (await withTimeout(reader.readExact(1)))[0]; // Domain
        case 0x04:
          addrLen = 16; // IPv6
        default:
          throw SocketException('SOCKS5 响应地址类型未知: $atyp');
      }
      // 读取 BND.ADDR + BND.PORT(2)
      await withTimeout(reader.readExact(addrLen + 2));

      // 5. 交接剩余缓冲字节与后续实时字节流
      final stream = reader.detachStream();
      return Socks5SshSocket._(socket, stream);
    } catch (_) {
      reader.dispose();
      socket.destroy();
      rethrow;
    }
  }

  static List<int> _encodeTargetAddress(String host) {
    final parsed = InternetAddress.tryParse(host);
    if (parsed != null) {
      if (parsed.type == InternetAddressType.IPv4) {
        return [0x01, ...parsed.rawAddress];
      }
      if (parsed.type == InternetAddressType.IPv6) {
        return [0x04, ...parsed.rawAddress];
      }
    }
    final domainBytes = utf8.encode(host);
    if (domainBytes.length > 255) {
      throw const SocketException('目标主机名超过 SOCKS5 255 字节上限');
    }
    return [0x03, domainBytes.length, ...domainBytes];
  }

  static String _replyErrorMessage(int rep) => switch (rep) {
    0x01 => 'SOCKS5 代理服务器内部错误',
    0x02 => 'SOCKS5 规则集拒绝连接',
    0x03 => 'SOCKS5 目标网络不可达（请确认 EasyTier 组网节点在线）',
    0x04 => 'SOCKS5 目标主机不可达',
    0x05 => 'SOCKS5 目标拒绝连接',
    0x06 => 'SOCKS5 TTL 超时',
    0x07 => 'SOCKS5 不支持的命令',
    0x08 => 'SOCKS5 不支持的地址类型',
    _ => 'SOCKS5 连接失败（错误码 0x${rep.toRadixString(16)}）',
  };
}

/// 单订阅字节缓冲读取器：握手期间按需读取精确字节数，结束后无损移交为 Stream。
class _SocketByteReader {
  _SocketByteReader(Socket socket) {
    _sub = socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = [];
  Completer<void>? _dataAvailable;
  Object? _error;
  StackTrace? _stackTrace;
  bool _done = false;
  bool _detached = false;
  StreamController<Uint8List>? _passthrough;

  void _onData(Uint8List chunk) {
    if (chunk.isEmpty) return;
    if (_detached) {
      _passthrough?.add(chunk);
      return;
    }
    _buffer.addAll(chunk);
    _wake();
  }

  void _onError(Object error, StackTrace stackTrace) {
    if (_detached) {
      _passthrough?.addError(error, stackTrace);
      return;
    }
    _error = error;
    _stackTrace = stackTrace;
    _wake();
  }

  void _onDone() {
    _done = true;
    if (_detached) {
      _passthrough?.close();
      return;
    }
    _wake();
  }

  void _wake() {
    final c = _dataAvailable;
    _dataAvailable = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  Future<Uint8List> readExact(int count) async {
    while (_buffer.length < count) {
      if (_error != null) {
        Error.throwWithStackTrace(_error!, _stackTrace ?? StackTrace.current);
      }
      if (_done) {
        throw const SocketException('SOCKS5 握手期间连接被提前关闭');
      }
      _dataAvailable ??= Completer<void>();
      await _dataAvailable!.future;
    }
    final result = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return result;
  }

  Stream<Uint8List> detachStream() {
    _detached = true;
    final ctrl = StreamController<Uint8List>(
      onPause: () => _sub.pause(),
      onResume: () => _sub.resume(),
      onCancel: () => _sub.cancel(),
    );
    _passthrough = ctrl;
    if (_buffer.isNotEmpty) {
      ctrl.add(Uint8List.fromList(_buffer));
      _buffer.clear();
    }
    if (_error != null) {
      ctrl.addError(_error!, _stackTrace);
    }
    if (_done) {
      ctrl.close();
    }
    return ctrl.stream;
  }

  void dispose() {
    _sub.cancel();
    _passthrough?.close();
  }
}
