/// 数据层一致性测试：验证 Dart 侧领域模型与桌面端 `winssh-domain` /
/// `winssh-db` 的序列化口径逐字对齐。
///
/// 这些测试覆盖：
/// - 枚举字符串口径（落库 / 读回 / 历史写法容忍）
/// - JSON 列编解码（空串 = 出厂档；字段名 snake_case；往返一致）
/// - SQL 行映射（fromRow / toRow 往返不丢字段）
/// - 未知列原样保留（passthrough 策略）
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/db/host_record.dart';
import 'package:winssh/db/rows.dart';
import 'package:winssh/db/schema.dart';

void main() {
  // ════════════════════════════════════════════════════════════════
  // 枚举字符串口径
  // ════════════════════════════════════════════════════════════════

  group('HostKind', () {
    test('落库字符串与桌面端一致', () {
      expect(HostKind.ssh.asStr, 'ssh');
      expect(HostKind.sftp.asStr, 'sftp');
      expect(HostKind.ftp.asStr, 'ftp');
      expect(HostKind.s3.asStr, 's3');
      expect(HostKind.webdav.asStr, 'webdav');
      expect(HostKind.vnc.asStr, 'vnc');
      expect(HostKind.rdp.asStr, 'rdp');
      expect(HostKind.telnet.asStr, 'telnet');
      expect(HostKind.serial.asStr, 'serial');
      expect(HostKind.easyTier.asStr, 'easytier');
    });

    test('fromStrOrDefault 回读', () {
      expect(HostKind.fromStrOrDefault('ssh'), HostKind.ssh);
      expect(HostKind.fromStrOrDefault('SFTP'), HostKind.sftp);
      expect(HostKind.fromStrOrDefault('unknown'), HostKind.ssh);
    });

    test('惯例端口', () {
      expect(HostKind.ssh.defaultPort, 22);
      expect(HostKind.ftp.defaultPort, 21);
      expect(HostKind.vnc.defaultPort, 5900);
      expect(HostKind.rdp.defaultPort, 3389);
      expect(HostKind.telnet.defaultPort, 23);
      expect(HostKind.s3.defaultPort, 0);
      expect(HostKind.serial.defaultPort, 0);
    });
  });

  group('AuthMethod', () {
    test('落库字符串', () {
      expect(AuthMethod.password.asStr, 'password');
      expect(AuthMethod.publicKey.asStr, 'key');
      expect(AuthMethod.agent.asStr, 'agent');
    });

    test('容忍历史写法', () {
      expect(AuthMethod.fromStrOrDefault('key'), AuthMethod.publicKey);
      expect(AuthMethod.fromStrOrDefault('publickey'), AuthMethod.publicKey);
      expect(AuthMethod.fromStrOrDefault('privatekey'), AuthMethod.publicKey);
      expect(AuthMethod.fromStrOrDefault('ssh 密钥对(私钥)'), AuthMethod.publicKey);
      expect(AuthMethod.fromStrOrDefault('agent'), AuthMethod.agent);
      expect(AuthMethod.fromStrOrDefault('ssh agent 转发'), AuthMethod.agent);
      expect(AuthMethod.fromStrOrDefault(''), AuthMethod.password);
    });
  });

  group('CredentialKind', () {
    test('落库字符串', () {
      expect(CredentialKind.password.asStr, 'password');
      expect(CredentialKind.privateKey.asStr, 'private_key');
      expect(CredentialKind.token.asStr, 'token');
    });

    test('容忍别名', () {
      expect(CredentialKind.fromStrOrDefault('key'), CredentialKind.privateKey);
      expect(CredentialKind.fromStrOrDefault('secret'), CredentialKind.token);
    });
  });

  group('KeyAlgorithm', () {
    test('落库字符串', () {
      expect(KeyAlgorithm.ed25519.asStr, 'ed25519');
      expect(KeyAlgorithm.rsa4096.asStr, 'rsa4096');
      expect(KeyAlgorithm.ecdsaP384.asStr, 'ecdsa-p384');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // JSON 列编解码
  // ════════════════════════════════════════════════════════════════

  group('PortForward 编解码', () {
    test('空列表编成空串（不是 [])', () {
      expect(encodeForwards([]), '');
    });

    test('往返一致', () {
      final forwards = [
        PortForward(
          id: 'fwd-1',
          name: 'PG',
          kind: ForwardKind.local,
          listenPort: 5432,
          targetHost: '10.0.4.15',
          targetPort: 5432,
        ),
        PortForward(
          id: 'fwd-2',
          name: 'SOCKS',
          kind: ForwardKind.dynamic,
          listenPort: 1080,
        ),
      ];
      final encoded = encodeForwards(forwards);
      final decoded = decodeForwards(encoded);
      expect(decoded.length, 2);
      expect(decoded[0].id, 'fwd-1');
      expect(decoded[0].kind, ForwardKind.local);
      expect(decoded[0].listenPort, 5432);
      expect(decoded[1].kind, ForwardKind.dynamic);
      expect(decoded[1].targetEndpoint, isNull);
    });

    test('坏 JSON 返回空列表', () {
      expect(decodeForwards('{broken'), []);
    });

    test('空串返回空列表', () {
      expect(decodeForwards(''), []);
    });

    test('字段名 snake_case 与桌面 serde 一致', () {
      final fwd = PortForward(
        id: 'fwd-x',
        name: 'Test',
        kind: ForwardKind.remote,
        bindAddress: '0.0.0.0',
        listenPort: 8080,
        targetHost: 'localhost',
        targetPort: 3000,
        enabled: false,
        description: 'desc',
      );
      // 手动检查 JSON 字段名
      final json = fwd.toJson();
      expect(json['type'], 'remote'); // serde rename = "type"
      expect(json['bind_address'], '0.0.0.0');
      expect(json['listen_port'], 8080);
      expect(json['target_host'], 'localhost');
      expect(json['target_port'], 3000);
      expect(json['enabled'], false);
    });
  });

  group('HostProxy 编解码', () {
    test('出厂档写空串', () {
      expect(encodeHostProxy(HostProxy.defaultValue), '');
    });

    test('往返一致', () {
      final proxy = HostProxy(
        mode: ProxyMode.custom,
        config: const ProxyConfig(
          host: 'proxy.example.com',
          port: 1080,
          username: 'user',
          password: 'pass',
        ),
      );
      final encoded = encodeHostProxy(proxy);
      expect(encoded, isNotEmpty);
      final decoded = decodeHostProxy(encoded);
      expect(decoded.mode, ProxyMode.custom);
      expect(decoded.config.host, 'proxy.example.com');
      expect(decoded.config.port, 1080);
      expect(decoded.config.username, 'user');
      expect(decoded.config.password, 'pass');
    });

    test('坏 JSON 返回出厂档', () {
      expect(decodeHostProxy('{broken'), HostProxy.defaultValue);
    });
  });

  group('Settings 编解码', () {
    test('SftpSettings 出厂档写空串', () {
      expect(encodeSftpSettings(SftpSettings.defaultValue), '');
    });

    test('SftpSettings 往返', () {
      final s = SftpSettings(
        mode: SftpLaunchMode.sudo,
        runAs: 'root',
        command: '/usr/libexec/sftp-server',
      );
      final encoded = encodeSftpSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeSftpSettings(encoded);
      expect(decoded.mode, SftpLaunchMode.sudo);
      expect(decoded.runAs, 'root');
      expect(decoded.command, '/usr/libexec/sftp-server');
    });

    test('VncSettings 出厂档写空串', () {
      expect(encodeVncSettings(VncSettings.defaultValue), '');
    });

    test('VncSettings 往返', () {
      final s = VncSettings(
        colorDepth: VncColorDepth.high16,
        frameRate: VncFrameRate.fifteen,
        share: false,
      );
      final encoded = encodeVncSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeVncSettings(encoded);
      expect(decoded.colorDepth, VncColorDepth.high16);
      expect(decoded.frameRate, VncFrameRate.fifteen);
      expect(decoded.share, false);
    });

    test('VncSettings Tight+16位 → effectiveEncoding 退回 adaptive', () {
      const s = VncSettings(
        encoding: VncEncodingChoice.highCompression,
        colorDepth: VncColorDepth.high16,
      );
      expect(s.effectiveEncoding, VncEncodingChoice.adaptive);
    });

    test('RdpSettings 出厂档写空串', () {
      expect(encodeRdpSettings(RdpSettings.defaultValue), '');
    });

    test('RdpSettings 往返', () {
      final s = RdpSettings(
        security: RdpSecurity.nlaRequired,
        colorDepth: RdpColorDepth.high16,
        performance: RdpPerformance.wan,
        clipboard: false,
        domain: 'CORP',
      );
      final encoded = encodeRdpSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeRdpSettings(encoded);
      expect(decoded.security, RdpSecurity.nlaRequired);
      expect(decoded.colorDepth, RdpColorDepth.high16);
      expect(decoded.performance, RdpPerformance.wan);
      expect(decoded.clipboard, false);
      expect(decoded.domain, 'CORP');
    });

    test('SerialSettings 出厂档写空串', () {
      expect(encodeSerialSettings(SerialSettings.defaultValue), '');
    });

    test('SerialSettings 往返', () {
      const s = SerialSettings(
        baud: SerialBaud.b9600,
        dataBits: SerialDataBits.seven,
        parity: SerialParity.even,
        stopBits: SerialStopBits.two,
        flowControl: SerialFlowControl.hardware,
        localEcho: true,
      );
      final encoded = encodeSerialSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeSerialSettings(encoded);
      expect(decoded.baud, SerialBaud.b9600);
      expect(decoded.dataBits, SerialDataBits.seven);
      expect(decoded.parity, SerialParity.even);
      expect(decoded.stopBits, SerialStopBits.two);
      expect(decoded.flowControl, SerialFlowControl.hardware);
      expect(decoded.localEcho, true);
    });

    test('SerialSettings summary', () {
      const s = SerialSettings();
      expect(s.summary, '115200 8N1');
      const s2 = SerialSettings(flowControl: SerialFlowControl.hardware);
      expect(s2.summary.contains('RTS/CTS'), true);
    });

    test('EasyTierSettings 出厂档写空串', () {
      expect(encodeEasyTierSettings(EasyTierSettings.defaultValue), '');
    });

    test('EasyTierSettings 往返', () {
      final s = EasyTierSettings(
        peers: ['tcp://1.2.3.4:11010'],
        ipv4: '10.144.144.10/24',
        nodeName: 'my-node',
        listen: true,
        latencyFirst: true,
      );
      final encoded = encodeEasyTierSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeEasyTierSettings(encoded);
      expect(decoded.peers, ['tcp://1.2.3.4:11010']);
      expect(decoded.ipv4, '10.144.144.10/24');
      expect(decoded.nodeName, 'my-node');
      expect(decoded.listen, true);
      expect(decoded.latencyFirst, true);
    });

    test('S3Settings 出厂档写空串', () {
      expect(encodeS3Settings(S3Settings.defaultValue), '');
    });

    test('S3Settings 往返（snake_case 与桌面端 serde 对齐）', () {
      const s = S3Settings(
        preset: 'aws',
        bucket: 'my-bucket',
        region: 'us-east-1',
        addressing: S3Addressing.virtualHost,
      );
      expect(S3Addressing.virtualHost.asStr, 'virtual_host');
      final encoded = encodeS3Settings(s);
      expect(encoded, isNotEmpty);
      expect(encoded, contains('"addressing":"virtual_host"'));
      final decoded = decodeS3Settings(encoded);
      expect(decoded.preset, 'aws');
      expect(decoded.bucket, 'my-bucket');
      expect(decoded.region, 'us-east-1');
      expect(decoded.addressing, S3Addressing.virtualHost);
    });

    test('FtpSettings 出厂档写空串', () {
      expect(encodeFtpSettings(FtpSettings.defaultValue), '');
    });

    test('FtpSettings 往返', () {
      const s = FtpSettings(security: FtpSecurity.implicit);
      final encoded = encodeFtpSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeFtpSettings(encoded);
      expect(decoded.security, FtpSecurity.implicit);
    });

    test('WebdavSettings 出厂档写空串', () {
      expect(encodeWebdavSettings(WebdavSettings.defaultValue), '');
    });

    test('WebdavSettings 往返', () {
      const s = WebdavSettings(
        auth: WebdavAuthMode.digest,
        root: '/dav',
        allowInvalidCerts: true,
      );
      final encoded = encodeWebdavSettings(s);
      expect(encoded, isNotEmpty);
      final decoded = decodeWebdavSettings(encoded);
      expect(decoded.auth, WebdavAuthMode.digest);
      expect(decoded.root, '/dav');
      expect(decoded.allowInvalidCerts, true);
    });
  });

  group('Tags / Favorites 编解码', () {
    test('空列表编成空串', () {
      expect(encodeTags([]), '');
      expect(encodeFavorites([]), '');
    });

    test('往返一致', () {
      final tags = ['生产', 'k8s', '数据库'];
      final encoded = encodeTags(tags);
      expect(encoded, '["生产","k8s","数据库"]');
      expect(decodeTags(encoded), tags);
    });

    test('坏 JSON 返回空列表', () {
      expect(decodeTags('{broken'), []);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // SQL 行映射
  // ════════════════════════════════════════════════════════════════

  group('HostRecord SQL 行映射', () {
    test('fromRow / toRow 往返一致', () {
      final row = {
        'id': 'host-1',
        'group_id': 1,
        'name': 'web-01',
        'user': 'root',
        'hostname': '10.0.1.11',
        'port': 22,
        'platform': 'Ubuntu 24.04',
        'sort_order': 5,
        'kind': 'ssh',
        'auth_method': 'key',
        'password': '',
        'key_content': '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
        'key_passphrase': 'secret',
        'jump_host_id': null,
        'monitor_interval_secs': 5,
        'status_interval_secs': 10,
        'forwards':
            '[{"id":"fwd-1","name":"PG","type":"local",'
            '"bind_address":"127.0.0.1","listen_port":5432,'
            '"target_host":"10.0.4.15","target_port":5432,'
            '"enabled":true,"description":""}]',
        'tags': '["生产"]',
        'proxy': '',
        'vnc_settings': '',
        'rdp_settings': '',
        'serial_settings': '',
        'easytier_settings': '',
        's3_settings': '',
        'ftp_settings': '',
        'webdav_settings': '',
        'shell_integration': 1,
        'favorites': '["/var/log","/etc"]',
        'sftp_settings': '',
        'terminal_scheme': 'dracula',
      };

      final record = HostRecord.fromRow(row);
      expect(record.id, 'host-1');
      expect(record.name, 'web-01');
      expect(record.kind, HostKind.ssh);
      expect(record.authMethod, AuthMethod.publicKey);
      expect(record.keyContent, startsWith('-----BEGIN'));
      expect(record.keyPassphrase, 'secret');
      expect(record.monitorIntervalSecs, 5);
      expect(record.statusIntervalSecs, 10);
      expect(record.forwards.length, 1);
      expect(record.forwards[0].id, 'fwd-1');
      expect(record.forwards[0].kind, ForwardKind.local);
      expect(record.forwards[0].listenPort, 5432);
      expect(record.tags, ['生产']);
      expect(record.proxy.mode, ProxyMode.global);
      expect(record.shellIntegration, true);
      expect(record.favorites, ['/var/log', '/etc']);
      expect(record.terminalScheme, 'dracula');

      // toRow 往返
      final outRow = record.toRow();
      expect(outRow['id'], 'host-1');
      expect(outRow['kind'], 'ssh');
      expect(outRow['auth_method'], 'key');
      expect(outRow['shell_integration'], 1);
      expect(outRow['forwards'], row['forwards']);
      expect(outRow['tags'], '["生产"]');
      expect(outRow['favorites'], '["/var/log","/etc"]');
      expect(outRow['terminal_scheme'], 'dracula');
    });

    test('未知列进 passthrough', () {
      final row = {
        'id': 'host-x',
        'name': 'test',
        'user': 'root',
        'hostname': '1.2.3.4',
        'port': 22,
        'future_column': 'some-value',
      };
      final record = HostRecord.fromRow(row);
      expect(record.passthrough['future_column'], 'some-value');
      // passthrough 在 toRow 中保留
      final outRow = record.toRow();
      expect(outRow['future_column'], 'some-value');
    });

    test('空 JSON 列读回出厂档', () {
      final row = {
        'id': 'h',
        'name': 'n',
        'user': 'u',
        'hostname': 'host',
        'port': 22,
        'forwards': '',
        'proxy': '',
        'vnc_settings': '',
        'tags': '',
        'favorites': '',
      };
      final record = HostRecord.fromRow(row);
      expect(record.forwards, isEmpty);
      expect(record.tags, isEmpty);
      expect(record.proxy.mode, ProxyMode.global);
      expect(record.vncSettings, VncSettings.defaultValue);
      expect(record.favorites, isEmpty);
    });

    test('address 格式', () {
      final ssh = HostRecord(
        id: '1',
        user: 'root',
        hostname: '10.0.1.1',
        port: 22,
      );
      expect(ssh.address, 'root@10.0.1.1');

      final customPort = HostRecord(
        id: '2',
        user: 'admin',
        hostname: '10.0.1.1',
        port: 2222,
      );
      expect(customPort.address, 'admin@10.0.1.1:2222');

      final serial = HostRecord(
        id: '3',
        kind: HostKind.serial,
        hostname: '/dev/ttyUSB0',
      );
      expect(serial.address, '/dev/ttyUSB0');
    });
  });

  group('CredentialRow SQL 行映射', () {
    test('fromRow / toRow 往返', () {
      final row = {
        'id': 'cred-1',
        'name': 'Production Root',
        'kind': 'private_key',
        'category': '数据库',
        'username': 'root',
        'password': '',
        'algorithm': 'ed25519',
        'public_key': 'ssh-ed25519 AAAA...',
        'private_key': '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
        'passphrase': '',
        'fingerprint': 'SHA256:abc123',
        'token': '',
        'tags': '["prod"]',
        'notes': 'main key',
        'favorite': 1,
        'created_at': '2026-01-01 00:00:00',
        'updated_at': '2026-01-02 00:00:00',
      };
      final cred = CredentialRow.fromRow(row);
      expect(cred.id, 'cred-1');
      expect(cred.kind, CredentialKind.privateKey);
      expect(cred.category, '数据库');
      expect(cred.algorithm, KeyAlgorithm.ed25519);
      expect(cred.fingerprint, 'SHA256:abc123');
      expect(cred.tags, ['prod']);
      expect(cred.favorite, true);
      expect(cred.secret, startsWith('-----BEGIN'));

      final outRow = cred.toRow();
      expect(outRow['kind'], 'private_key');
      expect(outRow['algorithm'], 'ed25519');
      expect(outRow['favorite'], 1);
      expect(outRow['tags'], '["prod"]');
    });
  });

  group('TrustedHostRow SQL 行映射', () {
    test('fromRow / toRow 往返', () {
      final row = {
        'id': 'th-1',
        'hostname': '10.0.1.11',
        'port': 22,
        'key_type': 'ssh-ed25519',
        'fingerprint': 'SHA256:xyz',
        'created_at': '2026-01-01 00:00:00',
        'last_seen': '2026-01-02 00:00:00',
      };
      final th = TrustedHostRow.fromRow(row);
      expect(th.hostname, '10.0.1.11');
      expect(th.port, 22);
      expect(th.keyType, 'ssh-ed25519');
      expect(th.fingerprint, 'SHA256:xyz');

      final outRow = th.toRow();
      expect(outRow['hostname'], '10.0.1.11');
      expect(outRow['port'], 22);
    });
  });

  group('CommandHistoryRow', () {
    test('exit_code 可空', () {
      final rowWithCode = {
        'id': '1',
        'host_id': 'h',
        'command': 'ls',
        'exit_code': 0,
        'created_at': '',
      };
      final rowWithoutCode = {
        'id': '2',
        'host_id': 'h',
        'command': 'ls',
        'exit_code': null,
        'created_at': '',
      };
      expect(CommandHistoryRow.fromRow(rowWithCode).succeeded, true);
      expect(CommandHistoryRow.fromRow(rowWithoutCode).succeeded, null);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // Schema 完整性
  // ════════════════════════════════════════════════════════════════

  group('Schema 镜像', () {
    test('建表语句覆盖所有 13 张表', () {
      // 桌面端 SCHEMA 数组有 13 条（含索引）。
      expect(schemaStatements.length, 13);
    });

    test('迁移语句覆盖所有 36 条', () {
      // 桌面端 MIGRATIONS 数组有 36 条。
      expect(migrationStatements.length, 36);
    });

    test('所有建表语句都是 IF NOT EXISTS（幂等）', () {
      for (final s in schemaStatements) {
        expect(s.contains('IF NOT EXISTS'), true, reason: '建表语句必须幂等: $s');
      }
    });

    test('所有迁移语句都是 ADD COLUMN', () {
      for (final s in migrationStatements) {
        expect(s.contains('ADD COLUMN'), true, reason: '迁移必须是 ADD COLUMN: $s');
      }
    });

    test('duplicate column name 检测', () {
      expect(isDuplicateColumnError('duplicate column name: kind'), true);
      expect(isDuplicateColumnError('syntax error'), false);
    });

    test('hosts 表包含所有列', () {
      final hostsSchema = schemaStatements.firstWhere(
        (s) => s.startsWith('CREATE TABLE IF NOT EXISTS hosts'),
      );
      // 检查关键列名都在
      for (final col in [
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
      ]) {
        expect(hostsSchema.contains(col), true, reason: '缺少列: $col');
      }
    });
  });
}
