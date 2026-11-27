import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import 'mock_files.dart';
import 'mock_files_base.dart';
import 'mock_session.dart';
import 'mock_sftp.dart';
import 'mock_store.dart';
import 'mock_transfers.dart';

/// M1 mock 引擎聚合入口。
///
/// 边界即 §3.5 契约：Rust 引擎（russh + winssh-db + .wspbak）经 frb 接入后
/// 以同接口替换本实现，UI/state 层零改动。备份能力在 mock 阶段明确不可用
/// （不伪造 .wspbak 字节格式，§6.5 硬规则）。
class MockNativeApi implements NativeApi {
  MockNativeApi({MockFileStore? fileStore})
      : fileStore = fileStore ?? createFileStore() {
    hosts = _MockHostsApi(_store);
    credentials = _MockCredentialsApi(_store);
    trustedHosts = _MockTrustedHostsApi(_store);
    settings = _MockSettingsApi();
    ssh = _MockSshApi(this);
    sftp = _MockSftpApi(this);
    transfers = MockTransfersApi(
      this.fileStore,
      (id) => _fs[id],
      (id) => _opts[id]?.host ?? '',
    );
    backup = const _UnavailableBackupApi();
    backupSync = const _UnavailableBackupSyncApi();
  }

  static Future<MockNativeApi> create({MockFileStore? fileStore}) async {
    final api = MockNativeApi(fileStore: fileStore);
    await (api.settings as _MockSettingsApi).load();
    return api;
  }

  final MockStore _store = MockStore();
  final MockFileStore fileStore;
  final Map<String, MockSshSession> _sessions = {};
  final Map<String, MockFs> _fs = {};
  final Map<String, ConnectOptions> _opts = {};

  @override
  late final HostsApi hosts;
  @override
  late final CredentialsApi credentials;
  @override
  late final TrustedHostsApi trustedHosts;
  @override
  late final SettingsApi settings;
  @override
  late final SshApi ssh;
  @override
  late final SftpApi sftp;
  @override
  late final TransfersApi transfers;
  @override
  late final BackupApi backup;
  @override
  late final BackupSyncApi backupSync;

  MockFs? fsFor(String sessionId) => _fs[sessionId];

  void registerSession(MockSshSession session, ConnectOptions opts) {
    _sessions[session.id] = session;
    _opts[session.id] = opts;
    _fs[session.id] = MockFs();
  }
}

class _MockSshApi implements SshApi {
  _MockSshApi(this._native);

  final MockNativeApi _native;

  @override
  Future<SshSessionApi> connect(ConnectOptions options) async {
    final id = _native._store.nextId('s');
    final session = MockSshSession(_native._store, options, id);
    _native.registerSession(session, options);
    return session;
  }
}

class _MockSftpApi implements SftpApi {
  _MockSftpApi(this._native);

  final MockNativeApi _native;

  @override
  Future<SftpChannelApi> open(String sessionId) async {
    final fs = _native.fsFor(sessionId);
    if (fs == null) throw StateError('unknown session: $sessionId');
    return MockSftpChannel(fs);
  }
}

class _MockHostsApi implements HostsApi {
  _MockHostsApi(this._store);

  final MockStore _store;

  @override
  Future<List<HostRow>> list() async => List.of(_store.hosts);

  @override
  Future<HostRow> create(HostRow draft) async {
    final row = draft.copyWith(
      id: draft.id.isEmpty ? _store.nextId('h') : draft.id,
    );
    _store.hosts.add(row);
    return row;
  }

  @override
  Future<void> update(HostRow row) async {
    final idx = _store.hosts.indexWhere((h) => h.id == row.id);
    if (idx < 0) throw StateError('unknown host: ${row.id}');
    _store.hosts[idx] = row;
  }

  @override
  Future<void> remove(String id) async {
    _store.hosts.removeWhere((h) => h.id == id);
  }

  @override
  Future<List<HostGroup>> groups() async => List.of(_store.groups);
}

class _MockCredentialsApi implements CredentialsApi {
  _MockCredentialsApi(this._store);

  final MockStore _store;

  @override
  Future<List<CredentialEntry>> list() async => List.of(_store.credentials);

