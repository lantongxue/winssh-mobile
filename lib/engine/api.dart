/// 引擎边界契约（design-v1.md §3.5，纯 Dart）。
///
/// 唯一引擎入口：Dart 引擎（dartssh2 + ftpconnect + sqlite3 + pointycastle）
/// 提供真实的 SSH / SFTP / FTP / 传输 / 数据持久化 / 备份能力。列名/枚举口径与桌面端
/// winssh-db 逐字一致（§6.2）。
library;

import 'dart:typed_data';

import '../domain/enums.dart';
import '../domain/models.dart';
import '../db/host_record.dart';
import '../db/rows.dart' as db;
import 'easytier/easytier_models.dart';
import 's3/s3_models.dart';
import 'webdav/webdav_models.dart';

export 'easytier/easytier_models.dart';
export 's3/s3_models.dart';
export 'webdav/webdav_models.dart';

// ── 数据模型 ──────────────────────────────────────────────────

/// hosts 表行镜像。App 不解析的 JSON 列经 [passthrough] 原样透传，绝不置空覆盖。
class HostRow {
  const HostRow({
    required this.id,
    this.groupId = 1,
    this.name = '',
    required this.user,
    required this.hostname,
    this.port = 22,
    this.platform = '',
    this.kind = 'ssh',
    this.authMethod = 'password',
    this.promptEveryTime = false,
    this.password = '',
    this.keyContent = '',
    this.keyPassphrase = '',
    this.tags = const [],
    this.sortOrder = 0,
    this.favorites = '',
    this.terminalScheme = '',
    this.monitorIntervalSecs = 3,
    this.statusIntervalSecs = 8,
    this.proxy = const HostProxy(),
    this.easytierSettings = const EasyTierSettings(),
    this.s3Settings = const S3Settings(),
    this.ftpSettings = const FtpSettings(),
    this.webdavSettings = const WebdavSettings(),
    this.passthrough = const {},
  });

  final String id;
  final int groupId;
  final String name;
  final String user;
  final String hostname;
  final int port;
  final String platform;

  /// ssh/sftp/ftp/s3/webdav/vnc/rdp/telnet/serial/easytier；
  /// ssh/sftp 打开终端或 SFTP，ftp 打开文件浏览器，其余只读兼容（§2.3）。
  final String kind;

  /// password/key/agent（桌面端口径，小写匹配）。
  final String authMethod;

  /// App 侧「每次询问」标记（settings app.prompt_hosts，不新增枚举值）。
  final bool promptEveryTime;
  final String password;
  final String keyContent;
  final String keyPassphrase;
  final List<String> tags;
  final int sortOrder;
  final String favorites;

  /// 终端配色方案 id（hosts.terminal_scheme，桌面端同列）：空串 = 跟随全局。
  final String terminalScheme;

  /// 监控采集节奏（hosts.monitor_interval_secs / status_interval_secs，与桌面端同列）。
  final int monitorIntervalSecs;
  final int statusIntervalSecs;

  /// 主机代理配置（hosts.proxy，支持 disabled / global / custom / easytier）。
  final HostProxy proxy;

  /// EasyTier 组网配置（hosts.easytier_settings，kind == 'easytier' 时生效）。
  final EasyTierSettings easytierSettings;

  /// S3 对象存储配置（hosts.s3_settings，kind == 's3' 时生效）。
  final S3Settings s3Settings;

  /// FTP/FTPS 连接配置（hosts.ftp_settings，kind == 'ftp' 时生效）。
  final FtpSettings ftpSettings;

  /// WebDAV 连接配置（hosts.webdav_settings，kind == 'webdav' 时生效）。
  final WebdavSettings webdavSettings;

  /// forwards/各 *_settings 等未解析列，原样保留。
  final Map<String, String> passthrough;

  bool get connectable => kind == 'ssh' || kind == 'sftp';

  bool get isEasyTier => kind == 'easytier';

  bool get isS3 => kind == 's3';

  bool get isFtp => kind == 'ftp';

  bool get isWebdav => kind == 'webdav';

  /// 当前移动端支持打开/交互的类型（SSH / SFTP / FTP / S3 / WebDAV / EasyTier）。
  bool get isSupported =>
      connectable || isEasyTier || isS3 || isFtp || isWebdav;

  String get displayName => name.isEmpty ? hostname : name;

  String get endpoint => '$user@$hostname:$port';

  MonitorIntervals get monitorIntervals => MonitorIntervals(
    monitorSecs: monitorIntervalSecs,
    statusSecs: statusIntervalSecs,
  ).clamped();

