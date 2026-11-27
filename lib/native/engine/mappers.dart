/// frb 生成类型 ↔ §3.5 契约类型的映射与错误口径转换。
/// 引擎包装层是唯一接触 frb 类型的地方；UI/state 只见 api.dart。
library;

import '../api.dart';
import '../frb/api/types.dart' as frb;
import '../frb/engine/backup_config.dart' as frb_cfg;
import '../mock/mock_sftp.dart' show SftpError;

/// frb EngineError → 契约异常口径：
/// Sftp → SftpError（与 mock 同类，sftp_controller 按 code 走文案）；
/// Unavailable → NativeUnavailableException；Message → NativeException。
Future<T> guard<T>(Future<T> Function() run) async {
  try {
    return await run();
  } on frb.EngineError catch (e) {
    switch (e) {
      case frb.EngineError_Sftp(:final code):
        throw SftpError(code);
      case frb.EngineError_Unavailable(:final capability):
        throw NativeUnavailableException(capability);
      case frb.EngineError_Message(:final message):
        throw NativeException(message);
    }
  }
}

// ── 枚举（显式映射，契约漂移时编译期报错）─────────────────────

SessionState sessionState(frb.SessionStateKind k) => switch (k) {
  frb.SessionStateKind.connecting => SessionState.connecting,
  frb.SessionStateKind.hostkey => SessionState.hostkey,
  frb.SessionStateKind.auth => SessionState.auth,
  frb.SessionStateKind.ready => SessionState.ready,
  frb.SessionStateKind.disconnected => SessionState.disconnected,
  frb.SessionStateKind.failed => SessionState.failed,
};

HostKeyStatus hostKeyStatus(frb.HostKeyStatusKind k) => switch (k) {
  frb.HostKeyStatusKind.unknown => HostKeyStatus.unknown,
  frb.HostKeyStatusKind.changed => HostKeyStatus.changed,
};

AuthMethodKind authMethodKind(frb.AuthMethodKind k) => switch (k) {
  frb.AuthMethodKind.password => AuthMethodKind.password,
  frb.AuthMethodKind.publickey => AuthMethodKind.publickey,
};

RemoteEntryKind remoteEntryKind(frb.RemoteEntryKind k) => switch (k) {
  frb.RemoteEntryKind.file => RemoteEntryKind.file,
  frb.RemoteEntryKind.dir => RemoteEntryKind.dir,
  frb.RemoteEntryKind.link => RemoteEntryKind.link,
  frb.RemoteEntryKind.other => RemoteEntryKind.other,
};

TransferDirection transferDirection(frb.TransferDirection d) => switch (d) {
  frb.TransferDirection.up => TransferDirection.up,
  frb.TransferDirection.down => TransferDirection.down,
};

TransferState transferState(frb.TransferState s) => switch (s) {
  frb.TransferState.queued => TransferState.queued,
  frb.TransferState.running => TransferState.running,
  frb.TransferState.done => TransferState.done,
  frb.TransferState.failed => TransferState.failed,
  frb.TransferState.cancelled => TransferState.cancelled,
};

// ── 数据模型 ──────────────────────────────────────────────────

/// promptEveryTime 不在库列中（settings app.prompt_hosts 叠加，§6.2），
/// 读出一律 false，由 hosts_controller 覆盖；create 回传保留调用方意图。
HostRow hostRowFromFrb(frb.HostRow r, {bool promptEveryTime = false}) =>
    HostRow(
      id: r.id,
      groupId: r.groupId,
      name: r.name,
      user: r.user,
      hostname: r.hostname,
      port: r.port,
      platform: r.platform,
      kind: r.kind,
      authMethod: r.authMethod,
      promptEveryTime: promptEveryTime,
      password: r.password,
      keyContent: r.keyContent,
      keyPassphrase: r.keyPassphrase,
      tags: r.tags,
      sortOrder: r.sortOrder,
      favorites: r.favorites,
      passthrough: r.passthrough,
    );

frb.HostRow hostRowToFrb(HostRow r) => frb.HostRow(
  id: r.id,
  groupId: r.groupId,
  name: r.name,
  user: r.user,
  hostname: r.hostname,
  port: r.port,
  platform: r.platform,
  kind: r.kind,
  authMethod: r.authMethod,
  password: r.password,
  keyContent: r.keyContent,
  keyPassphrase: r.keyPassphrase,
  tags: r.tags,
  sortOrder: r.sortOrder,
  favorites: r.favorites,
  passthrough: r.passthrough,
);

HostGroup hostGroupFromFrb(frb.HostGroup g) =>
    HostGroup(id: g.id, name: g.name, sortOrder: g.sortOrder);

CredentialEntry credentialFromFrb(frb.CredentialEntry c) => CredentialEntry(
  id: c.id,
  name: c.name,
  kind: c.kind,
  fingerprint: c.fingerprint,
  algorithm: c.algorithm,
  encrypted: c.encrypted,
  createdAt: c.createdAt,
);

ImportedKey importedKeyFromFrb(frb.ImportedKey k) => ImportedKey(
  id: k.id,
  algorithm: k.algorithm,
  fingerprint: k.fingerprint,
  encrypted: k.encrypted,
);

