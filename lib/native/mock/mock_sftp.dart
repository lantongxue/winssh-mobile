import 'dart:convert';
import 'dart:typed_data';

import '../api.dart';

/// mock 远程文件系统（每会话一棵虚拟树）。
class MockFs {
  MockFs() {
    _seed();
  }

  final Map<String, MockFsNode> nodes = {'/': MockFsNode.dir(0)};

  static const home = '/home/deploy';

  void _seed() {
    void dir(String path, int ageDays) =>
        nodes[path] = MockFsNode.dir(ageDays);
    void file(String path, int size, int ageDays, {int mode = 0x1A4}) =>
        nodes[path] = MockFsNode.file(size, ageDays, mode);

    dir('/home', 90);
    dir(home, 0);
    dir('$home/releases', 7);
    dir('$home/releases/42', 1);
    file('$home/releases/42/app.bin', 1468006, 1);
    dir('$home/releases/41', 9);
    file('$home/releases/41/app.bin', 1460000, 9);
    dir('$home/shared', 55);
    dir('$home/shared/logs', 2);
    file('$home/shared/logs/app.log', 98304, 0);
    dir('$home/app', 0);
    nodes['$home/app/current'] = MockFsNode.link('releases/42', 1);
    file('$home/app/.env', 2150, 2, mode: 0x180);
    file('$home/app/deploy.log', 86016, 0);
    file('$home/app/config.yml', 2150, 5);
    file('$home/app/backup.tar.gz', 1258291, 3);
    file('$home/app/big.iso', 4194304, 12);
    file('$home/app/README.md', 1024, 20);
    dir('/etc', 120);
    dir('/etc/ssh', 120);
    file('/etc/ssh/sshd_config', 4096, 60, mode: 0x180);
    dir('/var', 120);
    dir('/var/log', 30);
    file('/var/log/syslog', 262144, 0);
  }

