/// 枚举类型：与桌面端 `winssh-domain` 逐字一致。
///
/// 落库时存为字符串（`asStr`），读回时按小写匹配（`fromStrOrDefault`）。
/// 界面下拉按下标折回枚举（`index` / `fromIndex`），不拿文案反查。
///
/// 不依赖任何 UI 框架——纯数据层，可被引擎 isolate 与 UI 层共用。
library;

// ── HostKind（winssh-domain/src/host.rs）──────────────────────

/// 连接类型。落库字符串：ssh/sftp/ftp/s3/webdav/vnc/rdp/telnet/serial/easytier。
enum HostKind {
  ssh,
  sftp,
  ftp,
  s3,
  webdav,
  vnc,
  rdp,
  telnet,
  serial,
  easyTier;

  static const List<HostKind> all = [
    ssh, sftp, ftp, s3, webdav, vnc, rdp, telnet, serial, easyTier,
  ];

  /// 落库用的那个词。
  String get asStr => switch (this) {
        ssh => 'ssh',
        sftp => 'sftp',
        ftp => 'ftp',
        s3 => 's3',
        webdav => 'webdav',
        vnc => 'vnc',
        rdp => 'rdp',
        telnet => 'telnet',
        serial => 'serial',
        easyTier => 'easytier',
      };

  /// 界面上的名字（协议名不译）。
  String get label => switch (this) {
        ssh => 'SSH',
        sftp => 'SFTP',
        ftp => 'FTP',
        s3 => 'S3',
        webdav => 'WebDAV',
        vnc => 'VNC',
        rdp => 'RDP',
        telnet => 'Telnet',
        serial => 'Serial',
        easyTier => 'EasyTier',
      };

  /// 这一档的惯例端口。串口/EasyTier/S3/WebDAV 给 0（地址里不拼端口）。
  int get defaultPort => switch (this) {
        ssh || sftp => 22,
        ftp => 21,
        s3 || webdav => 0,
        vnc => 5900,
        rdp => 3389,
        telnet => 23,
        serial || easyTier => 0,
      };

  /// 从库里那一列读回来。认不出的按 ssh 处理（出厂档）。
  static HostKind fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    for (final k in all) {
      if (k.asStr == s) return k;
    }
    return ssh;
  }

  /// 是不是远程桌面（画面 + 键鼠那一类）。
  bool get isRemoteDesktop => this == vnc || this == rdp;
}

// ── AuthMethod（winssh-domain/src/host.rs）────────────────────

/// 认证方式。落库字符串：password/key/agent。
enum AuthMethod {
  password,
  publicKey,
  agent;

  static const List<AuthMethod> all = [password, publicKey, agent];

  String get asStr => switch (this) {
        password => 'password',
        publicKey => 'key',
        agent => 'agent',
      };

  /// 从库里读回。容忍历史写法（publickey/privatekey/中文旧写法）。
  static AuthMethod fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'key' || 'publickey' || 'privatekey' || 'ssh 密钥对(私钥)' => publicKey,
      'agent' || 'ssh agent 转发' => agent,
      _ => password,
    };
  }
}

// ── CredentialKind（winssh-domain/src/credential.rs）──────────

/// 凭据分档。落库字符串：password/private_key/token。
enum CredentialKind {
  password,
  privateKey,
  token;

  static const List<CredentialKind> all = [password, privateKey, token];

  String get asStr => switch (this) {
        password => 'password',
        privateKey => 'private_key',
        token => 'token',
      };

  static CredentialKind fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'private_key' || 'privatekey' || 'key' => privateKey,
      'token' || 'secret' => token,
      _ => password,
    };
  }
}

// ── KeyAlgorithm（winssh-domain/src/credential.rs）────────────

/// 生成密钥对时能挑的算法。落库字符串：ed25519/rsa4096/ecdsa-p384。
enum KeyAlgorithm {
  ed25519,
  rsa4096,
  ecdsaP384;

  static const List<KeyAlgorithm> all = [ed25519, rsa4096, ecdsaP384];

  String get asStr => switch (this) {
        ed25519 => 'ed25519',
        rsa4096 => 'rsa4096',
        ecdsaP384 => 'ecdsa-p384',
      };

  /// 徽章与下拉上的算法名（不译）。
  String get badge => switch (this) {
        ed25519 => 'Ed25519',
        rsa4096 => 'RSA 4096',
        ecdsaP384 => 'ECDSA P-384',
      };