  HostRow copyWith({
    String? id,
    int? groupId,
    String? name,
    String? user,
    String? hostname,
    int? port,
    String? platform,
    String? kind,
    String? authMethod,
    bool? promptEveryTime,
    String? password,
    String? keyContent,
    String? keyPassphrase,
    List<String>? tags,
    int? sortOrder,
    String? favorites,
    String? terminalScheme,
    int? monitorIntervalSecs,
    int? statusIntervalSecs,
    HostProxy? proxy,
    EasyTierSettings? easytierSettings,
    S3Settings? s3Settings,
    FtpSettings? ftpSettings,
    WebdavSettings? webdavSettings,
    Map<String, String>? passthrough,
  }) {
    return HostRow(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      name: name ?? this.name,
      user: user ?? this.user,
      hostname: hostname ?? this.hostname,
      port: port ?? this.port,
      platform: platform ?? this.platform,
      kind: kind ?? this.kind,
      authMethod: authMethod ?? this.authMethod,
      promptEveryTime: promptEveryTime ?? this.promptEveryTime,
      password: password ?? this.password,
      keyContent: keyContent ?? this.keyContent,
      keyPassphrase: keyPassphrase ?? this.keyPassphrase,
      tags: tags ?? this.tags,
      sortOrder: sortOrder ?? this.sortOrder,
      favorites: favorites ?? this.favorites,
      terminalScheme: terminalScheme ?? this.terminalScheme,
      monitorIntervalSecs: monitorIntervalSecs ?? this.monitorIntervalSecs,
      statusIntervalSecs: statusIntervalSecs ?? this.statusIntervalSecs,
      proxy: proxy ?? this.proxy,
      easytierSettings: easytierSettings ?? this.easytierSettings,
      s3Settings: s3Settings ?? this.s3Settings,
      ftpSettings: ftpSettings ?? this.ftpSettings,
      webdavSettings: webdavSettings ?? this.webdavSettings,
      passthrough: passthrough ?? this.passthrough,
    );
  }

  // ── 与 HostRecord（domain/db 层）的桥接 ──────────────────────

  /// 转成完整类型化的 HostRecord（含 JSON 列结构化解析）。
  HostRecord toRecord() {
    return HostRecord(
      id: id,
      groupId: groupId,
      name: name,
      user: user,
      hostname: hostname,
      port: port,
      platform: platform,
      sortOrder: sortOrder,
      kind: HostKind.fromStrOrDefault(kind),
      authMethod: AuthMethod.fromStrOrDefault(authMethod),
      password: password,
      keyContent: keyContent,
      keyPassphrase: keyPassphrase,
      tags: tags,
      proxy: proxy,
      easytierSettings: easytierSettings,
      s3Settings: s3Settings,
      ftpSettings: ftpSettings,
      webdavSettings: webdavSettings,
      favorites: decodeFavorites(favorites),
      terminalScheme: terminalScheme,
      monitorIntervalSecs: monitorIntervalSecs,
      statusIntervalSecs: statusIntervalSecs,
      passthrough: passthrough,
    );
  }

  /// 从完整类型化的 HostRecord 构造（JSON 列编码回字符串列）。
  factory HostRow.fromRecord(HostRecord r) {
    return HostRow(
      id: r.id,
      groupId: r.groupId,
      name: r.name,
      user: r.user,
      hostname: r.hostname,
      port: r.port,
      platform: r.platform,
      kind: r.kind.asStr,
      authMethod: r.authMethod.asStr,
      password: r.password,
      keyContent: r.keyContent,
      keyPassphrase: r.keyPassphrase,
      tags: r.tags,
      sortOrder: r.sortOrder,
      favorites: encodeFavorites(r.favorites),
      terminalScheme: r.terminalScheme,
      monitorIntervalSecs: r.monitorIntervalSecs,
      statusIntervalSecs: r.statusIntervalSecs,
      proxy: r.proxy,
      easytierSettings: r.easytierSettings,
      s3Settings: r.s3Settings,
      ftpSettings: r.ftpSettings,
      webdavSettings: r.webdavSettings,
      passthrough: r.passthrough,
    );
  }
}

class HostGroup {
  const HostGroup({required this.id, required this.name, this.sortOrder = 0});

  final int id;
  final String name;
  final int sortOrder;

  /// 与 db 层 HostGroupRow 的桥接。
  db.HostGroupRow toRow() =>
      db.HostGroupRow(id: id, name: name, sortOrder: sortOrder);

