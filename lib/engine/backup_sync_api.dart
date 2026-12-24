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
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:webdav_client_plus/webdav_client_plus.dart';

import 'api.dart';
import '../db/database.dart';
import '../domain/s3.dart';
import '../utils/temp_dir.dart';
import 'backup_api.dart';
import 's3_store.dart';
import 'webdav_store.dart';

/// 远端文件名看着像不像本产品写上去的备份副本（与桌面端
/// `is_backup_filename` 同口径）。
///
/// 远端目录不保证只有我们在用：列清单、清理旧副本、删副本三处都先过这一关，
/// 免得动到别人的文件。带路径分隔符的一律不认：副本一律平铺在 root 下。
bool isBackupFilename(String name) {
  if (name.contains('/') || name.contains('\\')) return false;
  if (!name.startsWith('winssh_backup_')) return false;
  return name.endsWith('.wspbak') || name.endsWith('.db');
}

/// 从副本文件名解析时间戳（`YYYY-MM-DD HH:MM:SS`），解析不出返回 null。
///
/// 与桌面端 `list_backups` 同口径：展示时间取文件名里写死的备份时刻，
/// 不取服务端的 mtime（同步盘改写 mtime 的情况太多）。
String? backupTimestampOf(String name) {
  if (!isBackupFilename(name)) return null;
  var ts = name.substring('winssh_backup_'.length);
  if (ts.endsWith('.wspbak')) {
    ts = ts.substring(0, ts.length - '.wspbak'.length);
  } else if (ts.endsWith('.db')) {
    ts = ts.substring(0, ts.length - '.db'.length);
  }
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$')
      .firstMatch(ts);
  if (match == null) return null;
  int part(int group) => int.parse(match[group]!);
  final year = part(1);
  final month = part(2);
  final day = part(3);
  final hour = part(4);
  final minute = part(5);
  final second = part(6);
  // 校验月/日/时/分/秒都是真实值（20261332_250000、2 月 30 日之类不算，
  // DateTime 构造器会把这些归一化成别的时刻，必须回读比对）。
  final parsed = DateTime(year, month, day, hour, minute, second);
  if (parsed.year != year ||
      parsed.month != month ||
      parsed.day != day ||
      parsed.hour != hour ||
      parsed.minute != minute ||
      parsed.second != second) {
    return null;
  }
  return '${match[1]}-${match[2]}-${match[3]} '
      '${match[4]}:${match[5]}:${match[6]}';
}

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
    // 远程备份始终使用加密容器。旧版本可能写入 encrypt=false，保存时统一迁移。
    config = config.copyWith(encrypt: true);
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
        await _remote('连接测试失败：无法创建备份目录', store._store.ensureRoot);
      }
      await _remote('连接测试失败：无法访问或列出存储目录', store.listFiles);
    } finally {
      store.close();
    }
  }

  // ── 立即备份 ─────────────────────────────────────────────

  @override
  Future<String> backupNow(BackupConfig config) async {
    if (!config.encrypt || config.password.trim().isEmpty) {
      throw const EngineException('备份必须设置加密密码');
    }
    final tempDir = (await _tempDir()).path;

    // 1. 导出 .wspbak 到临时文件
    final backupApi = DartBackupApi(_dbService, _dbPath, tempDir: tempDir);
    final export = await backupApi.export(
      password: config.encrypt ? config.password : null,
    );

    // 2. 读取导出的 .wspbak 字节
    final Uint8List payload;
    try {
      payload = Uint8List.fromList(await File(export.path).readAsBytes());
    } on FileSystemException catch (e) {
      throw EngineException('读取备份文件失败: ${e.message}');
    }

    // 3. 生成副本文件名
    final fileName = _backupFileName();

    // 4. 上传到远端
    final store = _openStore(config);
    try {
      if (store is _WebdavBackupStore) {
        await _remote('无法创建云端备份目录', store._store.ensureRoot);
      }
      await _remote('上传备份文件到云端存储失败', () => store.writeFile(fileName, payload));

      // 5. 保留策略清理（只删超过 retentionCount 的最老副本）。
      //    与桌面端一致：上传已经成功，清理失败不把这次备份判成失败。
      try {
        await _pruneOldBackups(store, config.retentionCount);
      } catch (_) {}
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
      final files = await _remote('获取远端备份列表失败', store.listFiles);
      final backups =
          files
              .where((f) => isBackupFilename(f.name))
              .map(
                (f) => BackupRemoteFile(
                  name: f.name,
                  size: f.size,
                  // 时间取文件名里的备份时刻（桌面端同口径）；解析不出才退服务端时间。
                  updatedAt: backupTimestampOf(f.name) ?? f.updatedAt,
                ),
              )
              .toList()
            // 文件名含时间戳：降序 = 最新在前（桌面端同口径）。
            ..sort((a, b) => b.name.compareTo(a.name));
      return backups;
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
    final tempDir = (await _tempDir()).path;
    // 临时文件名自己生成，不拿远端文件名拼本地路径：远端名可能带 `../`
    // 或撞上导出中的同名临时文件。
    final tmpPath =
        '$tempDir/winssh_restore_'
        '${DateTime.now().microsecondsSinceEpoch}.wspbak';

    try {
      // 1. 下载远端副本
      final payload = await _remote('下载远端备份文件失败', () => store.readFile(name));

      // 2. 写临时文件
      try {
        await File(tmpPath).writeAsBytes(payload, flush: true);
      } on FileSystemException catch (e) {
        throw EngineException('写入临时备份文件失败: ${e.message}');
      }

      // 3. 复用 BackupApi 恢复（解密、校验、换库都由它负责）
      final backupApi = DartBackupApi(_dbService, _dbPath, tempDir: tempDir);
      await backupApi.restore(tmpPath, password: password);
    } finally {
      // 4. 清理临时文件（失败也删，不留残包）
      try {
        final tmp = File(tmpPath);
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      store.close();
    }
  }

  // ── 删除远端副本 ─────────────────────────────────────────

  @override
  Future<void> delete(BackupConfig config, String name) async {
    // 与桌面端同：只删认得出的备份副本，避免把任意路径递进来误删别的东西。
    if (!isBackupFilename(name)) {
      throw EngineException('拒绝删除非备份文件：$name');
    }
    final store = _openStore(config);
    try {
      await _remote('删除远端备份文件失败', () => store.deleteFile(name));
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
      // 失败状态写进配置（不打断 UI）。last_backup_at 保持上次成功时刻
      // （桌面端同语义）：失败若把它顶成「现在」，下次重试要再等满一个间隔。
      final updated = config.copyWith(lastBackupStatus: '失败: $e');
      await configSet(updated);
      return false;
    }
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 已存在的临时目录（测试可注入；macOS 沙盒下 path_provider 给的
  /// `Caches/<bundle>` 首次运行不存在，由 `appTempDir` 兜底建出来）。
  Future<Directory> _tempDir() => appTempDir(override: _tempDirOverride);

  /// 远端动作的错误统一成 [EngineException]：UI 的密码重试/内联提示只认
  /// 引擎文案，原始 `WebdavException` / `DioException` / `S3Exception` 漏出去
  /// 会落进兜底的「备份同步操作失败」，用户看不到真正原因。
  Future<T> _remote<T>(String context, Future<T> Function() action) async {
    try {
      return await action();
    } on EngineException {
      rethrow;
    } on WebdavException catch (e) {
      final status = e.statusCode == null ? '' : ' (HTTP ${e.statusCode})';
      throw EngineException('$context$status: ${e.message}');
    } on DioException catch (e) {
      // 网络层错误翻成人话：Dio 原文是一长串英文解释，不适合直接 toast。
      final message = switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.transformTimeout => '请求超时',
        DioExceptionType.connectionError => '无法连接服务器',
        DioExceptionType.badCertificate => '服务器证书校验失败',
        DioExceptionType.cancel => '请求已取消',
        _ =>
          (e.message?.trim().isNotEmpty ?? false)
              ? e.message!.trim()
              : e.type.name,
      };
      throw EngineException('$context: $message');
    } on S3Exception catch (e) {
      final status = e.statusCode == 0 ? '' : ' (HTTP ${e.statusCode})';
      throw EngineException('$context$status: ${e.message}');
    } on Exception catch (e) {
      throw EngineException('$context: $e');
    }
  }

  /// 根据配置装出备份落点（统一接口）。
  _BackupStore _openStore(BackupConfig config) {
    switch (config.protocol) {
      case BackupProtocol.webdav:
        final endpoint = config.webdav.endpoint.trim();
        if (endpoint.isEmpty) {
          throw const EngineException('WebDAV 服务器地址不能为空');
        }
        try {
          return _WebdavBackupStore(
            WebdavStore(
              endpoint: endpoint,
              root: config.webdav.root.trim(),
              username: config.webdav.username.trim(),
              password: config.webdav.password.trim(),
            ),
          );
        } on EngineException {
          rethrow;
        } on Exception catch (e) {
          throw EngineException('构建 WebDAV 客户端失败: $e');
        }
      case BackupProtocol.s3:
        final bucket = config.s3.bucket.trim();
        if (bucket.isEmpty) {
          throw const EngineException('S3 存储桶名称 (Bucket) 不能为空');
        }
        try {
          final endpoint = config.s3.endpoint.trim().isEmpty
              ? 'https://s3.amazonaws.com'
              : config.s3.endpoint.trim();
          return _S3BackupStore(
            S3Store(
              endpoint: endpoint,
              region: resolveS3Region(config.s3.region, endpoint),
              bucket: bucket,
              root: config.s3.root.trim().trimAll('/'),
              accessKeyId: config.s3.accessKeyId.trim(),
              secretAccessKey: config.s3.secretAccessKey.trim(),
              pathStyle: config.s3.pathStyle,
            ),
          );
        } on EngineException {
          rethrow;
        } on Exception catch (e) {
          throw EngineException('构建 S3 存储客户端失败: $e');
        }
    }
  }

  /// 保留策略清理：只保留最新的 [keepCount] 份，删掉更老的。
  Future<void> _pruneOldBackups(_BackupStore store, int keepCount) async {
    if (keepCount <= 0) return;

    final files = await _remote('获取远端备份列表失败', store.listFiles);

    // 只动认得出的备份副本（桌面端同口径），按文件名降序
    // （文件名含时间戳，降序 = 最新在前）
    final backups = files.where((f) => isBackupFilename(f.name)).toList()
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
      // 兼容旧配置，但远程备份现在始终强制加密。
      encrypt: true,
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