  static KeyAlgorithm fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'rsa4096' || 'rsa' || 'rsa 4096' => rsa4096,
      'ecdsa-p384' || 'ecdsa' || 'ecdsa p-384' => ecdsaP384,
      _ => ed25519,
    };
  }
}

// ── SnippetCategory（winssh-domain/src/snippet.rs）────────────

/// 命令片段的分类。落库字符串：docker/system/web/database/security/network/git。
enum SnippetCategory {
  docker,
  system,
  web,
  database,
  security,
  network,
  git;

  static const List<SnippetCategory> all = [
    docker, system, web, database, security, network, git,
  ];

  String get asStr => name;

  static SnippetCategory fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'system' => system,
      'web' || 'nginx' => web,
      'database' || 'db' => database,
      'security' => security,
      'network' => network,
      'git' => git,
      _ => docker,
    };
  }
}

// ── ForwardKind（winssh-domain/src/forward.rs）────────────────

/// 转发三档，对应 ssh -L / -R / -D。serde rename_all = "lowercase"。
enum ForwardKind {
  local,
  remote,
  dynamic;

  static const List<ForwardKind> all = [local, remote, dynamic];

  String get asStr => name;

  /// 需不需要填目标地址。动态转发不需要。
  bool get needsTarget => this != dynamic;

  /// 监听是不是在本机这一侧。remote 不是。
  bool get listensLocally => this != remote;

  static ForwardKind fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'remote' => remote,
      'dynamic' => dynamic,
      _ => local,
    };
  }
}

// ── ProxyMode（winssh-domain/src/proxy.rs）────────────────────

/// 主机代理选择。serde rename_all = "lowercase"。
enum ProxyMode {
  disabled,
  global,
  custom,
  easyTier,
  clash;

  static const List<ProxyMode> all = [
    disabled, global, custom, easyTier, clash,
  ];

  String get asStr => name;

  static ProxyMode fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    for (final m in all) {
      if (m.asStr == s) return m;
    }
    return global;
  }
}

// ── SftpLaunchMode（winssh-domain/src/settings/sftp.rs）────────

/// SFTP 通道开法。serde rename_all = "snake_case"。
enum SftpLaunchMode {
  subsystem,
  sudo,
  custom;

  static const List<SftpLaunchMode> all = [subsystem, sudo, custom];

  String get asStr => name;

  static SftpLaunchMode fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'sudo' => sudo,
      'custom' => custom,
      _ => subsystem,
    };
  }
}

// ── FtpSecurity（winssh-domain/src/settings/ftp.rs）───────────

/// FTP 加密方式。serde rename_all = "snake_case"。
enum FtpSecurity {
  plain,
  explicit,
  implicit;

  static const List<FtpSecurity> all = [plain, explicit, implicit];

  String get asStr => name;

  bool get isSecure => this != plain;

  int get defaultPort => switch (this) {
        implicit => 990,
        plain || explicit => 21,
      };

  String get label => switch (this) {
        plain => 'FTP',
        explicit || implicit => 'FTPS',
      };

  static FtpSecurity fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'explicit' => explicit,
      'implicit' => implicit,
      _ => plain,
    };
  }
}

// ── S3Addressing（winssh-domain/src/settings/s3.rs）───────────

/// S3 寻址风格。serde rename_all = "snake_case"。
enum S3Addressing {
  auto,
  path,
  virtualHost;

  static const List<S3Addressing> all = [auto, path, virtualHost];

  String get asStr => name;

  static S3Addressing fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'path' => path,
      'virtual_host' || 'virtualhost' => virtualHost,
      _ => auto,
    };
  }
}

// ── WebdavAuthMode（winssh-domain/src/settings/webdav.rs）─────

/// WebDAV 认证方式。serde rename_all = "snake_case"。
enum WebdavAuthMode {
  auto,
  basic,
  digest;

  static const List<WebdavAuthMode> all = [auto, basic, digest];

  String get asStr => name;

  static WebdavAuthMode fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'basic' => basic,
      'digest' => digest,
      _ => auto,
    };
  }
}

// ── VncColorDepth（winssh-domain/src/settings/vnc.rs）─────────

/// VNC 颜色深度。serde rename_all = "lowercase"。
enum VncColorDepth {
  true32,
  high16,
  indexed8;

