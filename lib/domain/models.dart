/// 领域模型：与桌面端 `winssh-domain` 逐字对齐的数据结构。
///
/// 这些类型是 `hosts` 表各 JSON 列的结构化映射，以及 credentials / snippets /
/// trusted_hosts / command_history 表的行模型。落库口径与桌面端 serde JSON 完全
/// 一致（字段名、snake_case、默认值），确保同一 `winssh-pro.db` 文件两端互通。
library;

import 'dart:convert';

import 'enums.dart';

// ════════════════════════════════════════════════════════════════
// PortForward（winssh-domain/src/forward.rs）
// ════════════════════════════════════════════════════════════════

/// 一条端口转发规则。serde 字段名：id/name/type/bind_address/listen_port/
/// target_host/target_port/enabled/description。
class PortForward {
  const PortForward({
    required this.id,
    this.name = '',
    required this.kind,
    this.bindAddress = '127.0.0.1',
    this.listenPort = 0,
    this.targetHost = '127.0.0.1',
    this.targetPort = 0,
    this.enabled = true,
    this.description = '',
  });

  final String id;
  final String name;
  final ForwardKind kind;
  final String bindAddress;
  final int listenPort;
  final String targetHost;
  final int targetPort;
  final bool enabled;
  final String description;

  /// `bind_address:listen_port` 形式的监听端点。
  String get listenEndpoint => '$bindAddress:$listenPort';

  /// 目标端点；动态转发返回 null。
  String? get targetEndpoint =>
      kind.needsTarget ? '$targetHost:$targetPort' : null;

  /// 从 JSON Map 构造（与桌面 serde 同字段名）。
  factory PortForward.fromJson(Map<String, dynamic> json) {
    return PortForward(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      kind: ForwardKind.fromStrOrDefault(
        (json['type'] as String?) ?? '',
      ),
      bindAddress: json['bind_address'] as String? ?? '127.0.0.1',
      listenPort: (json['listen_port'] as num?)?.toInt() ?? 0,
      targetHost: json['target_host'] as String? ?? '127.0.0.1',
      targetPort: (json['target_port'] as num?)?.toInt() ?? 0,
      enabled: json['enabled'] as bool? ?? true,
      description: json['description'] as String? ?? '',
    );
  }

  /// 序列化成 JSON Map（与桌面 serde 同字段名）。
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': kind.asStr,
        'bind_address': bindAddress,
        'listen_port': listenPort,
        'target_host': targetHost,
        'target_port': targetPort,
        'enabled': enabled,
        'description': description,
      };

  /// 等价的 ssh 命令行（`-L` / `-R` / `-D`）。
  String sshCommand(String user, String hostname, int port) {
    final login = '$user@$hostname';
    final portArg = '-p $port';
    return switch (kind) {
      ForwardKind.local =>
        'ssh -N -L $bindAddress:$listenPort:$targetHost:$targetPort $login $portArg',
      ForwardKind.remote =>
        'ssh -N -R $bindAddress:$listenPort:$targetHost:$targetPort $login $portArg',
      ForwardKind.dynamic =>
        'ssh -N -D $bindAddress:$listenPort $login $portArg',
    };
  }
}

/// 把转发规则列表编码成 `hosts.forwards` 那一列。
/// 空列表编成空串（不是 `[]`），与桌面端一致。
String encodeForwards(List<PortForward> forwards) {
  if (forwards.isEmpty) return '';
  return jsonEncode(forwards.map((f) => f.toJson()).toList());
}