  factory HostGroup.fromRow(db.HostGroupRow row) =>
      HostGroup(id: row.id, name: row.name, sortOrder: row.sortOrder);
}

/// credentials 保险箱条目（与 hosts 无外键，桌面端语义）。
class CredentialEntry {
  const CredentialEntry({
    required this.id,
    required this.name,
    required this.kind,
    required this.fingerprint,
    this.algorithm = '',
    this.encrypted = false,
    this.createdAt = '',
  });

  final String id;
  final String name;

  /// password / private_key / token。
  final String kind;
  final String fingerprint;
  final String algorithm;
  final bool encrypted;
  final String createdAt;

  /// 与 db 层 CredentialRow 的桥接。
  db.CredentialRow toRow() {
    final kindEnum = CredentialKind.fromStrOrDefault(kind);
    return db.CredentialRow(
      id: id,
      name: name,
      kind: kindEnum,
      algorithm: KeyAlgorithm.fromStrOrDefault(algorithm),
      fingerprint: fingerprint,
      createdAt: createdAt,
    );
  }

  factory CredentialEntry.fromRow(db.CredentialRow row) => CredentialEntry(
    id: row.id,
    name: row.name,
    kind: row.kind.asStr,
    fingerprint: row.fingerprint,
    algorithm: row.algorithm.asStr,
    encrypted: row.passphrase.isNotEmpty,
    createdAt: row.createdAt,
  );
}

class ImportedKey {
  const ImportedKey({
    required this.id,
    required this.algorithm,
    required this.fingerprint,
    required this.encrypted,
  });

  final String id;
  final String algorithm;
  final String fingerprint;
  final bool encrypted;
}

/// trusted_hosts 表（TOFU，§6.4）。
class TrustedHostEntry {
  const TrustedHostEntry({
    required this.hostname,
    required this.port,
    required this.keyType,
    required this.fingerprint,
    required this.createdAt,
    required this.lastSeen,
  });

  final String hostname;
  final int port;
  final String keyType;
  final String fingerprint;
  final String createdAt;
  final String lastSeen;

  /// 与 db 层 TrustedHostRow 的桥接。
  db.TrustedHostRow toRow() => db.TrustedHostRow(
    id: '',
    hostname: hostname,
    port: port,
    keyType: keyType,
    fingerprint: fingerprint,
    createdAt: createdAt,
    lastSeen: lastSeen,
  );

  factory TrustedHostEntry.fromRow(db.TrustedHostRow row) => TrustedHostEntry(
    hostname: row.hostname,
    port: row.port,
    keyType: row.keyType,
    fingerprint: row.fingerprint,
    createdAt: row.createdAt,
    lastSeen: row.lastSeen,
  );
}

// ── SSH 会话 ──────────────────────────────────────────────────

enum SessionState { connecting, hostkey, auth, ready, disconnected, failed }

class SessionStateChange {
  const SessionStateChange(this.state, {this.reason});

  final SessionState state;
  final String? reason;
}

enum HostKeyStatus { unknown, changed }

class HostKeyEvent {
  const HostKeyEvent({
    required this.status,
    required this.keyType,
    required this.fingerprintSha256,
  });

  final HostKeyStatus status;
  final String keyType;
  final String fingerprintSha256;
}

enum AuthMethodKind { password, publickey }

class AuthEvent {
  const AuthEvent({required this.methods, this.failure});

  final List<AuthMethodKind> methods;
  final String? failure;
}

class ConnectOptions {
  const ConnectOptions({
    required this.host,
    required this.port,
    required this.username,
    this.keepaliveSecs = 30,
    this.connectTimeoutMs = 15000,
    this.password = '',
    this.privateKeyPem = '',
    this.privateKeyPassphrase = '',
    this.socks5Proxy,
  });

  final String host;
  final int port;
  final String username;
  final int keepaliveSecs;
  final int connectTimeoutMs;

  /// 已保存凭据（随 hosts 行，§6.3）。空串 = 没有保存，认证时由 UI 现场输入。
  ///
  /// 「每次询问」的主机三项均为空。凭据随连接建立时快照，会话内不因
  /// 编辑主机而变；重连沿用最近一次成功/提交的凭据。
  final String password;
  final String privateKeyPem;
  final String privateKeyPassphrase;

  /// 可选 SOCKS5 代理（自定义代理或 EasyTier SOCKS5 入口）。null = 直连。
  final ProxyConfig? socks5Proxy;
}