TrustedHostEntry trustedHostFromFrb(frb.TrustedHostEntry t) => TrustedHostEntry(
  hostname: t.hostname,
  port: t.port,
  keyType: t.keyType,
  fingerprint: t.fingerprint,
  createdAt: t.createdAt,
  lastSeen: t.lastSeen,
);

frb.ConnectOptions connectOptionsToFrb(ConnectOptions o) => frb.ConnectOptions(
  host: o.host,
  port: o.port,
  username: o.username,
  keepaliveSecs: o.keepaliveSecs,
  connectTimeoutMs: o.connectTimeoutMs,
);

RemoteEntry remoteEntryFromFrb(frb.RemoteEntry e) => RemoteEntry(
  name: e.name,
  kind: remoteEntryKind(e.kind),
  size: e.size,
  mtimeMs: e.mtimeMs,
  mode: e.mode,
  uid: e.uid,
  gid: e.gid,
  linkTarget: e.linkTarget,
);

TransferProgress transferFromFrb(frb.TransferProgress p) => TransferProgress(
  id: p.id,
  direction: transferDirection(p.direction),
  sessionId: p.sessionId,
  remotePath: p.remotePath,
  localPath: p.localPath,
  done: p.done,
  total: p.total,
  bytesPerSec: p.bytesPerSec,
  state: transferState(p.state),
  error: p.error,
  hostLabel: p.hostLabel,
  createdAt: DateTime.fromMillisecondsSinceEpoch(p.createdAtMs),
);

BackupSummary backupSummaryFromFrb(frb.BackupSummary s) => BackupSummary(
  hosts: s.hosts,
  credentials: s.credentials,
  trustedHosts: s.trustedHosts,
  encrypted: s.encrypted,
);

BackupExport backupExportFromFrb(frb.BackupExport e) =>
    BackupExport(path: e.path, size: e.size);

// ── 备份同步（§6.5 P1，字段与桌面端同 JSON）────────────────────

BackupProtocol backupProtocolFromFrb(frb_cfg.BackupProtocol p) => switch (p) {
  frb_cfg.BackupProtocol.webdav => BackupProtocol.webdav,
  frb_cfg.BackupProtocol.s3 => BackupProtocol.s3,
};

frb_cfg.BackupProtocol backupProtocolToFrb(BackupProtocol p) => switch (p) {
  BackupProtocol.webdav => frb_cfg.BackupProtocol.webdav,
  BackupProtocol.s3 => frb_cfg.BackupProtocol.s3,
};

WebdavConfig webdavConfigFromFrb(frb_cfg.WebdavConfig c) => WebdavConfig(
  endpoint: c.endpoint,
  root: c.root,
  username: c.username,
  password: c.password,
);

frb_cfg.WebdavConfig webdavConfigToFrb(WebdavConfig c) => frb_cfg.WebdavConfig(
  endpoint: c.endpoint,
  root: c.root,
  username: c.username,
  password: c.password,
);

S3Config s3ConfigFromFrb(frb_cfg.S3Config c) => S3Config(
  preset: c.preset,
  endpoint: c.endpoint,
  region: c.region,
  bucket: c.bucket,
  root: c.root,
  accessKeyId: c.accessKeyId,
  secretAccessKey: c.secretAccessKey,
  pathStyle: c.pathStyle,
);

frb_cfg.S3Config s3ConfigToFrb(S3Config c) => frb_cfg.S3Config(
  preset: c.preset,
  endpoint: c.endpoint,
  region: c.region,
  bucket: c.bucket,
  root: c.root,
  accessKeyId: c.accessKeyId,
  secretAccessKey: c.secretAccessKey,
  pathStyle: c.pathStyle,
);

BackupConfig backupConfigFromFrb(frb_cfg.BackupConfig c) => BackupConfig(
  enabled: c.enabled,
  protocol: backupProtocolFromFrb(c.protocol),
  intervalMins: c.intervalMins,
  retentionCount: c.retentionCount,
  encrypt: c.encrypt,
  password: c.password,
  webdav: webdavConfigFromFrb(c.webdav),
  s3: s3ConfigFromFrb(c.s3),
  lastBackupAt: c.lastBackupAt,
  lastBackupStatus: c.lastBackupStatus,
);

frb_cfg.BackupConfig backupConfigToFrb(BackupConfig c) => frb_cfg.BackupConfig(
  enabled: c.enabled,
  protocol: backupProtocolToFrb(c.protocol),
  intervalMins: c.intervalMins,
  retentionCount: c.retentionCount,
  encrypt: c.encrypt,
  password: c.password,
  webdav: webdavConfigToFrb(c.webdav),
  s3: s3ConfigToFrb(c.s3),
  lastBackupAt: c.lastBackupAt,
  lastBackupStatus: c.lastBackupStatus,
);

S3PresetInfo s3PresetFromFrb(frb.S3PresetInfo p) => S3PresetInfo(
  id: p.id,
  name: p.name,
  defaultEndpoint: p.defaultEndpoint,
  defaultRegion: p.defaultRegion,
  pathStyle: p.pathStyle,
);

BackupRemoteFile backupRemoteFileFromFrb(frb.BackupRemoteFile f) =>
    BackupRemoteFile(name: f.name, size: f.size, updatedAt: f.updatedAt);