  static const List<VncColorDepth> all = [true32, high16, indexed8];

  String get asStr => name;

  int get bytesPerPixel => switch (this) {
        true32 => 4,
        high16 => 2,
        indexed8 => 1,
      };

  static VncColorDepth fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'high16' => high16,
      'indexed8' => indexed8,
      _ => true32,
    };
  }
}

// ── VncEncodingChoice（winssh-domain/src/settings/vnc.rs）─────

/// VNC 编码策略。serde rename_all = "lowercase"。
enum VncEncodingChoice {
  adaptive,
  highCompression,
  compatibility;

  static const List<VncEncodingChoice> all = [
    adaptive, highCompression, compatibility,
  ];

  String get asStr => name;

  static VncEncodingChoice fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'high_compression' || 'highcompression' => highCompression,
      'compatibility' => compatibility,
      _ => adaptive,
    };
  }
}

// ── VncFrameRate（winssh-domain/src/settings/vnc.rs）──────────

/// VNC 刷新上限。serde rename_all = "lowercase"。
enum VncFrameRate {
  fifteen,
  thirty,
  sixty;

  static const List<VncFrameRate> all = [fifteen, thirty, sixty];

  String get asStr => name;

  int get intervalMs => switch (this) {
        fifteen => 66,
        thirty => 33,
        sixty => 16,
      };

  static VncFrameRate fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'fifteen' => fifteen,
      'sixty' => sixty,
      _ => thirty,
    };
  }
}

// ── VncProtocolVersion（winssh-domain/src/settings/vnc.rs）────

/// VNC 版本协商上限。serde rename_all = "lowercase"。
enum VncProtocolVersion {
  rfb38,
  rfb37,
  rfb33;

  static const List<VncProtocolVersion> all = [rfb38, rfb37, rfb33];

  String get asStr => name;

  String get label => switch (this) {
        rfb38 => '3.8',
        rfb37 => '3.7',
        rfb33 => '3.3',
      };

  static VncProtocolVersion fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'rfb37' => rfb37,
      'rfb33' => rfb33,
      _ => rfb38,
    };
  }
}

// ── VncClipboardCharset（winssh-domain/src/settings/vnc.rs）───

/// VNC 经典剪贴板字符集。serde rename_all = "lowercase"。
enum VncClipboardCharset {
  auto,
  utf8,
  gbk,
  big5,
  shiftJis,
  eucKr,
  latin1;

  static const List<VncClipboardCharset> all = [
    auto, utf8, gbk, big5, shiftJis, eucKr, latin1,
  ];

  String get asStr => switch (this) {
        utf8 => 'utf8',
        shiftJis => 'shift_jis',
        eucKr => 'euc_kr',
        _ => name,
      };

  static VncClipboardCharset fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    for (final v in all) {
      if (v.asStr == s) return v;
    }
    return auto;
  }
}

// ── RdpSecurity（winssh-domain/src/settings/rdp.rs）───────────

/// RDP 安全档。serde rename_all = "lowercase"。
enum RdpSecurity {
  auto,
  tlsOnly,
  nlaRequired;

  static const List<RdpSecurity> all = [auto, tlsOnly, nlaRequired];

  String get asStr => name;

  bool get enableTls => this != nlaRequired;
  bool get enableCredssp => this != tlsOnly;

  static RdpSecurity fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'tls_only' || 'tlsonly' => tlsOnly,
      'nla_required' || 'nlarequired' => nlaRequired,
      _ => auto,
    };
  }
}

// ── RdpColorDepth（winssh-domain/src/settings/rdp.rs）─────────

/// RDP 色深。serde rename_all = "lowercase"。
enum RdpColorDepth {
  true32,
  high16;

  static const List<RdpColorDepth> all = [true32, high16];

  String get asStr => name;

  int get bitmapDepth => switch (this) {
        true32 => 32,
        high16 => 16,
      };

  static RdpColorDepth fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'high16' => high16,
      _ => true32,
    };
  }
}

// ── RdpPerformance（winssh-domain/src/settings/rdp.rs）────────

/// RDP 性能档。serde rename_all = "lowercase"。
enum RdpPerformance {
  lan,
  balanced,
  wan;

  static const List<RdpPerformance> all = [lan, balanced, wan];

