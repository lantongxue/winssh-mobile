/// `BackupSyncApi` 的 Dart 实现：WebDAV / S3 远程备份同步（design §6.5 P1）。
///
/// 与桌面端 `backup` 模块的远程同步同语义：
/// - 配置读写：settings 键 `backup.config`，JSON 口径与桌面端一致。
/// - 测试连通性：装落点 + 列一次目录。
/// - 立即备份：导出 .wspbak → 上传 → 保留策略清理 → 配置落库。
/// - 列出 / 恢复 / 删除远端副本。
/// - 回前台/到期触发：开启且间隔已满才跑。
///
/// 不复用 Rust 代码；WebDAV 走 `webdav_store.dart`，S3 走 `s3_store.dart`。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'api.dart';
import '../db/database.dart';
import '../db/wspbak.dart';
import 'backup_api.dart';
import 's3_store.dart';
import 'webdav_store.dart';

class DartBackupSyncApi implements BackupSyncApi {
  DartBackupSyncApi(this._dbService, this._dbPath, {String? tempDir})
    : _tempDirOverride = tempDir;

  final DatabaseService _dbService;
  final String _dbPath;
  final String? _tempDirOverride;

  // ── 配置读写 ─────────────────────────────────────────────

  @override
  Future<BackupConfig> configGet() async {
    final row = _dbService.db.select(
      'SELECT value FROM settings WHERE key = ?',
      ['backup.config'],
    );
    if (row.isEmpty) return const BackupConfig();
    try {
      return _parseConfig(row.first['value'] as String);
    } catch (_) {
      return const BackupConfig();
    }
  }

  @override
  Future<void> configSet(BackupConfig config) async {
    _dbService.db.execute(
      'INSERT INTO settings (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      ['backup.config', _serializeConfig(config)],
    );
  }

  // ── S3 预设 ──────────────────────────────────────────────

  @override
  Future<List<S3PresetInfo>> s3Presets() async {
    return S3Preset.all
        .map(
          (p) => S3PresetInfo(
            id: p.id,
            name: p.name,
            defaultEndpoint: p.defaultEndpoint,
            defaultRegion: p.defaultRegion,
            pathStyle: p.pathStyle,
          ),
        )
        .toList();
  }

  // ── 连通性测试 ───────────────────────────────────────────

  @override
  Future<void> test(BackupConfig config) async {
    final store = _openStore(config);
    try {
      // WebDAV 需要先确保目录存在；S3 的 list 即可验证连通性
      if (store is _WebdavBackupStore) {
        await store._store.ensureRoot();
      }
      await store.listFiles();
    } finally {
      store.close();
    }
  }

  // ── 立即备份 ─────────────────────────────────────────────

  @override
  Future<String> backupNow(BackupConfig config) async {
    final tempDir = _tempDirOverride ?? (await getTemporaryDirectory()).path;

    // 1. 导出 .wspbak 到临时文件
    final backupApi = DartBackupApi(_dbService, _dbPath, tempDir: tempDir);
    final export = await backupApi.export(
      password: config.encrypt ? config.password : null,
    );

    // 2. 读取导出的 .wspbak 字节
    final payload = Uint8List.fromList(await File(export.path).readAsBytes());

    // 3. 生成副本文件名
    final fileName = _backupFileName();

    // 4. 上传到远端
    final store = _openStore(config);
    try {
      if (store is _WebdavBackupStore) {
        await store._store.ensureRoot();
      }
      await store.writeFile(fileName, payload);

      // 5. 保留策略清理（只删超过 retentionCount 的最老副本）
      await _pruneOldBackups(store, config.retentionCount);
    } finally {
      store.close();
    }

    // 6. 清理临时文件
    try {
      await File(export.path).delete();
    } catch (_) {}

    // 7. 更新配置中的 lastBackupAt / lastBackupStatus
    final updated = config.copyWith(
      lastBackupAt: _nowTimestamp(),
      lastBackupStatus: '备份成功',
    );
    await configSet(updated);

    return fileName;
  }

  // ── 列出远端副本 ─────────────────────────────────────────

  @override
  Future<List<BackupRemoteFile>> list(BackupConfig config) async {
    final store = _openStore(config);
    try {
      final files = await store.listFiles();
      return files
          .where((f) => f.name.endsWith('.wspbak'))
          .map(
            (f) => BackupRemoteFile(
              name: f.name,
              size: f.size,
              updatedAt: f.updatedAt,
            ),
          )
          .toList();
    } finally {
      store.close();
    }
  }

  // ── 从远端恢复 ───────────────────────────────────────────

