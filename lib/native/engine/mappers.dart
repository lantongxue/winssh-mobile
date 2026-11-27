/// frb 生成类型 ↔ §3.5 契约类型的映射与错误口径转换。
/// 引擎包装层是唯一接触 frb 类型的地方；UI/state 只见 api.dart。
library;

import '../api.dart';
import '../frb/api/types.dart' as frb;
import '../mock/mock_sftp.dart' show SftpError;

/// 引擎通用错误（Rust EngineError::Message 的 Dart 落点）。
/// toString 即引擎文案，UI 兜底 toast 直接可读。
class NativeException implements Exception {
  const NativeException(this.message);

  final String message;

  @override
  String toString() => message;
}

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
  frb.AuthMethodKind.keyboardInteractive => AuthMethodKind.keyboardInteractive,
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
HostRow hostRowFromFrb(frb.HostRow r, {bool promptEveryTime = false}) => HostRow(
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

InteractivePrompt interactivePromptFromFrb(frb.InteractivePrompt p) =>
    InteractivePrompt(prompt: p.prompt, echo: p.echo);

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