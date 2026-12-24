/// 真实 FTP/FTPS 引擎，基于成熟的纯 Dart `ftpconnect` 客户端。
library;

import 'dart:async';
import 'dart:io';

import 'package:ftpconnect/ftpconnect.dart' as ftp;
import 'package:path/path.dart' as p;

import '../../domain/enums.dart';
import '../api.dart';

class DartFtpApi implements FtpApi {
  final Map<String, _DartFtpChannel> _sessions = {};
  final Map<String, HostRow> _hosts = {};

  /// 建立或复用浏览器控制连接。
  @override
  Future<FtpChannelApi> open(String sessionId, HostRow host) async {
    final existing = _sessions[sessionId];
    if (existing != null) {
      final previous = _hosts[sessionId];
      if (previous != null &&
          !existing._isClosed &&
          _sameConnection(previous, host)) {
        _hosts[sessionId] = host;
        return existing;
      }
      close(sessionId);
    }
    final channel = _DartFtpChannel(_newClient(host));
    try {
      await channel.connect();
      _sessions[sessionId] = channel;
      _hosts[sessionId] = host;
      return channel;
    } catch (_) {
      channel.close();
      rethrow;
    }
  }

  /// 传输任务使用独立控制连接，避免 LIST/上传/下载在同一 FTP 控制连接
  /// 上交叉发送命令。
  @override
  Future<FtpChannelApi> openTransfer(HostRow host) async {
    final channel = _DartFtpChannel(_newClient(host));
    try {
      await channel.connect();
      return channel;
    } catch (_) {
      channel.close();
      rethrow;
    }
  }

  @override
  Future<FtpTestResult> testConnection(HostRow host) async {
    final started = DateTime.now();
    final channel = _DartFtpChannel(_newClient(host));
    try {
      await channel.connect();
      final path = await channel.realPath('.');
      final entries = await channel.list(path);
      return FtpTestResult(
        latencyMs: DateTime.now().difference(started).inMilliseconds,
        itemCount: entries.length,
        currentDirectory: path,
      );
    } catch (e) {
      throw _asEngineException(e);
    } finally {
      channel.close();
    }
  }

  @override
  HostRow? hostForSession(String sessionId) => _hosts[sessionId];

  @override
  void close(String sessionId) {
    final channel = _sessions.remove(sessionId);
    _hosts.remove(sessionId);
    channel?.close();
  }

  static ftp.FTPConnect _newClient(HostRow host) {
    final settings = host.ftpSettings.security;
    final security = switch (settings) {
      FtpSecurity.plain => ftp.SecurityType.ftp,
      FtpSecurity.explicit => ftp.SecurityType.ftpes,
      FtpSecurity.implicit => ftp.SecurityType.ftps,
    };
    final port = host.port > 0 ? host.port : settings.defaultPort;
    return ftp.FTPConnect(
      host.hostname.trim(),
      port: port,
      user: host.user.trim().isEmpty ? 'anonymous' : host.user.trim(),
      pass: host.password,
      securityType: security,
      timeout: 30,
    );
  }

  static bool _sameConnection(HostRow a, HostRow b) =>
      a.hostname.trim() == b.hostname.trim() &&
      a.port == b.port &&
      a.user.trim() == b.user.trim() &&
      a.password == b.password &&
      a.ftpSettings.security == b.ftpSettings.security;

  static EngineException _asEngineException(Object error) {
    if (error is EngineException) return error;
    final text = error.toString();
    if (error is ftp.FTPConnectException) {
      return EngineException(text.replaceFirst('FTPConnectException: ', ''));
    }
    return EngineException(text);
  }
}

class _DartFtpChannel implements FtpChannelApi {
  _DartFtpChannel(this._client);

  final ftp.FTPConnect _client;
  String _current = '.';
  bool _closed = false;

  bool get _isClosed => _closed;