class SshExecResult {
  const SshExecResult({
    required this.stdout,
    this.stderr = '',
    this.exitCode,
  });

  final String stdout;
  final String stderr;
  final int? exitCode;
}

abstract interface class SshSessionApi {
  String get id;

  Stream<HostKeyEvent> get onHostKey;
  Stream<AuthEvent> get onAuth;
  Stream<SessionStateChange> get onState;
  Stream<String> get onData;
  Stream<int?> get onExit;

  /// 主机密钥事件后调用：信任（写 trusted_hosts）或拒绝（断开）。
  Future<void> respondHostKey(bool trust);
  Future<void> authPassword(String password);
  Future<void> authKey(String privateKeyPem, {String? passphrase});

  Future<void> openShell(int cols, int rows);
  void write(String data);
  void resize(int cols, int rows);
  Future<void> reconnect();
  void disconnect();

  /// 回前台探活（§5.4）：true = 连接仍存活。
  Future<bool> probe();

  /// 在同一 SSH 连接上另开独立 exec channel 执行单次命令（不干扰 PTY shell）。
  Future<SshExecResult> exec(
    String command, {
    Duration timeout = const Duration(seconds: 15),
  });

  /// 重开页面时回放最近输出（≤256KB，§3.4）。
  Future<String> backlog();
  void dispose();
}

abstract interface class SshApi {
  Future<SshSessionApi> connect(ConnectOptions options);
}

// ── SFTP ──────────────────────────────────────────────────────

enum RemoteEntryKind { file, dir, link, other }

class RemoteEntry {
  const RemoteEntry({
    required this.name,
    required this.kind,
    required this.size,
    required this.mtimeMs,
    required this.mode,
    required this.uid,
    required this.gid,
    this.linkTarget,
  });

  final String name;
  final RemoteEntryKind kind;
  final int size;
  final int mtimeMs;
  final int mode;
  final int uid;
  final int gid;
  final String? linkTarget;
}

abstract interface class SftpChannelApi {
  Future<String> realPath(String path);
  Future<List<RemoteEntry>> list(String path);
  Future<RemoteEntry> stat(String path);
  Future<void> mkdir(String path);
  Future<void> rename(String from, String to);
  Future<void> remove(String path);
  Future<void> removeDir(String path, {required bool recursive});
  void close();
}

abstract interface class SftpApi {
  Future<SftpChannelApi> open(String sessionId);
}

/// FTP/FTPS 浏览通道。FTP 没有 SFTP 的 POSIX 属性，因此共用目录条目
/// 抽象，权限/uid/gid 对 FTP 通道统一为 0。
abstract interface class FtpChannelApi implements SftpChannelApi {
  Future<void> download(
    String remotePath,
    String localPath, {
    void Function(int done, int total)? onProgress,
  });

  Future<void> upload(
    String localPath,
    String remotePath, {
    void Function(int done, int total)? onProgress,
  });

  @override
  void close();
}

class FtpTestResult {
  const FtpTestResult({
    required this.latencyMs,
    required this.itemCount,
    required this.currentDirectory,
  });

  final int latencyMs;
  final int itemCount;
  final String currentDirectory;
}

/// FTP/FTPS 引擎。浏览会话按 sessionId 复用控制连接，传输任务会另开
/// 独立连接，避免 FTP 控制通道上的 LIST 与数据连接互相阻塞。
abstract interface class FtpApi {
  Future<FtpChannelApi> open(String sessionId, HostRow host);
  Future<FtpChannelApi> openTransfer(HostRow host);
  Future<FtpTestResult> testConnection(HostRow host);
  HostRow? hostForSession(String sessionId);
  void close(String sessionId);
}

/// FTP 引擎能力单独通过可选接口暴露，避免给已有的测试/插件引擎实现
/// 增加必填成员。
abstract interface class FtpEngineApi {
  FtpApi get ftp;
}

extension EngineFtpExtension on EngineApi {
  FtpApi get ftp => this is FtpEngineApi
      ? (this as FtpEngineApi).ftp
      : (throw const EngineUnavailableException('FTP 引擎未接入'));
}

/// SFTP 错误（code = ENOENT / EACCES / EEXIST / ENOTDIR / EISDIR / ENOTEMPTY）。
class SftpError implements Exception {
  const SftpError(this.code);

  final String code;

  @override
  String toString() => 'SftpError($code)';
}

// ── 传输引擎 ──────────────────────────────────────────────────

enum TransferDirection { up, down }

enum TransferProtocol { sftp, ftp, s3, webdav }