  String get asStr => name;

  static RdpPerformance fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'lan' => lan,
      'wan' => wan,
      _ => balanced,
    };
  }
}

// ── SerialBaud（winssh-domain/src/settings/serial.rs）─────────

/// 波特率。serde rename_all = "lowercase"。
enum SerialBaud {
  b300,
  b1200,
  b2400,
  b4800,
  b9600,
  b19200,
  b38400,
  b57600,
  b115200,
  b230400,
  b460800,
  b921600;

  static const List<SerialBaud> all = [
    b300, b1200, b2400, b4800, b9600, b19200, b38400,
    b57600, b115200, b230400, b460800, b921600,
  ];

  String get asStr => name;

  int get rate => switch (this) {
        b300 => 300,
        b1200 => 1200,
        b2400 => 2400,
        b4800 => 4800,
        b9600 => 9600,
        b19200 => 19200,
        b38400 => 38400,
        b57600 => 57600,
        b115200 => 115200,
        b230400 => 230400,
        b460800 => 460800,
        b921600 => 921600,
      };

  static SerialBaud fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    for (final v in all) {
      if (v.asStr == s) return v;
    }
    return b115200;
  }
}

// ── SerialDataBits / SerialParity / SerialStopBits / SerialFlowControl / SerialLineState ──

/// 数据位。serde rename_all = "lowercase"。
enum SerialDataBits {
  five,
  six,
  seven,
  eight;

  static const List<SerialDataBits> all = [five, six, seven, eight];

  String get asStr => name;

  int get bits => switch (this) {
        five => 5, six => 6, seven => 7, eight => 8,
      };

  static SerialDataBits fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'five' => five, 'six' => six, 'seven' => seven, _ => eight,
    };
  }
}

/// 校验位。serde rename_all = "lowercase"。
enum SerialParity {
  none,
  odd,
  even;

  static const List<SerialParity> all = [none, odd, even];

  String get asStr => name;

  String get abbr => switch (this) {
        none => 'N', odd => 'O', even => 'E',
      };

  static SerialParity fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'odd' => odd, 'even' => even, _ => none,
    };
  }
}

/// 停止位。serde rename_all = "lowercase"。
enum SerialStopBits {
  one,
  two;

  static const List<SerialStopBits> all = [one, two];

  String get asStr => name;

  static SerialStopBits fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'two' => two, _ => one,
    };
  }
}

/// 流控。serde rename_all = "lowercase"。
enum SerialFlowControl {
  none,
  software,
  hardware;

  static const List<SerialFlowControl> all = [none, software, hardware];

  String get asStr => name;

  static SerialFlowControl fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'software' => software, 'hardware' => hardware, _ => none,
    };
  }
}

/// 信号线处置（DTR / RTS）。serde rename_all = "lowercase"。
///
/// Dart 关键字 `default` 与 `assert` 分别用 `default$` 与 `assert$` 规避；
/// 序列化时写 'default' / 'assert'（与桌面端一致）。
enum SerialLineState {
  default$,
  assert$,
  clear;

  static const List<SerialLineState> all = [default$, assert$, clear];

  String get asStr => switch (this) {
        default$ => 'default',
        assert$ => 'assert',
        clear => 'clear',
      };

  /// 是否为出厂档（不动）。
  bool get isDefault => this == default$;

  /// 要显式设置时的电平；出厂档没有电平可言。
  bool? get level => switch (this) {
        default$ => null,
        assert$ => true,
        clear => false,
      };

  static SerialLineState fromIndex(int i) =>
      (i >= 0 && i < all.length) ? all[i] : default$;

  static SerialLineState fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'assert' => assert$,
      'clear' => clear,
      _ => default$,
    };
  }
}

// ── EasyTierAccess（winssh-domain/src/settings/easytier.rs）───

/// 本机怎么接进 EasyTier 网。serde rename_all = "lowercase"。
enum EasyTierAccess {
  socks5,
  tun;

  static const List<EasyTierAccess> all = [socks5, tun];

  String get asStr => name;

  static EasyTierAccess fromIndex(int i) =>
      (i >= 0 && i < all.length) ? all[i] : socks5;

  static EasyTierAccess fromStrOrDefault(String raw) {
    final s = raw.trim().toLowerCase();
    return switch (s) {
      'tun' => tun, _ => socks5,
    };
  }
}
