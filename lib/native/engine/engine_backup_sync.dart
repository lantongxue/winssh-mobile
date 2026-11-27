/// 备份同步包装（§6.5 P1）：WebDAV / S3 远程备份恢复，引擎侧与桌面端
/// 同键 backup.config、同落点路径、同 .wspbak 容器。
library;

import '../api.dart';
import '../frb/api/backup.dart' as frb_backup;
import 'mappers.dart';

class EngineBackupSyncApi implements BackupSyncApi {
  @override
  Future<BackupConfig> configGet() =>
      guard(() async => backupConfigFromFrb(await frb_backup.backupConfigGet()));

  @override
  Future<void> configSet(BackupConfig config) => guard(
    () => frb_backup.backupConfigSet(config: backupConfigToFrb(config)),
  );

  @override
  Future<List<S3PresetInfo>> s3Presets() => guard(
    () async =>
        (await frb_backup.backupS3Presets()).map(s3PresetFromFrb).toList(),
  );

  @override
  Future<void> test(BackupConfig config) => guard(
    () => frb_backup.backupRemoteTest(config: backupConfigToFrb(config)),
  );

  @override
  Future<String> backupNow(BackupConfig config) => guard(
    () => frb_backup.backupRemoteNow(config: backupConfigToFrb(config)),
  );

  @override
  Future<List<BackupRemoteFile>> list(BackupConfig config) => guard(
    () async => (await frb_backup.backupRemoteList(
      config: backupConfigToFrb(config),
    )).map(backupRemoteFileFromFrb).toList(),
  );

  @override
  Future<void> restore(BackupConfig config, String name, {String? password}) =>
      guard(
        () => frb_backup.backupRemoteRestore(
          config: backupConfigToFrb(config),
          name: name,
          password: password,
        ),
      );

  @override
  Future<void> delete(BackupConfig config, String name) => guard(
    () => frb_backup.backupRemoteDelete(
      config: backupConfigToFrb(config),
      name: name,
    ),
  );

  @override
  Future<bool> autoCheck() => guard(() => frb_backup.backupAutoCheck());
}