enum TransferState { queued, running, done, failed, cancelled }

class TransferProgress {
  const TransferProgress({
    required this.id,
    required this.direction,
    required this.sessionId,
    required this.remotePath,
    required this.localPath,
    required this.done,
    required this.total,
    required this.bytesPerSec,
    required this.state,
    this.protocol = TransferProtocol.sftp,
    this.partIndex,
    this.partTotal,
    this.error,
    this.hostLabel = '',
    this.createdAt,
  });

  final String id;
  final TransferDirection direction;
  final TransferProtocol protocol;
  final String sessionId;
  final String remotePath;
  final String localPath;
  final int done;
  final int total;
  final int bytesPerSec;
  final TransferState state;
  final int? partIndex;
  final int? partTotal;
  final String? error;

  /// 展示用主机名（UI 元数据）。
  final String hostLabel;
  final DateTime? createdAt;

  bool get isS3 => protocol == TransferProtocol.s3;

  bool get isFtp => protocol == TransferProtocol.ftp;

  bool get isWebdav => protocol == TransferProtocol.webdav;

  String get fileName {
    final parts = remotePath.split('/').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? remotePath : parts.last;
  }

  double get fraction => total == 0 ? 0 : (done / total).clamp(0, 1);

  TransferProgress copyWith({
    int? done,
    int? total,
    int? bytesPerSec,
    TransferState? state,
    int? partIndex,
    int? partTotal,
    String? error,
  }) {
    return TransferProgress(
      id: id,
      direction: direction,
      protocol: protocol,
      sessionId: sessionId,
      remotePath: remotePath,
      localPath: localPath,
      done: done ?? this.done,
      total: total ?? this.total,
      bytesPerSec: bytesPerSec ?? this.bytesPerSec,
      state: state ?? this.state,
      partIndex: partIndex ?? this.partIndex,
      partTotal: partTotal ?? this.partTotal,
      error: error ?? this.error,
      hostLabel: hostLabel,
      createdAt: createdAt,
    );
  }
}

abstract interface class TransfersApi {
  /// 下载：引擎直写本地路径，不经 UI 桥。
  Future<String> download(
    String sessionId,
    String remotePath,
    String localPath,
  );

  /// 上传两段式：分块暂存 → commit 后走独立 SFTP channel。
  Future<String> uploadStage(
    String sessionId,
    String remotePath,
    int totalSize,
  );
  Future<void> uploadChunk(String stageId, String dataBase64);
  Future<String> uploadCommit(String stageId);
  void uploadAbort(String stageId);

  /// S3 流式下载到本地路径并进入统一传输队列。
  Future<String> s3Download(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  });

  /// S3 流式上传（大文件自动 8 MiB 分片上传）并进入统一传输队列。
  Future<String> s3Upload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  );

  /// WebDAV 流式下载到本地路径并进入统一传输队列。
  Future<String> webdavDownload(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  });

  /// WebDAV 流式上传并进入统一传输队列。
  Future<String> webdavUpload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  );

  void cancel(String transferId);
  Future<String> retry(String transferId);
  Future<List<TransferProgress>> list();
  Stream<TransferProgress> get onProgress;

  /// 清空已完成/失败/取消的记录（不删文件，§5.6）。App 侧扩展。
  void clearFinished();

  /// 删除单条已结束记录（不删文件，§5.6）。App 侧扩展。
  void remove(String transferId);
}

extension TransfersFtpExtension on TransfersApi {
  /// FTP/FTPS 流式下载到本地路径并进入统一传输队列。
  Future<String> ftpDownload(
    HostRow host,
    String remotePath,
    String localPath, {
    int totalSize = 0,
  }) => this is FtpTransfersApi
      ? (this as FtpTransfersApi).ftpDownload(
          host,
          remotePath,
          localPath,
          totalSize: totalSize,
        )
      : throw const EngineUnavailableException('FTP 传输引擎未接入');

  Future<String> ftpUpload(
    HostRow host,
    String remotePath,
    int totalSize,
    Stream<Uint8List> data,
  ) => this is FtpTransfersApi
      ? (this as FtpTransfersApi).ftpUpload(host, remotePath, totalSize, data)
      : throw const EngineUnavailableException('FTP 传输引擎未接入');
}

abstract interface class FtpTransfersApi {
  Future<String> ftpDownload(
    HostRow host,
    String remotePath,
    String localPath, {
    int totalSize = 0,
  });
  Future<String> ftpUpload(
    HostRow host,
    String remotePath,
    int totalSize,
    Stream<Uint8List> data,
  );
}

