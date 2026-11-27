import 'package:intl/intl.dart';

import '../api.dart';

/// mock 内存数据仓（M1：引擎接入后由 winssh-db SQLite 取代）。
/// 主机/凭据/信任记录仅存内存——凭据绝不落 KV（§6.3 / DoD）。
class MockStore {
  final List<HostRow> hosts = [];
  final List<HostGroup> groups = [
    const HostGroup(id: 1, name: 'Default', sortOrder: 0),
  ];
  final List<CredentialEntry> credentials = [];
  final Map<String, String> credentialPems = {};
  final List<TrustedHostEntry> trusted = [];
  int _seq = 0;

  String nextId(String prefix) => '$prefix${++_seq}';

  /// 桌面端时间口径：YYYY-MM-DD HH:MM:SS（§6.2）。
  static String now() =>
      DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());

  TrustedHostEntry? trustedFor(String hostname, int port) {
    for (final t in trusted) {
      if (t.hostname == hostname && t.port == port) return t;
    }
    return null;
  }

  void recordTrust(
    String hostname,
    int port,
    String keyType,
    String fingerprint,
  ) {
    final existing = trustedFor(hostname, port);
    final nowStr = now();
    if (existing != null) {
      trusted.remove(existing);
      trusted.add(
        TrustedHostEntry(
          hostname: hostname,
          port: port,
          keyType: keyType,
          fingerprint: fingerprint,
          createdAt: existing.createdAt,
          lastSeen: nowStr,
        ),
      );
    } else {
      trusted.add(
        TrustedHostEntry(
          hostname: hostname,
          port: port,
          keyType: keyType,
          fingerprint: fingerprint,
          createdAt: nowStr,
          lastSeen: nowStr,
        ),
      );
    }
  }

  void touchTrust(String hostname, int port) {
    final existing = trustedFor(hostname, port);
    if (existing == null) return;
    trusted.remove(existing);
    trusted.add(
      TrustedHostEntry(
        hostname: existing.hostname,
        port: existing.port,
        keyType: existing.keyType,
        fingerprint: existing.fingerprint,
        createdAt: existing.createdAt,
        lastSeen: now(),
      ),
    );
  }
}