  @override
  Future<ImportedKey> importKey(
    String name,
    String pem, {
    String? passphrase,
  }) async {
    if (!pem.contains('-----BEGIN') || !pem.contains('PRIVATE KEY-----')) {
      throw const FormatException('not a private key');
    }
    final algorithm = pem.contains('RSA')
        ? 'RSA'
        : pem.contains('EC PRIVATE')
            ? 'ECDSA'
            : 'ED25519';
    final encrypted = pem.contains('ENCRYPTED') ||
        (passphrase != null && passphrase.isNotEmpty);
    final digest = sha256.convert(utf8.encode(pem));
    final fingerprint =
        'SHA256:${base64Url.encode(digest.bytes).replaceAll('=', '')}';
    final id = _store.nextId('c');
    _store.credentials.add(
      CredentialEntry(
        id: id,
        name: name,
        kind: 'private_key',
        fingerprint: fingerprint,
        algorithm: algorithm,
        encrypted: encrypted,
        createdAt: MockStore.now(),
      ),
    );
    _store.credentialPems[id] = pem;
    return ImportedKey(
      id: id,
      algorithm: algorithm,
      fingerprint: fingerprint,
      encrypted: encrypted,
    );
  }

  @override
  Future<String> getPem(String id) async {
    final pem = _store.credentialPems[id];
    if (pem == null) throw StateError('unknown credential: $id');
    return pem;
  }

  @override
  Future<void> rename(String id, String name) async {
    final idx = _store.credentials.indexWhere((c) => c.id == id);
    if (idx < 0) throw StateError('unknown credential: $id');
    final c = _store.credentials[idx];
    _store.credentials[idx] = CredentialEntry(
      id: c.id,
      name: name,
      kind: c.kind,
      fingerprint: c.fingerprint,
      algorithm: c.algorithm,
      encrypted: c.encrypted,
      createdAt: c.createdAt,
    );
  }

  @override
  Future<void> remove(String id) async {
    _store.credentials.removeWhere((c) => c.id == id);
    _store.credentialPems.remove(id);
  }
}

class _MockTrustedHostsApi implements TrustedHostsApi {
  _MockTrustedHostsApi(this._store);

  final MockStore _store;

  @override
  Future<List<TrustedHostEntry>> list() async => List.of(_store.trusted);

  @override
  Future<void> remove(String hostname, int port) async {
    _store.trusted
        .removeWhere((t) => t.hostname == hostname && t.port == port);
  }
}

/// mock 设置：内存 + 仅持久化非秘密外观/终端偏好（KV 瞬态口径，§6.1；
/// 引擎接入后全部迁回 SQLite settings 表）。
class _MockSettingsApi implements SettingsApi {
  static const _persistedKeys = {
    'ui.theme',
    'app.terminal_font_size',
    'app.scrollback',
    'app.bell_haptics',
    'app.keepalive_secs',
  };

  final Map<String, String> _map = {};
  SharedPreferences? _prefs;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    for (final key in _persistedKeys) {
      final v = _prefs!.getString('mock.settings.$key');
      if (v != null) _map[key] = v;
    }
  }

  @override
  Future<String?> get(String key) async => _map[key];

  @override
  Future<void> set(String key, String value) async {
    _map[key] = value;
    if (_persistedKeys.contains(key)) {
      await _prefs?.setString('mock.settings.$key', value);
    }
  }
}

class _UnavailableBackupApi implements BackupApi {
  const _UnavailableBackupApi();

  @override
  Future<BackupExport> export({String? password}) async =>
      throw const NativeUnavailableException('backup');

  @override
  Future<bool> isEncrypted(String path) async =>
      throw const NativeUnavailableException('backup');

  @override
  Future<BackupSummary> inspect(String path, {String? password}) async =>
      throw const NativeUnavailableException('backup');

  @override
  Future<void> restore(String path, {String? password}) async =>
      throw const NativeUnavailableException('backup');
}

/// 远程备份同步在 mock 阶段同样明确不可用（不伪造远端行为，§6.5）。
class _UnavailableBackupSyncApi implements BackupSyncApi {
  const _UnavailableBackupSyncApi();

  @override
  Future<BackupConfig> configGet() async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<void> configSet(BackupConfig config) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<List<S3PresetInfo>> s3Presets() async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<void> test(BackupConfig config) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<String> backupNow(BackupConfig config) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<List<BackupRemoteFile>> list(BackupConfig config) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<void> restore(BackupConfig config, String name, {String? password}) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<void> delete(BackupConfig config, String name) async =>
      throw const NativeUnavailableException('backup_sync');

  @override
  Future<bool> autoCheck() async =>
      throw const NativeUnavailableException('backup_sync');
}