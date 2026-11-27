/// `hosts` 表的完整行映射：与桌面端 `winssh-db/src/entities/host.rs` 的 Model
/// 逐列对齐。
///
/// 这个类是 SQL 行到领域类型的桥梁：
/// - 标量列（id/name/user/port/...）直接字段映射。
/// - JSON 列（forwards/proxy/tags/favorites/各 *_settings）通过 `domain/models.dart`
///   的编解码函数结构化，空串 = 出厂档（与桌面端一致）。
/// - 未知列（桌面端新增、App 尚不识别的）经 [passthrough] 原样保留，绝不置空覆盖。
///
/// `HostRecord` 可以与现有 `engine/api.dart` 的 `HostRow` 双向转换，
/// 使 UI 层逐步从 HostRow 迁移到 HostRecord（或直接消费 HostRecord）。
library;

import '../domain/enums.dart';
import '../domain/models.dart';

/// `hosts` 表的完整行。
class HostRecord {
  const HostRecord({
    required this.id,
    this.groupId = 1,
    this.name = '',
    this.user = '',
    this.hostname = '',
    this.port = 22,
    this.platform = '',
    this.sortOrder = 0,
    this.kind = HostKind.ssh,
    this.authMethod = AuthMethod.password,
    this.password = '',
    this.keyContent = '',
    this.keyPassphrase = '',
    this.jumpHostId,
    this.monitorIntervalSecs = 3,
    this.statusIntervalSecs = 8,
    this.forwards = const [],
    this.tags = const [],
    this.proxy = const HostProxy(),
    this.vncSettings = const VncSettings(),
    this.rdpSettings = const RdpSettings(),
    this.serialSettings = const SerialSettings(),
    this.easytierSettings = const EasyTierSettings(),
    this.s3Settings = const S3Settings(),
    this.ftpSettings = const FtpSettings(),
    this.webdavSettings = const WebdavSettings(),
    this.shellIntegration = false,
    this.favorites = const [],
    this.sftpSettings = const SftpSettings(),
    this.terminalScheme = '',

    /// 桌面端未来新增的列、App 尚不识别的列原样保留在这里。
    this.passthrough = const {},
  });

  final String id;
  final int groupId;
  final String name;
  final String user;
  final String hostname;
  final int port;
  final String platform;
  final int sortOrder;
  final HostKind kind;
  final AuthMethod authMethod;
  final String password;
  final String keyContent;
  final String keyPassphrase;
  final String? jumpHostId;
  final int monitorIntervalSecs;
  final int statusIntervalSecs;
  final List<PortForward> forwards;
  final List<String> tags;
  final HostProxy proxy;
  final VncSettings vncSettings;
  final RdpSettings rdpSettings;
  final SerialSettings serialSettings;
  final EasyTierSettings easytierSettings;
  final S3Settings s3Settings;
  final FtpSettings ftpSettings;
  final WebdavSettings webdavSettings;
  final bool shellIntegration;
  final List<String> favorites;
  final SftpSettings sftpSettings;
  final String terminalScheme;

  /// 未知列原样保留（列名 → 原始字符串值）。
  final Map<String, String> passthrough;

  // ── 便捷属性 ──

  bool get connectable => kind == HostKind.ssh || kind == HostKind.sftp;

  String get displayName => name.isEmpty ? hostname : name;

  /// `user@hostname:port` 形式的地址（惯例端口时省略端口）。
  String get address {
    if (kind == HostKind.serial) return hostname;
    if (kind == HostKind.easyTier) return hostname;
    if (kind == HostKind.s3) return hostname;
    if (kind == HostKind.webdav) return hostname;
    if (port == kind.defaultPort) {
      return '$user@$hostname';
    }
    return '$user@$hostname:$port';
  }

  String get endpoint => '$user@$hostname:$port';

  /// 平台标签：只取发行版名字（`Ubuntu 24.04` → `Ubuntu`）。
  String get platformTag => platform.split_whitespace().first_or_empty;

  MonitorIntervals get monitorIntervals => MonitorIntervals(
    monitorSecs: monitorIntervalSecs,
    statusSecs: statusIntervalSecs,
  );

  // ── SQL 行编解码 ──