// ── 备份（.wspbak，与桌面端同格式，§6.5）──────────────────────

class BackupSummary {
  const BackupSummary({
    required this.hosts,
    required this.credentials,
    required this.trustedHosts,
    required this.encrypted,
  });

  final int hosts;
  final int credentials;
  final int trustedHosts;
  final bool encrypted;
}

class BackupExport {
  const BackupExport({required this.path, required this.size});

  final String path;
  final int size;
}

abstract interface class BackupApi {
  Future<BackupExport> export({String? password});

  /// 导入预览第一步：只读容器头判断是否加密（不解密、不碰主库）。
  /// 裸 SQLite 文件返回 false（桌面端同款兼容）。
  Future<bool> isEncrypted(String path);
  Future<BackupSummary> inspect(String path, {String? password});
  Future<void> restore(String path, {String? password});
}

// ── 备份同步（WebDAV / S3 远程备份，§6.5 P1）────────────────────

/// 备份协议。落库口径 snake_case（webdav/s3），与桌面端同 JSON。
enum BackupProtocol { webdav, s3 }

/// WebDAV 配置（桌面端 WebdavConfig 字段镜像）。
class WebdavConfig {
  const WebdavConfig({
    this.endpoint = '',
    this.root = '/winssh_backups',
    this.username = '',
    this.password = '',
  });

  final String endpoint;
  final String root;
  final String username;
  final String password;

  WebdavConfig copyWith({
    String? endpoint,
    String? root,
    String? username,
    String? password,
  }) {
    return WebdavConfig(
      endpoint: endpoint ?? this.endpoint,
      root: root ?? this.root,
      username: username ?? this.username,
      password: password ?? this.password,
    );
  }
}

/// S3 兼容协议配置（桌面端 S3Config 字段镜像；出厂档 = AWS 预设）。
class S3Config {
  const S3Config({
    this.preset = 'aws',
    this.endpoint = 'https://s3.amazonaws.com',
    this.region = 'us-east-1',
    this.bucket = '',
    this.root = 'winssh_backups',
    this.accessKeyId = '',
    this.secretAccessKey = '',
    this.pathStyle = true,
  });

  /// 预设标识（aws/aliyun/tencent/qiniu/minio），落库稳定键。
  final String preset;
  final String endpoint;
  final String region;
  final String bucket;
  final String root;
  final String accessKeyId;
  final String secretAccessKey;

  /// 路径寻址（MinIO/Ceph 需要）；false = 虚拟主机风格（OSS/COS）。
  final bool pathStyle;

  S3Config copyWith({
    String? preset,
    String? endpoint,
    String? region,
    String? bucket,
    String? root,
    String? accessKeyId,
    String? secretAccessKey,
    bool? pathStyle,
  }) {
    return S3Config(
      preset: preset ?? this.preset,
      endpoint: endpoint ?? this.endpoint,
      region: region ?? this.region,
      bucket: bucket ?? this.bucket,
      root: root ?? this.root,
      accessKeyId: accessKeyId ?? this.accessKeyId,
      secretAccessKey: secretAccessKey ?? this.secretAccessKey,
      pathStyle: pathStyle ?? this.pathStyle,
    );
  }
}

/// 备份同步配置（settings 键 backup.config，与桌面端同 JSON 字段）。
class BackupConfig {
  const BackupConfig({
    this.enabled = false,
    this.protocol = BackupProtocol.webdav,
    this.intervalMins = 60,
    this.retentionCount = 10,
    this.encrypt = true,
    this.password = '',
    this.webdav = const WebdavConfig(),
    this.s3 = const S3Config(),
    this.lastBackupAt,
    this.lastBackupStatus,
  });

  /// 是否开启自动备份（App 语义：回前台/到期触发，不后台常驻）。
  final bool enabled;
  final BackupProtocol protocol;
  final int intervalMins;
  final int retentionCount;
  final bool encrypt;
  final String password;
  final WebdavConfig webdav;
  final S3Config s3;

  /// 上次成功备份时间（引擎写，YYYY-MM-DD HH:MM:SS）。
  final String? lastBackupAt;

  /// 上次备份结果状态（引擎写，「备份成功」/「失败: …」）。
  final String? lastBackupStatus;