  @override
  Future<void> restore(
    BackupConfig config,
    String name, {
    String? password,
  }) async {
    final store = _openStore(config);
    final tempDir = _tempDirOverride ?? (await getTemporaryDirectory()).path;

    try {
      // 1. 下载远端副本
      final payload = await store.readFile(name);

      // 2. 写临时文件
      final tmpPath = '$tempDir/$name';
      await File(tmpPath).writeAsBytes(payload);

      // 3. 复用 BackupApi 恢复
      final backupApi = DartBackupApi(_dbService, _dbPath, tempDir: tempDir);
      await backupApi.restore(tmpPath, password: password);

      // 4. 清理临时文件
      try {
        await File(tmpPath).delete();
      } catch (_) {}
    } finally {
      store.close();
    }
  }

  // ── 删除远端副本 ─────────────────────────────────────────

  @override
  Future<void> delete(BackupConfig config, String name) async {
    final store = _openStore(config);
    try {
      await store.deleteFile(name);
    } finally {
      store.close();
    }
  }

  // ── 自动检查 ─────────────────────────────────────────────

  @override
  Future<bool> autoCheck() async {
    final config = await configGet();
    if (!config.enabled) return false;

    // 检查间隔是否已满
    if (config.lastBackupAt != null) {
      final last = _parseTimestamp(config.lastBackupAt!);
      if (last != null) {
        final elapsed = DateTime.now().difference(last).inMinutes;
        if (elapsed < config.intervalMins) return false;
      }
    }

    try {
      await backupNow(config);
      return true;
    } on Exception catch (e) {
      // 失败状态写进配置（不打断 UI）
      final updated = config.copyWith(
        lastBackupAt: _nowTimestamp(),
        lastBackupStatus: '失败: $e',
      );
      await configSet(updated);
      return false;
    }
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 根据配置装出备份落点（统一接口）。
  _BackupStore _openStore(BackupConfig config) {
    switch (config.protocol) {
      case BackupProtocol.webdav:
        final endpoint = config.webdav.endpoint.trim();
        if (endpoint.isEmpty) {
          throw const EngineException('WebDAV 服务器地址不能为空');
        }
        return _WebdavBackupStore(
          WebdavStore(
            endpoint: endpoint,
            root: config.webdav.root.trim(),
            username: config.webdav.username.trim(),
            password: config.webdav.password.trim(),
          ),
        );
      case BackupProtocol.s3:
        final bucket = config.s3.bucket.trim();
        if (bucket.isEmpty) {
          throw const EngineException('S3 存储桶名称 (Bucket) 不能为空');
        }
        return _S3BackupStore(
          S3Store(
            endpoint: config.s3.endpoint.trim().isEmpty
                ? 'https://s3.amazonaws.com'
                : config.s3.endpoint.trim(),
            region: config.s3.region.trim().isEmpty
                ? 'us-east-1'
                : config.s3.region.trim(),
            bucket: bucket,
            root: config.s3.root.trim().trimAll('/'),
            accessKeyId: config.s3.accessKeyId.trim(),
            secretAccessKey: config.s3.secretAccessKey.trim(),
            pathStyle: config.s3.pathStyle,
          ),
        );
    }
  }

  /// 保留策略清理：只保留最新的 [keepCount] 份，删掉更老的。
  Future<void> _pruneOldBackups(_BackupStore store, int keepCount) async {
    if (keepCount <= 0) return;

    final files = await store.listFiles();

    // 只看 .wspbak 文件，按文件名降序（文件名含时间戳，降序 = 最新在前）
    final backups = files.where((f) => f.name.endsWith('.wspbak')).toList()
      ..sort((a, b) => b.name.compareTo(a.name));

    if (backups.length <= keepCount) return;

    // 删除超出保留数量的最老副本
    for (final f in backups.skip(keepCount)) {
      try {
        await store.deleteFile(f.name);
      } catch (_) {
        // 删除失败不影响主流程
      }
    }
  }

  /// 副本文件名：`winssh_backup_YYYYMMDD_HHMMSS.wspbak`。
  String _backupFileName() {
    final now = DateTime.now();
    final ts =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}'
        '_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    return 'winssh_backup_$ts.wspbak';
  }