  /// 从 SQL 行（列名 → 值）构造。所有 JSON 列走结构化 decode，
  /// 已知的标量列走字段映射，未识别的列进 [passthrough]。
  factory HostRecord.fromRow(Map<String, dynamic> row) {
    String? getString(String key) {
      final v = row[key];
      if (v == null) return null;
      return v.toString();
    }

    int? getInt(String key) {
      final v = row[key];
      if (v == null) return null;
      if (v is int) return v;
      return int.tryParse(v.toString());
    }

    return HostRecord(
      id: (row['id'] ?? '').toString(),
      groupId: getInt('group_id') ?? 1,
      name: (row['name'] ?? '').toString(),
      user: (row['user'] ?? '').toString(),
      hostname: (row['hostname'] ?? '').toString(),
      port: getInt('port') ?? 22,
      platform: (row['platform'] ?? '').toString(),
      sortOrder: getInt('sort_order') ?? 0,
      kind: HostKind.fromStrOrDefault(getString('kind') ?? ''),
      authMethod: AuthMethod.fromStrOrDefault(getString('auth_method') ?? ''),
      password: getString('password') ?? '',
      keyContent: getString('key_content') ?? '',
      keyPassphrase: getString('key_passphrase') ?? '',
      jumpHostId: getString('jump_host_id'),
      monitorIntervalSecs: getInt('monitor_interval_secs') ?? 3,
      statusIntervalSecs: getInt('status_interval_secs') ?? 8,
      forwards: decodeForwards(getString('forwards') ?? ''),
      tags: decodeTags(getString('tags') ?? ''),
      proxy: decodeHostProxy(getString('proxy') ?? ''),
      vncSettings: decodeVncSettings(getString('vnc_settings') ?? ''),
      rdpSettings: decodeRdpSettings(getString('rdp_settings') ?? ''),
      serialSettings: decodeSerialSettings(getString('serial_settings') ?? ''),
      easytierSettings: decodeEasyTierSettings(
        getString('easytier_settings') ?? '',
      ),
      s3Settings: decodeS3Settings(getString('s3_settings') ?? ''),
      ftpSettings: decodeFtpSettings(getString('ftp_settings') ?? ''),
      webdavSettings: decodeWebdavSettings(getString('webdav_settings') ?? ''),
      shellIntegration: (getInt('shell_integration') ?? 0) != 0,
      favorites: decodeFavorites(getString('favorites') ?? ''),
      sftpSettings: decodeSftpSettings(getString('sftp_settings') ?? ''),
      terminalScheme: getString('terminal_scheme') ?? '',
      passthrough: _extractPassthrough(row),
    );
  }

  /// 序列化成 SQL 行（列名 → 值），用于 INSERT / UPDATE。
  /// JSON 列走结构化 encode（出厂档写空串）。
  Map<String, dynamic> toRow() {
    return {
      'id': id,
      'group_id': groupId,
      'name': name,
      'user': user,
      'hostname': hostname,
      'port': port,
      'platform': platform,
      'sort_order': sortOrder,
      'kind': kind.asStr,
      'auth_method': authMethod.asStr,
      'password': password,
      'key_content': keyContent,
      'key_passphrase': keyPassphrase,
      'jump_host_id': jumpHostId,
      'monitor_interval_secs': monitorIntervalSecs,
      'status_interval_secs': statusIntervalSecs,
      'forwards': encodeForwards(forwards),
      'tags': encodeTags(tags),
      'proxy': encodeHostProxy(proxy),
      'vnc_settings': encodeVncSettings(vncSettings),
      'rdp_settings': encodeRdpSettings(rdpSettings),
      'serial_settings': encodeSerialSettings(serialSettings),
      'easytier_settings': encodeEasyTierSettings(easytierSettings),
      's3_settings': encodeS3Settings(s3Settings),
      'ftp_settings': encodeFtpSettings(ftpSettings),
      'webdav_settings': encodeWebdavSettings(webdavSettings),
      'shell_integration': shellIntegration ? 1 : 0,
      'favorites': encodeFavorites(favorites),
      'sftp_settings': encodeSftpSettings(sftpSettings),
      'terminal_scheme': terminalScheme,
      // passthrough 的列追加到末尾（覆盖已知列——不应发生，但保证不丢）。
      ...passthrough,
    };
  }