  BackupConfig copyWith({
    bool? enabled,
    BackupProtocol? protocol,
    int? intervalMins,
    int? retentionCount,
    bool? encrypt,
    String? password,
    WebdavConfig? webdav,
    S3Config? s3,
    String? lastBackupAt,
    String? lastBackupStatus,
  }) {
    return BackupConfig(
      enabled: enabled ?? this.enabled,
      protocol: protocol ?? this.protocol,
      intervalMins: intervalMins ?? this.intervalMins,
      retentionCount: retentionCount ?? this.retentionCount,
      encrypt: encrypt ?? this.encrypt,
      password: password ?? this.password,
      webdav: webdav ?? this.webdav,
      s3: s3 ?? this.s3,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      lastBackupStatus: lastBackupStatus ?? this.lastBackupStatus,
    );
  }
}

/// S3 服务商预设（备份页五档，事实来自引擎/桌面端）。
class S3PresetInfo {
  const S3PresetInfo({
    required this.id,
    required this.name,
    required this.defaultEndpoint,
    required this.defaultRegion,
    required this.pathStyle,
  });

  final String id;
  final String name;
  final String defaultEndpoint;
  final String defaultRegion;
  final bool pathStyle;
}

/// 远端备份副本清单项（updated_at 从文件名时间戳解析）。
class BackupRemoteFile {
  const BackupRemoteFile({
    required this.name,
    required this.size,
    this.updatedAt,
  });

  final String name;
  final int size;
  final String? updatedAt;
}

abstract interface class BackupSyncApi {
  Future<BackupConfig> configGet();
  Future<void> configSet(BackupConfig config);

  /// S3 服务商预设五档（UI 下拉）。
  Future<List<S3PresetInfo>> s3Presets();

  /// 测试云端存储连通性（装落点 + 列一次目录）。
  Future<void> test(BackupConfig config);

  /// 立即备份一次，返回副本文件名（配置随之落库）。
  Future<String> backupNow(BackupConfig config);
  Future<List<BackupRemoteFile>> list(BackupConfig config);

  /// 从远端副本整库恢复（旧库保留；加密副本需口令）。
  Future<void> restore(BackupConfig config, String name, {String? password});
  Future<void> delete(BackupConfig config, String name);

  /// 回前台/到期触发：开启且间隔已满才跑，返回是否执行了备份。
  Future<bool> autoCheck();
}

// ── EasyTier 组网引擎（rust/easytier_ffi + 双端 VPN 通道）──────

abstract interface class EasyTierApi {
  /// 原生 `libeasytier_ffi` 是否已成功加载。
  bool get isNativeAvailable;

  /// 内嵌 EasyTier 版本号（如 `2.6.4`）。
  String? get nativeVersion;

  /// 将 WinSSH EasyTier HostRow 转为校验通过的 EasyTier TOML 配置。
  String buildTomlConfig(HostRow host);

  /// 启动指定 EasyTier 组网实例（按 host.easytierSettings.access 选择 SOCKS5 或 TUN）。
  Future<void> start(HostRow host);

  /// 停止指定 EasyTier 组网实例。
  Future<void> stop(String instanceId);

  /// 停止所有运行中的 EasyTier 实例。
  Future<void> stopAll();

  /// 采集运行中实例的实时状态快照（节点 IP、Peers、路由、事件日志）。
  Future<Map<String, EasyTierInstanceInfo>> collectInfos({String? instanceId});

  void dispose();
}

// ── S3 对象存储引擎（无状态 HTTP / SigV4，纯 Dart）─────────────

abstract interface class S3Api {
  /// 测试连通性：根模式验证 ListBuckets，固定桶验证桶可访问。
  Future<S3TestResult> testConnection(HostRow host);

  /// 列目录：根模式 `/` 返回全部存储桶，桶内返回直接子目录前缀与对象。
  Future<List<S3Entry>> list(HostRow host, String panelPath);

  /// 读取单个对象的完整 HEAD 元数据（大小、ETag、Content-Type、修改时间等）。
  Future<S3ObjectDetail> stat(HostRow host, String panelPath);

  /// 新建虚拟目录（写入 `key/` 零字节占位对象；根模式 `/` 只读拒绝）。
  Future<void> createDir(HostRow host, String panelPath);

  /// 重命名文件或目录前缀（服务端 CopyObject + DeleteObject；不覆盖已有目标）。
  Future<void> rename(HostRow host, String fromPanelPath, String toPanelPath);

  /// 删除文件或目录前缀（目录递归删除前缀下全部对象；不支持删除存储桶）。
  Future<void> remove(HostRow host, S3Entry entry);

  /// 生成 SigV4 预签名 GET 临时访问链接（1 秒 ~ 7 天）。
  Future<String> presignGetUrl(
    HostRow host,
    String panelPath, {
    required Duration expires,
  });
}