  /// 当前时间戳（YYYY-MM-DD HH:MM:SS，与桌面端一致）。
  String _nowTimestamp() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
  }

  /// 解析时间戳（`YYYY-MM-DD HH:MM:SS`）。
  DateTime? _parseTimestamp(String s) {
    try {
      return DateTime.parse(s.replaceAll(' ', 'T'));
    } catch (_) {
      return null;
    }
  }

  // ── JSON 序列化（与桌面端同字段口径，snake_case）────────

  String _serializeConfig(BackupConfig config) {
    final map = <String, dynamic>{
      'enabled': config.enabled,
      'protocol': config.protocol == BackupProtocol.webdav ? 'webdav' : 's3',
      'interval_mins': config.intervalMins,
      'retention_count': config.retentionCount,
      'encrypt': config.encrypt,
      'password': config.password,
      'webdav': {
        'endpoint': config.webdav.endpoint,
        'root': config.webdav.root,
        'username': config.webdav.username,
        'password': config.webdav.password,
      },
      's3': {
        'preset': config.s3.preset,
        'endpoint': config.s3.endpoint,
        'region': config.s3.region,
        'bucket': config.s3.bucket,
        'root': config.s3.root,
        'access_key_id': config.s3.accessKeyId,
        'secret_access_key': config.s3.secretAccessKey,
        'path_style': config.s3.pathStyle,
      },
      if (config.lastBackupAt != null) 'last_backup_at': config.lastBackupAt,
      if (config.lastBackupStatus != null)
        'last_backup_status': config.lastBackupStatus,
    };
    return jsonEncode(map);
  }

  BackupConfig _parseConfig(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final protocol = (map['protocol'] as String?) == 's3'
        ? BackupProtocol.s3
        : BackupProtocol.webdav;

    final webdavMap = (map['webdav'] as Map<String, dynamic>?) ?? {};
    final s3Map = (map['s3'] as Map<String, dynamic>?) ?? {};

    return BackupConfig(
      enabled: (map['enabled'] as bool?) ?? false,
      protocol: protocol,
      intervalMins: (map['interval_mins'] as num?)?.toInt() ?? 60,
      retentionCount: (map['retention_count'] as num?)?.toInt() ?? 10,
      encrypt: (map['encrypt'] as bool?) ?? false,
      password: (map['password'] as String?) ?? '',
      webdav: WebdavConfig(
        endpoint: (webdavMap['endpoint'] as String?) ?? '',
        root: (webdavMap['root'] as String?) ?? '/winssh_backups',
        username: (webdavMap['username'] as String?) ?? '',
        password: (webdavMap['password'] as String?) ?? '',
      ),
      s3: S3Config(
        preset: (s3Map['preset'] as String?) ?? 'aws',
        endpoint: (s3Map['endpoint'] as String?) ?? 'https://s3.amazonaws.com',
        region: (s3Map['region'] as String?) ?? 'us-east-1',
        bucket: (s3Map['bucket'] as String?) ?? '',
        root: (s3Map['root'] as String?) ?? 'winssh_backups',
        accessKeyId: (s3Map['access_key_id'] as String?) ?? '',
        secretAccessKey: (s3Map['secret_access_key'] as String?) ?? '',
        pathStyle: (s3Map['path_style'] as bool?) ?? true,
      ),
      lastBackupAt: map['last_backup_at'] as String?,
      lastBackupStatus: map['last_backup_status'] as String?,
    );
  }
}

/// 备份落点统一接口（WebDAV 或 S3）。
///
/// 用 sealed class 让 switch exhaustive。
sealed class _BackupStore {
  Future<List<_RemoteFile>> listFiles();
  Future<void> writeFile(String name, Uint8List payload);
  Future<Uint8List> readFile(String name);
  Future<void> deleteFile(String name);
  void close();
}

class _WebdavBackupStore extends _BackupStore {
  _WebdavBackupStore(this._store);
  final WebdavStore _store;

  @override
  Future<List<_RemoteFile>> listFiles() async {
    final files = await _store.list();
    return files
        .map(
          (f) =>
              _RemoteFile(name: f.name, size: f.size, updatedAt: f.updatedAt),
        )
        .toList();
  }

  @override
  Future<void> writeFile(String name, Uint8List payload) =>
      _store.write(name, payload);

  @override
  Future<Uint8List> readFile(String name) => _store.read(name);

  @override
  Future<void> deleteFile(String name) => _store.delete(name);

  @override
  void close() => _store.close();
}

class _S3BackupStore extends _BackupStore {
  _S3BackupStore(this._store);
  final S3Store _store;

  @override
  Future<List<_RemoteFile>> listFiles() async {
    final files = await _store.list();
    return files
        .map(
          (f) =>
              _RemoteFile(name: f.name, size: f.size, updatedAt: f.updatedAt),
        )
        .toList();
  }

  @override
  Future<void> writeFile(String name, Uint8List payload) =>
      _store.write(name, payload);

  @override
  Future<Uint8List> readFile(String name) => _store.read(name);

  @override
  Future<void> deleteFile(String name) => _store.delete(name);

  @override
  void close() => _store.close();
}

/// 远端文件元数据（统一 WebDAV / S3）。
class _RemoteFile {
  const _RemoteFile({required this.name, required this.size, this.updatedAt});
  final String name;
  final int size;
  final String? updatedAt;
}

/// String 扩展：去掉首尾指定字符。
extension _StringTrimAll on String {
  String trimAll(String char) {
    var s = this;
    while (s.startsWith(char)) s = s.substring(1);
    while (s.endsWith(char)) s = s.substring(0, s.length - 1);
    return s;
  }
}
