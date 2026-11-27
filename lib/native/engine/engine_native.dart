/// 真实引擎聚合入口（§3.5）：RustLib 初始化 + initEngine(dataDir)。
/// dataDir 即 App 私有文档目录（与 IoFileStore 的 downloads 同根，§6.1）。
library;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../api.dart';
import '../frb/api/init.dart' as frb_init;
import '../frb/frb_generated.dart';
import 'engine_backup.dart';
import 'engine_backup_sync.dart';
import 'engine_sftp.dart';
import 'engine_ssh.dart';
import 'engine_store.dart';
import 'engine_transfers.dart';

class EngineNativeApi implements NativeApi {
  EngineNativeApi._();

  /// [externalLibrary] 供测试注入宿主 debug dylib；App 内走默认加载器。
  static Future<EngineNativeApi> create({
    required String dataDir,
    ExternalLibrary? externalLibrary,
  }) async {
    await RustLib.init(externalLibrary: externalLibrary);
    await frb_init.initEngine(dataDir: dataDir);
    return EngineNativeApi._();
  }

  final _hosts = EngineHostsApi();
  final _credentials = EngineCredentialsApi();
  final _trustedHosts = EngineTrustedHostsApi();
  final _settings = EngineSettingsApi();
  final _ssh = EngineSshApi();
  final _sftp = EngineSftpApi();
  final _transfers = EngineTransfersApi();
  final _backup = EngineBackupApi();
  final _backupSync = EngineBackupSyncApi();

  @override
  HostsApi get hosts => _hosts;
  @override
  CredentialsApi get credentials => _credentials;
  @override
  TrustedHostsApi get trustedHosts => _trustedHosts;
  @override
  SettingsApi get settings => _settings;
  @override
  SshApi get ssh => _ssh;
  @override
  SftpApi get sftp => _sftp;
  @override
  TransfersApi get transfers => _transfers;
  @override
  BackupApi get backup => _backup;
  @override
  BackupSyncApi get backupSync => _backupSync;

  /// 测试收尾：注销传输进度流（会话由各自 dispose 负责）。
  void dispose() => _transfers.dispose();
}