// ── WebDAV 文件存储引擎（基于 webdav_client_plus，纯 Dart）──────

abstract interface class WebdavApi {
  /// 测试连通性：按配置探测认证方式并列举根目录，返回耗时、认证档与条目数。
  Future<WebdavTestResult> testConnection(HostRow host);

  /// 列目录（PROPFIND Depth: 1，跳过目录自身）。
  Future<List<WebdavEntry>> list(HostRow host, String panelPath);

  /// 查询单个文件或目录的元数据（PROPFIND Depth: 0）。
  Future<WebdavEntry> stat(HostRow host, String panelPath);

  /// 判断路径是否存在（404 返回 false；其余错误照常抛出）。
  Future<bool> exists(HostRow host, String panelPath);

  /// 新建目录（MKCOL，目标已存在时拒绝覆盖）。
  Future<void> createDir(HostRow host, String panelPath);

  /// 重命名 / 移动文件或目录（MOVE，Overwrite: F，目标已存在时拒绝覆盖）。
  Future<void> rename(
    HostRow host,
    String fromPanelPath,
    String toPanelPath, {
    bool isDir = false,
  });

  /// 删除文件或目录（DELETE，按 RFC 4918 目录递归删除）。
  Future<void> remove(HostRow host, WebdavEntry entry);

  /// 读取服务器存储配额（RFC 4331，服务器不支持时返回 null）。
  Future<WebdavQuota?> readQuota(HostRow host, String panelPath);

  /// 计算条目的绝对访问 URL（用于详情页复制）。
  String absoluteUrl(HostRow host, String panelPath);
}

// ── 聚合入口 ──────────────────────────────────────────────────

abstract interface class EngineApi {
  HostsApi get hosts;
  CredentialsApi get credentials;
  TrustedHostsApi get trustedHosts;
  SettingsApi get settings;
  SshApi get ssh;
  SftpApi get sftp;
  S3Api get s3;
  WebdavApi get webdav;
  TransfersApi get transfers;
  BackupApi get backup;
  BackupSyncApi get backupSync;
  EasyTierApi get easytier;
}

abstract interface class HostsApi {
  Future<List<HostRow>> list();
  Future<HostRow> create(HostRow draft);
  Future<void> update(HostRow row);
  Future<void> remove(String id);
  Future<List<HostGroup>> groups();

  /// 新建分组，返回带 id 的完整记录（与桌面端 host_groups 同表）。
  Future<HostGroup> createGroup(String name);

  /// 重命名分组（host_groups.name UNIQUE，重名由调用方校验）。
  Future<void> renameGroup(int id, String name);

  /// 删除分组。
  ///
  /// [deleteHosts] = false（默认）：组内主机迁到第一个其他分组，只删分组；
  /// [deleteHosts] = true：直接删分组，外键 CASCADE 连带删掉组内所有主机。
  /// 若为唯一分组（无处可迁），调用方应传 [deleteHosts] = true。
  Future<void> deleteGroup(int id, {bool deleteHosts = false});
}

abstract interface class CredentialsApi {
  Future<List<CredentialEntry>> list();
  Future<ImportedKey> importKey(String name, String pem, {String? passphrase});

  /// 取 PEM 本体（主机行存内容不存引用，桌面端语义）。App 侧扩展。
  Future<String> getPem(String id);
  Future<void> rename(String id, String name);
  Future<void> remove(String id);
}

abstract interface class TrustedHostsApi {
  Future<List<TrustedHostEntry>> list();
  Future<void> remove(String hostname, int port);
}

abstract interface class SettingsApi {
  Future<String?> get(String key);
  Future<void> set(String key, String value);
}

/// 引擎通用错误（引擎文案的 Dart 落点）。
/// toString 即引擎文案，UI 兜底 toast 直接可读。
class EngineException implements Exception {
  const EngineException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 引擎未接入（占位引擎无法提供的能力，UI 明确提示而非伪造结果）。
class EngineUnavailableException implements Exception {
  const EngineUnavailableException(this.capability);

  final String capability;

  @override
  String toString() => 'EngineUnavailableException($capability)';
}

/// 唯一引擎入口持有者。main 启动时 register；测试注入隔离实例。
abstract final class Engine {
  static EngineApi? _instance;

  static void register(EngineApi api) => _instance = api;

  static EngineApi get instance {
    assert(_instance != null, 'Engine.register() must be called first');
    return _instance!;
  }
}