/// 从 `hosts.forwards` 那一列读回规则。读不动就当没有（不抛异常）。
List<PortForward> decodeForwards(String raw) {
  if (raw.trim().isEmpty) return [];
  try {
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => PortForward.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
}

// ════════════════════════════════════════════════════════════════
// HostProxy / ProxyConfig / GlobalProxy（winssh-domain/src/proxy.rs）
// ════════════════════════════════════════════════════════════════

/// 一台 SOCKS5 代理服务器。serde(default)，字段：host/port/username/password。
class ProxyConfig {
  const ProxyConfig({
    this.host = '',
    this.port = 1080,
    this.username = '',
    this.password = '',
  });

  final String host;
  final int port;
  final String username;
  final String password;

  factory ProxyConfig.fromJson(Map<String, dynamic> json) => ProxyConfig(
        host: json['host'] as String? ?? '',
        port: (json['port'] as num?)?.toInt() ?? 1080,
        username: json['username'] as String? ?? '',
        password: json['password'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'username': username,
        'password': password,
      };

  /// `socks5://host:port` 形式的地址。
  String get address => 'socks5://$host:$port';
}

/// 一台主机的代理设置。serde(default)，字段：mode/config/network。
class HostProxy {
  const HostProxy({
    this.mode = ProxyMode.global,
    this.config = const ProxyConfig(),
    this.network = '',
  });

  final ProxyMode mode;
  final ProxyConfig config;
  final String network;

  /// 出厂档（mode=global, 其余默认）。
  static const HostProxy defaultValue = HostProxy();

  factory HostProxy.fromJson(Map<String, dynamic> json) => HostProxy(
        mode: ProxyMode.fromStrOrDefault((json['mode'] as String?) ?? ''),
        config: json['config'] is Map
            ? ProxyConfig.fromJson(json['config'] as Map<String, dynamic>)
            : const ProxyConfig(),
        network: json['network'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.asStr,
        'config': config.toJson(),
        'network': network,
      };
}

/// 全局代理设置。serde(default)，字段：enabled/config。
class GlobalProxy {
  const GlobalProxy({
    this.enabled = false,
    this.config = const ProxyConfig(),
  });

  final bool enabled;
  final ProxyConfig config;

  static const GlobalProxy defaultValue = GlobalProxy();

  factory GlobalProxy.fromJson(Map<String, dynamic> json) => GlobalProxy(
        enabled: json['enabled'] as bool? ?? false,
        config: json['config'] is Map
            ? ProxyConfig.fromJson(json['config'] as Map<String, dynamic>)
            : const ProxyConfig(),
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'config': config.toJson(),
      };
}

/// 把主机代理写成 `hosts.proxy` 那一列。出厂档写空串。
String encodeHostProxy(HostProxy proxy) {
  if (proxy == HostProxy.defaultValue) return '';
  return jsonEncode(proxy.toJson());
}

/// 从 `hosts.proxy` 读回。读不动当出厂档。
HostProxy decodeHostProxy(String raw) {
  if (raw.trim().isEmpty) return HostProxy.defaultValue;
  try {
    return HostProxy.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return HostProxy.defaultValue;
  }
}

/// 把全局代理写成 `settings` 表里那一行的值。
String encodeGlobalProxy(GlobalProxy proxy) => jsonEncode(proxy.toJson());

/// 从 `settings` 表读回全局代理。
GlobalProxy decodeGlobalProxy(String raw) {
  if (raw.trim().isEmpty) return GlobalProxy.defaultValue;
  try {
    return GlobalProxy.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return GlobalProxy.defaultValue;
  }
}

// ════════════════════════════════════════════════════════════════
// MonitorIntervals（winssh-domain/src/host.rs）
// ════════════════════════════════════════════════════════════════

/// 一台主机的采集节奏，单位秒。
class MonitorIntervals {
  const MonitorIntervals({
    this.monitorSecs = 3,
    this.statusSecs = 8,
  });

  final int monitorSecs;
  final int statusSecs;

  static const MonitorIntervals defaultValue = MonitorIntervals();

  /// 监控面板那一档的上下界。
  static const (int, int) monitorRange = (1, 60);

  /// 状态栏那一档的上下界。
  static const (int, int) statusRange = (2, 300);

  /// 夹回合法区间。
  MonitorIntervals clamped() => MonitorIntervals(
        monitorSecs: monitorSecs.clamp(monitorRange.$1, monitorRange.$2),
        statusSecs: statusSecs.clamp(statusRange.$1, statusRange.$2),
      );
}

// ════════════════════════════════════════════════════════════════
// 各协议 Settings（winssh-domain/src/settings/）
// ════════════════════════════════════════════════════════════════

/// SFTP 通道设置。serde(default)，字段：mode/run_as/command。
class SftpSettings {
  const SftpSettings({
    this.mode = SftpLaunchMode.subsystem,
    this.runAs = '',
    this.command = '',
  });

  final SftpLaunchMode mode;
  final String runAs;
  final String command;

  static const SftpSettings defaultValue = SftpSettings();

  factory SftpSettings.fromJson(Map<String, dynamic> json) => SftpSettings(
        mode: SftpLaunchMode.fromStrOrDefault((json['mode'] as String?) ?? ''),
        runAs: json['run_as'] as String? ?? '',
        command: json['command'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.asStr,
        'run_as': runAs,
        'command': command,
      };
}

/// VNC 画质配置。serde(default)，字段：color_depth/encoding/frame_rate/
/// protocol_version/share/clipboard_charset。
class VncSettings {
  const VncSettings({
    this.colorDepth = VncColorDepth.true32,
    this.encoding = VncEncodingChoice.adaptive,
    this.frameRate = VncFrameRate.thirty,
    this.protocolVersion = VncProtocolVersion.rfb38,
    this.share = true,
    this.clipboardCharset = VncClipboardCharset.auto,
  });

  final VncColorDepth colorDepth;
  final VncEncodingChoice encoding;
  final VncFrameRate frameRate;
  final VncProtocolVersion protocolVersion;
  final bool share;
  final VncClipboardCharset clipboardCharset;

  /// 出厂档：share=true（不是 bool 零值）。
  static const VncSettings defaultValue = VncSettings();

  factory VncSettings.fromJson(Map<String, dynamic> json) => VncSettings(
        colorDepth:
            VncColorDepth.fromStrOrDefault((json['color_depth'] as String?) ?? ''),
        encoding:
            VncEncodingChoice.fromStrOrDefault((json['encoding'] as String?) ?? ''),
        frameRate:
            VncFrameRate.fromStrOrDefault((json['frame_rate'] as String?) ?? ''),
        protocolVersion: VncProtocolVersion.fromStrOrDefault(
            (json['protocol_version'] as String?) ?? ''),
        share: json['share'] as bool? ?? true,
        clipboardCharset: VncClipboardCharset.fromStrOrDefault(
            (json['clipboard_charset'] as String?) ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'color_depth': colorDepth.asStr,
        'encoding': encoding.asStr,
        'frame_rate': frameRate.asStr,
        'protocol_version': protocolVersion.asStr,
        'share': share,
        'clipboard_charset': clipboardCharset.asStr,
      };

  /// Tight 只活在 32 位真彩下；选了高压缩又是 16/8 位时落回 adaptive。
  VncEncodingChoice get effectiveEncoding =>
      (encoding == VncEncodingChoice.highCompression &&
              colorDepth != VncColorDepth.true32)
          ? VncEncodingChoice.adaptive
          : encoding;
}

/// RDP 连接配置。serde(default)，字段：security/color_depth/performance/
/// clipboard/audio/compression/domain。
class RdpSettings {
  const RdpSettings({
    this.security = RdpSecurity.auto,
    this.colorDepth = RdpColorDepth.true32,
    this.performance = RdpPerformance.balanced,
    this.clipboard = true,
    this.audio = true,
    this.compression = true,
    this.domain = '',
  });

  final RdpSecurity security;
  final RdpColorDepth colorDepth;
  final RdpPerformance performance;
  final bool clipboard;
  final bool audio;
  final bool compression;
  final String domain;

  static const RdpSettings defaultValue = RdpSettings();

  factory RdpSettings.fromJson(Map<String, dynamic> json) => RdpSettings(
        security: RdpSecurity.fromStrOrDefault((json['security'] as String?) ?? ''),
        colorDepth:
            RdpColorDepth.fromStrOrDefault((json['color_depth'] as String?) ?? ''),
        performance:
            RdpPerformance.fromStrOrDefault((json['performance'] as String?) ?? ''),
        clipboard: json['clipboard'] as bool? ?? true,
        audio: json['audio'] as bool? ?? true,
        compression: json['compression'] as bool? ?? true,
        domain: json['domain'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'security': security.asStr,
        'color_depth': colorDepth.asStr,
        'performance': performance.asStr,
        'clipboard': clipboard,
        'audio': audio,
        'compression': compression,
        'domain': domain,
      };
}

/// 串口参数。serde(default)，字段：baud/data_bits/parity/stop_bits/
/// flow_control/dtr/rts/local_echo。
class SerialSettings {
  const SerialSettings({
    this.baud = SerialBaud.b115200,
    this.dataBits = SerialDataBits.eight,
    this.parity = SerialParity.none,
    this.stopBits = SerialStopBits.one,
    this.flowControl = SerialFlowControl.none,
    this.dtr = SerialLineState.default$,
    this.rts = SerialLineState.default$,
    this.localEcho = false,
  });

  final SerialBaud baud;
  final SerialDataBits dataBits;
  final SerialParity parity;
  final SerialStopBits stopBits;
  final SerialFlowControl flowControl;
  final SerialLineState dtr;
  final SerialLineState rts;
  final bool localEcho;

  static const SerialSettings defaultValue = SerialSettings();

  factory SerialSettings.fromJson(Map<String, dynamic> json) => SerialSettings(
        baud: SerialBaud.fromStrOrDefault((json['baud'] as String?) ?? ''),
        dataBits:
            SerialDataBits.fromStrOrDefault((json['data_bits'] as String?) ?? ''),
        parity: SerialParity.fromStrOrDefault((json['parity'] as String?) ?? ''),
        stopBits:
            SerialStopBits.fromStrOrDefault((json['stop_bits'] as String?) ?? ''),
        flowControl: SerialFlowControl.fromStrOrDefault(
            (json['flow_control'] as String?) ?? ''),
        dtr: SerialLineState.fromStrOrDefault((json['dtr'] as String?) ?? ''),
        rts: SerialLineState.fromStrOrDefault((json['rts'] as String?) ?? ''),
        localEcho: json['local_echo'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'baud': baud.asStr,
        'data_bits': dataBits.asStr,
        'parity': parity.asStr,
        'stop_bits': stopBits.asStr,
        'flow_control': flowControl.asStr,
        'dtr': dtr.asStr,
        'rts': rts.asStr,
        'local_echo': localEcho,
      };

  /// `115200 8N1` 形式的摘要。
  String get summary {
    var text = '${baud.rate} ${dataBits.bits}${parity.abbr}${stopBits == SerialStopBits.one ? 1 : 2}';
    switch (flowControl) {
      case SerialFlowControl.software:
        text += ' · XON/XOFF';
      case SerialFlowControl.hardware:
        text += ' · RTS/CTS';
      case SerialFlowControl.none:
        break;
    }
    return text;
  }
}

/// EasyTier 组网配置。serde(default)，字段：peers/ipv4/node_name/proxy_networks/
/// access/socks5_port/listen/listen_port/latency_first/encryption。
class EasyTierSettings {
  const EasyTierSettings({
    this.peers = const [],
    this.ipv4 = '',
    this.nodeName = '',
    this.proxyNetworks = const [],
    this.access = EasyTierAccess.socks5,
    this.socks5Port = 11080,
    this.listen = false,
    this.listenPort = 11010,
    this.latencyFirst = false,
    this.encryption = true,
  });

  final List<String> peers;
  final String ipv4;
  final String nodeName;
  final List<String> proxyNetworks;
  final EasyTierAccess access;
  final int socks5Port;
  final bool listen;
  final int listenPort;
  final bool latencyFirst;
  final bool encryption;

  static const EasyTierSettings defaultValue = EasyTierSettings();

  factory EasyTierSettings.fromJson(Map<String, dynamic> json) =>
      EasyTierSettings(
        peers: (json['peers'] as List?)
                ?.map((e) => e as String)
                .toList() ??
            const [],
        ipv4: json['ipv4'] as String? ?? '',
        nodeName: json['node_name'] as String? ?? '',
        proxyNetworks: (json['proxy_networks'] as List?)
                ?.map((e) => e as String)
                .toList() ??
            const [],
        access:
            EasyTierAccess.fromStrOrDefault((json['access'] as String?) ?? ''),
        socks5Port: (json['socks5_port'] as num?)?.toInt() ?? 11080,
        listen: json['listen'] as bool? ?? false,
        listenPort: (json['listen_port'] as num?)?.toInt() ?? 11010,
        latencyFirst: json['latency_first'] as bool? ?? false,
        encryption: json['encryption'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'peers': peers,
        'ipv4': ipv4,
        'node_name': nodeName,
        'proxy_networks': proxyNetworks,
        'access': access.asStr,
        'socks5_port': socks5Port,
        'listen': listen,
        'listen_port': listenPort,
        'latency_first': latencyFirst,
        'encryption': encryption,
      };

  /// 用户态那一档的 SOCKS5 入口。虚拟网卡那一档返回 null。
  String? get socks5Address =>
      access == EasyTierAccess.socks5 ? '127.0.0.1:$socks5Port' : null;
}

/// S3 连接配置。serde(default)，字段：preset/bucket/region/addressing。
class S3Settings {
  const S3Settings({
    this.preset = 'custom',
    this.bucket = '',
    this.region = '',
    this.addressing = S3Addressing.auto,
  });

  final String preset;
  final String bucket;
  final String region;
  final S3Addressing addressing;

  static const S3Settings defaultValue = S3Settings();

  factory S3Settings.fromJson(Map<String, dynamic> json) => S3Settings(
        preset: json['preset'] as String? ?? 'custom',
        bucket: json['bucket'] as String? ?? '',
        region: json['region'] as String? ?? '',
        addressing:
            S3Addressing.fromStrOrDefault((json['addressing'] as String?) ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'preset': preset,
        'bucket': bucket,
        'region': region,
        'addressing': addressing.asStr,
      };
}

/// FTP 加密方式。serde(default)，字段：security。
class FtpSettings {
  const FtpSettings({
    this.security = FtpSecurity.plain,
  });

  final FtpSecurity security;

  static const FtpSettings defaultValue = FtpSettings();

  factory FtpSettings.fromJson(Map<String, dynamic> json) => FtpSettings(
        security:
            FtpSecurity.fromStrOrDefault((json['security'] as String?) ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'security': security.asStr,
      };
}

/// WebDAV 连接配置。serde(default)，字段：auth/root/allow_invalid_certs。
class WebdavSettings {
  const WebdavSettings({
    this.auth = WebdavAuthMode.auto,
    this.root = '',
    this.allowInvalidCerts = false,
  });

  final WebdavAuthMode auth;
  final String root;
  final bool allowInvalidCerts;

  static const WebdavSettings defaultValue = WebdavSettings();

  factory WebdavSettings.fromJson(Map<String, dynamic> json) => WebdavSettings(
        auth: WebdavAuthMode.fromStrOrDefault((json['auth'] as String?) ?? ''),
        root: json['root'] as String? ?? '',
        allowInvalidCerts: json['allow_invalid_certs'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'auth': auth.asStr,
        'root': root,
        'allow_invalid_certs': allowInvalidCerts,
      };
}

// ── 各 Settings 的 encode / decode（与桌面端同口径）────────────

/// 把设置编码成 JSON 字符串。出厂档写空串（不是 `{}`）。
String _encodeSettings<T>(T settings, T defaultValue, Map<String, dynamic> Function(T) toJson) {
  // 由于 Dart 没有运算符重载 == 对 struct，我们按序列化结果比较。
  // 如果序列化结果与出厂档相同，返回空串。
  final json = toJson(settings);
  final defaultJson = toJson(defaultValue);
  if (_mapEquals(json, defaultJson)) return '';
  return jsonEncode(json);
}

bool _mapEquals(Map<String, dynamic> a, Map<String, dynamic> b) {
  if (a.length != b.length) return false;
  for (final key in a.keys) {
    if (!b.containsKey(key)) return false;
    final av = a[key];
    final bv = b[key];
    if (av is Map && bv is Map) {
      if (!_mapEquals(av as Map<String, dynamic>, bv as Map<String, dynamic>)) {
        return false;
      }
    } else if (av is List && bv is List) {
      if (av.length != bv.length) return false;
      for (var i = 0; i < av.length; i++) {
        if (av[i] != bv[i]) return false;
      }
    } else if (av != bv) {
      return false;
    }
  }
  return true;
}

String encodeSftpSettings(SftpSettings s) =>
    _encodeSettings(s, SftpSettings.defaultValue, (v) => v.toJson());
SftpSettings decodeSftpSettings(String raw) {
  if (raw.trim().isEmpty) return SftpSettings.defaultValue;
  try {
    return SftpSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return SftpSettings.defaultValue;
  }
}

String encodeVncSettings(VncSettings s) =>
    _encodeSettings(s, VncSettings.defaultValue, (v) => v.toJson());
VncSettings decodeVncSettings(String raw) {
  if (raw.trim().isEmpty) return VncSettings.defaultValue;
  try {
    return VncSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return VncSettings.defaultValue;
  }
}

String encodeRdpSettings(RdpSettings s) =>
    _encodeSettings(s, RdpSettings.defaultValue, (v) => v.toJson());
RdpSettings decodeRdpSettings(String raw) {
  if (raw.trim().isEmpty) return RdpSettings.defaultValue;
  try {
    return RdpSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return RdpSettings.defaultValue;
  }
}

String encodeSerialSettings(SerialSettings s) =>
    _encodeSettings(s, SerialSettings.defaultValue, (v) => v.toJson());
SerialSettings decodeSerialSettings(String raw) {
  if (raw.trim().isEmpty) return SerialSettings.defaultValue;
  try {
    return SerialSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return SerialSettings.defaultValue;
  }
}

String encodeEasyTierSettings(EasyTierSettings s) =>
    _encodeSettings(s, EasyTierSettings.defaultValue, (v) => v.toJson());
EasyTierSettings decodeEasyTierSettings(String raw) {
  if (raw.trim().isEmpty) return EasyTierSettings.defaultValue;
  try {
    return EasyTierSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return EasyTierSettings.defaultValue;
  }
}

String encodeS3Settings(S3Settings s) =>
    _encodeSettings(s, S3Settings.defaultValue, (v) => v.toJson());
S3Settings decodeS3Settings(String raw) {
  if (raw.trim().isEmpty) return S3Settings.defaultValue;
  try {
    return S3Settings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return S3Settings.defaultValue;
  }
}

String encodeFtpSettings(FtpSettings s) =>
    _encodeSettings(s, FtpSettings.defaultValue, (v) => v.toJson());
FtpSettings decodeFtpSettings(String raw) {
  if (raw.trim().isEmpty) return FtpSettings.defaultValue;
  try {
    return FtpSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return FtpSettings.defaultValue;
  }
}

String encodeWebdavSettings(WebdavSettings s) =>
    _encodeSettings(s, WebdavSettings.defaultValue, (v) => v.toJson());
WebdavSettings decodeWebdavSettings(String raw) {
  if (raw.trim().isEmpty) return WebdavSettings.defaultValue;
  try {
    return WebdavSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return WebdavSettings.defaultValue;
  }
}

// ════════════════════════════════════════════════════════════════
// 标签 / 收藏夹 编解码（winssh-domain/src/host.rs）
// ════════════════════════════════════════════════════════════════

/// 把标签列表写成 JSON 数组字符串。空列表编成空串。
String encodeTags(List<String> tags) {
  if (tags.isEmpty) return '';
  return jsonEncode(tags);
}

/// 从 JSON 数组字符串读回标签。读不动就当没有。
List<String> decodeTags(String raw) {
  if (raw.trim().isEmpty) return [];
  try {
    return (jsonDecode(raw) as List).cast<String>();
  } catch (_) {
    return [];
  }
}

/// 把 SFTP 收藏夹写成 JSON 数组字符串。空列表编成空串。
String encodeFavorites(List<String> dirs) {
  if (dirs.isEmpty) return '';
  return jsonEncode(dirs);
}

/// 从 JSON 数组字符串读回收藏夹。读不动就当没有。
List<String> decodeFavorites(String raw) {
  if (raw.trim().isEmpty) return [];
  try {
    return (jsonDecode(raw) as List).cast<String>();
  } catch (_) {
    return [];
  }
}

// ════════════════════════════════════════════════════════════════
// SnippetVariable / Snippet（winssh-domain/src/snippet.rs）
// ════════════════════════════════════════════════════════════════

/// 一个参数：命令里的 `{{name}}`，加上默认值。
class SnippetVariable {
  const SnippetVariable({
    required this.name,
    this.default$ = '',
  });

  final String name;
  final String default$;

  factory SnippetVariable.fromJson(Map<String, dynamic> json) =>
      SnippetVariable(
        name: json['name'] as String? ?? '',
        default$: json['default'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'default': default$,
      };
}

/// 把参数默认值列表编码成 `snippets.variables` 那一列。空列表编成空串。
String encodeVariables(List<SnippetVariable> variables) {
  if (variables.isEmpty) return '';
  return jsonEncode(variables.map((v) => v.toJson()).toList());
}

/// 从 `snippets.variables` 读回。读不动就当没有。
List<SnippetVariable> decodeVariables(String raw) {
  if (raw.trim().isEmpty) return [];
  try {
    return (jsonDecode(raw) as List)
        .map((e) => SnippetVariable.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
}

// ════════════════════════════════════════════════════════════════
// HostStatus（winssh-domain/src/host.rs）
// ════════════════════════════════════════════════════════════════

/// 一台主机的运行时状态（非配置，由连接层推过来）。
class HostStatus {
  const HostStatus({
    this.connected = false,
    this.latencyMs,
  });

  final bool connected;
  final int? latencyMs;
}
