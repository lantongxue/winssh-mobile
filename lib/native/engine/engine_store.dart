/// 存储包装：hosts / credentials / trusted_hosts / settings。
/// 列名与桌面端 winssh-db 逐字一致（§6.2）；未知列经 passthrough 原样保留。
library;

import '../api.dart';
import '../frb/api/store.dart' as frb_store;
import 'mappers.dart';

class EngineHostsApi implements HostsApi {
  @override
  Future<List<HostRow>> list() => guard(
    () async => (await frb_store.hostsList()).map(hostRowFromFrb).toList(),
  );

  @override
  Future<HostRow> create(HostRow draft) => guard(
    () async => hostRowFromFrb(
      await frb_store.hostsCreate(draft: hostRowToFrb(draft)),
      // 回传保留调用方意图：hosts_controller 据此镜像 app.prompt_hosts。
      promptEveryTime: draft.promptEveryTime,
    ),
  );

  @override
  Future<void> update(HostRow row) =>
      guard(() => frb_store.hostsUpdate(row: hostRowToFrb(row)));

  @override
  Future<void> remove(String id) => guard(() => frb_store.hostsRemove(id: id));

  @override
  Future<List<HostGroup>> groups() => guard(
    () async => (await frb_store.hostGroups()).map(hostGroupFromFrb).toList(),
  );
}

class EngineCredentialsApi implements CredentialsApi {
  @override
  Future<List<CredentialEntry>> list() => guard(
    () async =>
        (await frb_store.credentialsList()).map(credentialFromFrb).toList(),
  );

  @override
  Future<ImportedKey> importKey(String name, String pem, {String? passphrase}) =>
      guard(
        () async => importedKeyFromFrb(
          await frb_store.credentialsImportKey(
            name: name,
            pem: pem,
            passphrase: passphrase,
          ),
        ),
      );

  @override
  Future<String> getPem(String id) =>
      guard(() => frb_store.credentialsGetPem(id: id));

  @override
  Future<void> rename(String id, String name) =>
      guard(() => frb_store.credentialsRename(id: id, name: name));

  @override
  Future<void> remove(String id) =>
      guard(() => frb_store.credentialsRemove(id: id));
}

class EngineTrustedHostsApi implements TrustedHostsApi {
  @override
  Future<List<TrustedHostEntry>> list() => guard(
    () async =>
        (await frb_store.trustedHostsList()).map(trustedHostFromFrb).toList(),
  );

  @override
  Future<void> remove(String hostname, int port) => guard(
    () => frb_store.trustedHostsRemove(hostname: hostname, port: port),
  );
}

class EngineSettingsApi implements SettingsApi {
  @override
  Future<String?> get(String key) =>
      guard(() => frb_store.settingsGet(key: key));

  @override
  Future<void> set(String key, String value) =>
      guard(() => frb_store.settingsSet(key: key, value: value));
}