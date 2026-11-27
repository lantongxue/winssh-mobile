/// 备份包装：.wspbak 与桌面端同字节格式（§6.5），引擎侧落盘/校验。
library;

import '../api.dart';
import '../frb/api/backup.dart' as frb_backup;
import 'mappers.dart';

class EngineBackupApi implements BackupApi {
  @override
  Future<BackupExport> export({String? password}) => guard(
    () async =>
        backupExportFromFrb(await frb_backup.backupExport(password: password)),
  );

  @override
  Future<bool> isEncrypted(String path) =>
      guard(() => frb_backup.backupIsEncrypted(path: path));

  @override
  Future<BackupSummary> inspect(String path, {String? password}) => guard(
    () async => backupSummaryFromFrb(
      await frb_backup.backupInspect(path: path, password: password),
    ),
  );

  @override
  Future<void> restore(String path, {String? password}) =>
      guard(() => frb_backup.backupRestore(path: path, password: password));
}