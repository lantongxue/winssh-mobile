/// 真实 SFTP 通道（dartssh2 SFTP v3，design §5.5 / §3.5）。
///
/// 错误码收敛为 UI 认识的集合：ENOENT / EACCES / EFAIL / ECONN。
/// SFTP v3 的通用 failure 不猜 errno（design §10 / m0 清单 R4）。
library;

import 'package:dartssh2/dartssh2.dart' as ssh2;

import '../api.dart';

class DartSftpChannel implements SftpChannelApi {
  DartSftpChannel(this._client);

  final ssh2.SftpClient _client;
  bool _closed = false;

  Future<T> _guard<T>(Future<T> Function() fn) async {
    if (_closed) throw const SftpError('ECONN');
    try {
      return await fn();
    } catch (e) {
      throw _mapError(e);
    }
  }

  static SftpError _mapError(Object e) {
    if (e is SftpError) return e;
    if (e is ssh2.SftpStatusError) {
      return switch (e.code) {
        2 => const SftpError('ENOENT'),
        3 => const SftpError('EACCES'),
        6 || 7 => const SftpError('ECONN'),
        _ => const SftpError('EFAIL'),
      };
    }
    if (e is ssh2.SftpAbortError) return const SftpError('ECONN');
    // 连接/通道层错误（断线、会话已关闭）统一归为连接中断。
    if (e is ssh2.SSHError) return const SftpError('ECONN');
    return const SftpError('EFAIL');
  }

  static String _join(String dir, String name) {
    if (dir == '/') return '/$name';
    if (dir.endsWith('/')) return '$dir$name';
    return '$dir/$name';
  }

  @override
  Future<String> realPath(String path) =>
      _guard(() => _client.absolute(path));

  @override
  Future<List<RemoteEntry>> list(String path) async {
    final names = await _guard(() => _client.listdir(path));
    return [
      for (final name in names)
        if (name.filename != '.' && name.filename != '..')
          _entry(name.filename, name.attr, longname: name.longname),
    ];
  }

  @override
  Future<RemoteEntry> stat(String path) async {
    final attrs = await _guard(
      () => _client.stat(path, followLink: false),
    );
    final name = path == '/'
        ? '/'
        : path.split('/').where((s) => s.isNotEmpty).last;
    return _entry(name, attrs);
  }

  @override
  Future<void> mkdir(String path) => _guard(() => _client.mkdir(path));

  @override
  Future<void> rename(String from, String to) =>
      _guard(() => _client.rename(from, to));

  @override
  Future<void> remove(String path) => _guard(() => _client.remove(path));

  @override
  Future<void> removeDir(String path, {required bool recursive}) async {
    if (recursive) {
      final entries = await list(path);
      for (final entry in entries) {
        final child = _join(path, entry.name);
        if (entry.kind == RemoteEntryKind.dir) {
          await removeDir(child, recursive: true);
        } else {
          // 符号链接按文件删除，绝不跟随（防止指到目录外/成环）。
          await remove(child);
        }
      }
    }
    await _guard(() => _client.rmdir(path));
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _client.close().catchError((Object _) {});
  }

  static RemoteEntry _entry(
    String name,
    ssh2.SftpFileAttrs attrs, {
    String? longname,
  }) {
    final type = attrs.mode?.type;
    final kind = switch (type) {
      ssh2.SftpFileType.directory => RemoteEntryKind.dir,
      ssh2.SftpFileType.symbolicLink => RemoteEntryKind.link,
      ssh2.SftpFileType.regularFile => RemoteEntryKind.file,
      ssh2.SftpFileType.unknown => RemoteEntryKind.file,
      _ => RemoteEntryKind.other,
    };
    String? linkTarget;
    if (kind == RemoteEntryKind.link) {
      final marker = longname?.indexOf(' -> ');
      if (marker != null && marker >= 0) {
        linkTarget = longname!.substring(marker + 4).trim();
      }
    }
    return RemoteEntry(
      name: name,
      kind: kind,
      size: attrs.size ?? 0,
      mtimeMs: (attrs.modifyTime ?? 0) * 1000,
      mode: (attrs.mode?.value ?? 0) & 0xFFF,
      uid: attrs.userID ?? 0,
      gid: attrs.groupID ?? 0,
      linkTarget: linkTarget,
    );
  }
}