  Future<void> connect() async {
    try {
      final ok = await _client.connect();
      if (!ok) throw const EngineException('FTP 登录失败');
      final current = await _client.currentDirectory();
      _current = p.posix.normalize(current.isEmpty ? '.' : current);
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  void _ensureOpen() {
    if (_closed) throw const EngineException('FTP 连接已关闭');
  }

  @override
  Future<String> realPath(String path) async {
    _ensureOpen();
    if (path.isEmpty || path == '.') return _current;
    if (p.posix.isAbsolute(path)) return p.posix.normalize(path);
    return p.posix.normalize(p.posix.join(_current, path));
  }

  Future<T> _at<T>(String path, Future<T> Function() action) async {
    _ensureOpen();
    final target = await realPath(path);
    final previous = _current;
    if (target != previous) {
      final ok = await _client.changeDirectory(target);
      if (!ok) throw const EngineException('FTP 目录不存在或无权限');
      _current = target;
    }
    try {
      return await action();
    } finally {
      if (_current != previous) {
        try {
          if (await _client.changeDirectory(previous)) _current = previous;
        } catch (_) {}
      }
    }
  }

  @override
  Future<List<RemoteEntry>> list(String path) async {
    try {
      return await _at(path, () async {
        final values = await _listCurrentDirectory();
        return values
            .where((e) => e.name != '.' && e.name != '..')
            .map(_toRemoteEntry)
            .toList(growable: false);
      });
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<RemoteEntry> stat(String path) async {
    try {
      final absolute = await realPath(path);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final list = await this.list(parent);
      final found = list.where((e) => e.name == name).firstOrNull;
      if (found != null) return found;
      final size = await _at(parent, () => _client.sizeFile(name));
      if (size >= 0) {
        return RemoteEntry(
          name: name,
          kind: RemoteEntryKind.file,
          size: size,
          mtimeMs: 0,
          mode: 0,
          uid: 0,
          gid: 0,
        );
      }
      throw const EngineException('FTP 文件不存在');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<void> mkdir(String path) async {
    try {
      final absolute = await realPath(path);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final ok = await _at(parent, () => _client.makeDirectory(name));
      if (!ok) throw const EngineException('FTP 创建目录失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    try {
      final source = await realPath(from);
      final target = await realPath(to);
      final parent = p.posix.dirname(source);
      final sourceName = p.posix.basename(source);
      final targetName = p.posix.dirname(target) == parent
          ? p.posix.basename(target)
          : target;
      final ok = await _at(
        parent,
        () => _client.rename(sourceName, targetName),
      );
      if (!ok) throw const EngineException('FTP 重命名失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<void> remove(String path) async {
    try {
      final absolute = await realPath(path);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final ok = await _at(parent, () => _client.deleteFile(name));
      if (!ok) throw const EngineException('FTP 删除文件失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<void> removeDir(String path, {required bool recursive}) async {
    try {
      final absolute = await realPath(path);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final ok = recursive
          ? await _deleteDirectoryRecursive(absolute)
          : await _at(parent, () => _client.deleteEmptyDirectory(name));
      if (!ok) throw const EngineException('FTP 删除目录失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  /// FTP 没有递归删除命令。逐层清空目录后再删除目录本身，保持与
  /// SFTP 浏览器的递归删除语义一致。
  Future<bool> _deleteDirectoryRecursive(String absolute) async {
    final children = await _at(absolute, () async {
      return (await _listCurrentDirectory())
          .where((e) => e.name != '.' && e.name != '..')
          .toList(growable: false);
    });
    for (final child in children) {
      final childPath = p.posix.join(absolute, child.name);
      if (child.type == ftp.FTPEntryType.dir) {
        final removed = await _deleteDirectoryRecursive(childPath);
        if (!removed) return false;
      } else {
        final removed = await _at(
          absolute,
          () => _client.deleteFile(child.name),
        );
        if (!removed) return false;
      }
    }
    final parent = p.posix.dirname(absolute);
    final name = p.posix.basename(absolute);
    return _at(parent, () => _client.deleteDirectory(name));
  }

  Future<List<ftp.FTPEntry>> _listCurrentDirectory() async {
    try {
      return await _client.listDirectoryContent();
    } catch (_) {
      // MLSD is the package default. Some older FTP servers only expose
      // LIST, so retry once with the compatible command.
      _client.listCommand = ftp.ListCommand.list;
      return _client.listDirectoryContent();
    }
  }

  @override
  Future<void> download(
    String remotePath,
    String localPath, {
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final absolute = await realPath(remotePath);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final total = await stat(absolute).then((e) => e.size);
      final local = File(localPath);
      await local.parent.create(recursive: true);
      final ok = await _at(
        parent,
        () => _client.downloadFile(
          name,
          local,
          onProgress: onProgress == null
              ? null
              : (_, done, size) => onProgress(done, size > 0 ? size : total),
        ),
      );
      if (!ok) throw const EngineException('FTP 下载失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  Future<void> upload(
    String localPath,
    String remotePath, {
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final absolute = await realPath(remotePath);
      final parent = p.posix.dirname(absolute);
      final name = p.posix.basename(absolute);
      final local = File(localPath);
      final total = await local.length();
      final ok = await _at(
        parent,
        () => _client.uploadFile(
          local,
          sRemoteName: name,
          onProgress: onProgress == null
              ? null
              : (_, done, size) => onProgress(done, size > 0 ? size : total),
        ),
      );
      if (!ok) throw const EngineException('FTP 上传失败');
    } catch (e) {
      throw DartFtpApi._asEngineException(e);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    unawaited(_client.disconnect().catchError((_) => false));
  }

  static RemoteEntry _toRemoteEntry(ftp.FTPEntry entry) {
    final kind = switch (entry.type) {
      ftp.FTPEntryType.dir => RemoteEntryKind.dir,
      ftp.FTPEntryType.link => RemoteEntryKind.link,
      ftp.FTPEntryType.file => RemoteEntryKind.file,
      ftp.FTPEntryType.unknown => RemoteEntryKind.other,
    };
    return RemoteEntry(
      name: entry.name,
      kind: kind,
      size: entry.size ?? 0,
      mtimeMs: entry.modifyTime?.millisecondsSinceEpoch ?? 0,
      mode: _parseMode(entry.mode ?? entry.permission),
      uid: entry.uid ?? 0,
      gid: entry.gid ?? 0,
    );
  }

  static int _parseMode(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return 0;
    if (RegExp(r'^[0-7]{3,4}$').hasMatch(value)) {
      return int.tryParse(value, radix: 8) ?? 0;
    }
    if (value.length != 9) return 0;
    var mode = 0;
    for (var i = 0; i < value.length; i++) {
      mode = (mode << 1) | (value[i] == '-' ? 0 : 1);
    }
    return mode;
  }
}