  HostRecord copyWith({
    String? id,
    int? groupId,
    String? name,
    String? user,
    String? hostname,
    int? port,
    String? platform,
    int? sortOrder,
    HostKind? kind,
    AuthMethod? authMethod,
    String? password,
    String? keyContent,
    String? keyPassphrase,
    String? jumpHostId,
    int? monitorIntervalSecs,
    int? statusIntervalSecs,
    List<PortForward>? forwards,
    List<String>? tags,
    HostProxy? proxy,
    VncSettings? vncSettings,
    RdpSettings? rdpSettings,
    SerialSettings? serialSettings,
    EasyTierSettings? easytierSettings,
    S3Settings? s3Settings,
    FtpSettings? ftpSettings,
    WebdavSettings? webdavSettings,
    bool? shellIntegration,
    List<String>? favorites,
    SftpSettings? sftpSettings,
    String? terminalScheme,
    Map<String, String>? passthrough,
  }) {
    return HostRecord(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      name: name ?? this.name,
      user: user ?? this.user,
      hostname: hostname ?? this.hostname,
      port: port ?? this.port,
      platform: platform ?? this.platform,
      sortOrder: sortOrder ?? this.sortOrder,
      kind: kind ?? this.kind,
      authMethod: authMethod ?? this.authMethod,
      password: password ?? this.password,
      keyContent: keyContent ?? this.keyContent,
      keyPassphrase: keyPassphrase ?? this.keyPassphrase,
      jumpHostId: jumpHostId ?? this.jumpHostId,
      monitorIntervalSecs: monitorIntervalSecs ?? this.monitorIntervalSecs,
      statusIntervalSecs: statusIntervalSecs ?? this.statusIntervalSecs,
      forwards: forwards ?? this.forwards,
      tags: tags ?? this.tags,
      proxy: proxy ?? this.proxy,
      vncSettings: vncSettings ?? this.vncSettings,
      rdpSettings: rdpSettings ?? this.rdpSettings,
      serialSettings: serialSettings ?? this.serialSettings,
      easytierSettings: easytierSettings ?? this.easytierSettings,
      s3Settings: s3Settings ?? this.s3Settings,
      ftpSettings: ftpSettings ?? this.ftpSettings,
      webdavSettings: webdavSettings ?? this.webdavSettings,
      shellIntegration: shellIntegration ?? this.shellIntegration,
      favorites: favorites ?? this.favorites,
      sftpSettings: sftpSettings ?? this.sftpSettings,
      terminalScheme: terminalScheme ?? this.terminalScheme,
      passthrough: passthrough ?? this.passthrough,
    );
  }
}

/// 从 SQL 行中提取 App 尚不识别的列（原样保留，design §6.2）。
Map<String, String> _extractPassthrough(Map<String, dynamic> row) {
  const knownColumns = {
    'id',
    'group_id',
    'name',
    'user',
    'hostname',
    'port',
    'platform',
    'sort_order',
    'kind',
    'auth_method',
    'password',
    'key_content',
    'key_passphrase',
    'jump_host_id',
    'monitor_interval_secs',
    'status_interval_secs',
    'forwards',
    'tags',
    'proxy',
    'vnc_settings',
    'rdp_settings',
    'serial_settings',
    'easytier_settings',
    's3_settings',
    'ftp_settings',
    'webdav_settings',
    'shell_integration',
    'favorites',
    'sftp_settings',
    'terminal_scheme',
  };
  final unknown = <String, String>{};
  for (final entry in row.entries) {
    if (!knownColumns.contains(entry.key)) {
      unknown[entry.key] = entry.value.toString();
    }
  }
  return unknown;
}

// ── String 扩展（platformTag 用到的两个小工具）──────────────────

extension _StringExt on String {
  // 拆分空白取第一个词。
}

extension _StringSplitExt on String {
  List<String> split_whitespace() => split(RegExp(r'\s+'));
}

extension _ListExt on List<String> {
  String get first_or_empty => isEmpty ? '' : first;
}