  String normalize(String path) {
    var p = path;
    if (!p.startsWith('/')) p = '$home/$p';
    final parts = <String>[];
    for (final seg in p.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(seg);
      }
    }
    return '/${parts.join('/')}';
  }

  String parentOf(String path) {
    if (path == '/') return '/';
    final idx = path.lastIndexOf('/');
    return idx == 0 ? '/' : path.substring(0, idx);
  }

  String join(String dir, String name) => dir == '/' ? '/$name' : '$dir/$name';

  MockFsNode? node(String path) => nodes[normalize(path)];

  List<RemoteEntry> list(String path) {
    final p = normalize(path);
    // 权限先于存在性（真实 SFTP：/root  mode 700 不可读）。
    if (p.startsWith('/root')) throw const SftpError('EACCES');
    final n = nodes[p];
    if (n == null) throw const SftpError('ENOENT');
    if (n.kind != RemoteEntryKind.dir) throw const SftpError('ENOTDIR');
    final entries = <RemoteEntry>[];
    for (final e in nodes.entries) {
      if (e.key != '/' && parentOf(e.key) == p) {
        entries.add(_toEntry(e.key, e.value));
      }
    }
    entries.sort((a, b) {
      final dirFirst = (a.kind == RemoteEntryKind.dir ? 0 : 1)
          .compareTo(b.kind == RemoteEntryKind.dir ? 0 : 1);
      if (dirFirst != 0) return dirFirst;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  RemoteEntry stat(String path) {
    final p = normalize(path);
    final n = nodes[p];
    if (n == null) throw const SftpError('ENOENT');
    return _toEntry(p, n);
  }

  void mkdir(String path) {
    final p = normalize(path);
    if (nodes.containsKey(p)) throw const SftpError('EEXIST');
    if (!nodes.containsKey(parentOf(p))) throw const SftpError('ENOENT');
    nodes[p] = MockFsNode.dir(0);
  }

  void rename(String from, String to) {
    final f = normalize(from);
    final t = normalize(to);
    if (!nodes.containsKey(f)) throw const SftpError('ENOENT');
    if (nodes.containsKey(t)) throw const SftpError('EEXIST');
    final moved = <String, MockFsNode>{};
    for (final e in nodes.entries) {
      if (e.key == f || e.key.startsWith('$f/')) {
        moved[t + e.key.substring(f.length)] = e.value;
      }
    }
    nodes.removeWhere((k, _) => k == f || k.startsWith('$f/'));
    nodes.addAll(moved);
  }

  void remove(String path) {
    final p = normalize(path);
    final n = nodes[p];
    if (n == null) throw const SftpError('ENOENT');
    if (n.kind == RemoteEntryKind.dir) throw const SftpError('EISDIR');
    nodes.remove(p);
  }

  void removeDir(String path, {required bool recursive}) {
    final p = normalize(path);
    final n = nodes[p];
    if (n == null) throw const SftpError('ENOENT');
    final hasChildren = nodes.keys.any((k) => k.startsWith('$p/'));
    if (hasChildren && !recursive) throw const SftpError('ENOTEMPTY');
    nodes.removeWhere((k, _) => k == p || k.startsWith('$p/'));
  }

  /// 下载内容生成（确定性文本，尺寸与 stat 一致）。
  Uint8List readBytes(String path) {
    final p = normalize(path);
    final n = nodes[p];
    if (n == null) throw const SftpError('ENOENT');
    if (n.content != null) return n.content!;
    final line = utf8.encode('# mock content of $p\n');
    final out = BytesBuilder();
    while (out.length < n.size) {
      out.add(line);
    }
    return Uint8List.fromList(out.toBytes().sublist(0, n.size));
  }

  void writeRemote(String path, Uint8List bytes) {
    final p = normalize(path);
    nodes[p] = MockFsNode.file(bytes.length, 0, 0x1A4)..content = bytes;
  }

  RemoteEntry _toEntry(String path, MockFsNode n) => RemoteEntry(
    name: path.split('/').last,
    kind: n.kind,
    size: n.size,
    mtimeMs: DateTime.now()
        .subtract(Duration(days: n.ageDays))
        .millisecondsSinceEpoch,
    mode: n.mode,
    uid: 1000,
    gid: 1000,
    linkTarget: n.linkTarget,
  );
}

class MockFsNode {
  MockFsNode.dir(this.ageDays)
      : kind = RemoteEntryKind.dir,
        size = 4096,
        mode = 0x1ED,
        linkTarget = null,
        content = null;

  MockFsNode.file(this.size, this.ageDays, this.mode)
      : kind = RemoteEntryKind.file,
        linkTarget = null,
        content = null;

  MockFsNode.link(this.linkTarget, this.ageDays)
      : kind = RemoteEntryKind.link,
        size = 0,
        mode = 0x1FF,
        content = null;

  final RemoteEntryKind kind;
  final int size;
  final int mode;
  final int ageDays;
  final String? linkTarget;
  Uint8List? content;
}

class SftpError implements Exception {
  const SftpError(this.code);

  final String code;

  @override
  String toString() => 'SftpError($code)';
}

/// mock SFTP channel（独立 channel 语义由引擎实现，这里仅模拟数据面）。
class MockSftpChannel implements SftpChannelApi {
  MockSftpChannel(this._fs);

  final MockFs _fs;

  Future<T> _io<T>(T Function() fn) =>
      Future.delayed(const Duration(milliseconds: 120), fn);

  @override
  Future<String> realPath(String path) =>
      _io(() => path == '.' ? MockFs.home : _fs.normalize(path));

  @override
  Future<List<RemoteEntry>> list(String path) => _io(() => _fs.list(path));

  @override
  Future<RemoteEntry> stat(String path) => _io(() => _fs.stat(path));

  @override
  Future<void> mkdir(String path) => _io(() => _fs.mkdir(path));

  @override
  Future<void> rename(String from, String to) =>
      _io(() => _fs.rename(from, to));

  @override
  Future<void> remove(String path) => _io(() => _fs.remove(path));

  @override
  Future<void> removeDir(String path, {required bool recursive}) =>
      _io(() => _fs.removeDir(path, recursive: recursive));

  @override
  void close() {}
}