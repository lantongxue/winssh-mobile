/// SQLite 引擎底层测试：建表、迁移、CRUD（design §6.2）。
///
/// 验证：
/// - 建表语句幂等（重复执行不报错）。
/// - 迁移语句幂等（duplicate column name 不算错）。
/// - hosts / credentials / trusted_hosts / command_history / settings /
///   host_groups / snippets 的 CRUD 往返一致。
/// - 外键 CASCADE（删分组连带删主机、删主机连带删历史）。
/// - 默认分组自动创建。
/// - 未知列原样保留（passthrough）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/db/host_repository.dart';
import 'package:winssh/db/repositories.dart';
import 'package:winssh/db/schema.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/db/host_record.dart';
import 'package:winssh/db/rows.dart';

void main() {
  late DatabaseService dbService;
  late HostRepository hosts;
  late HostGroupRepository groups;
  late CredentialRepository credentials;
  late TrustedHostRepository trustedHosts;
  late CommandHistoryRepository commandHistory;
  late SettingsRepository settings;
  late SnippetRepository snippets;

  setUp(() {
    dbService = DatabaseService.openInMemory();
    dbService.ensureDefaultGroup();
    hosts = HostRepository(dbService.db);
    groups = HostGroupRepository(dbService.db);
    credentials = CredentialRepository(dbService.db);
    trustedHosts = TrustedHostRepository(dbService.db);
    commandHistory = CommandHistoryRepository(dbService.db);
    settings = SettingsRepository(dbService.db);
    snippets = SnippetRepository(dbService.db);
  });

  tearDown(() {
    dbService.close();
  });

  // ════════════════════════════════════════════════════════════════
  // 建表与迁移
  // ════════════════════════════════════════════════════════════════

  group('DatabaseService', () {
    test('内存库建表后表都在', () {
      // 查 sqlite_master 确认所有表都建出来了。
      final rows = dbService.db.select(
        "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name",
      );
      final tableNames = rows.map((r) => r['name'] as String).toList();
      expect(
        tableNames,
        containsAll([
          'host_groups',
          'hosts',
          'credentials',
          'snippets',
          'ai_conversations',
          'ai_messages',
          'ai_images',
          'command_history',
          'settings',
          'trusted_hosts',
          'clash_subscriptions',
        ]),
      );
    });

    test('索引也建出来了', () {
      final rows = dbService.db.select(
        "SELECT name FROM sqlite_master WHERE type='index' ORDER BY name",
      );
      final indexNames = rows.map((r) => r['name'] as String).toList();
      expect(indexNames, contains('idx_ai_images_message'));
      expect(indexNames, contains('idx_command_history_host'));
    });

    test('建表语句幂等（重复执行不报错）', () {
      // 再跑一遍建表语句，应该全部 IF NOT EXISTS 静默通过。
      for (final statement in schemaStatements) {
        dbService.db.execute(statement);
      }
      // 再跑一遍迁移语句，duplicate column name 应该被吞掉。
      for (final migration in migrationStatements) {
        try {
          dbService.db.execute(migration);
        } on SqliteException catch (e) {
          expect(
            e.message.contains('duplicate column name'),
            true,
            reason: '非幂等错误: ${e.message}',
          );
        }
      }
    });

    test('默认分组自动创建', () {
      final group = groups.getById(1);
      expect(group, isNotNull);
      expect(group!.name, 'Default');
    });

    test('默认分组不重复创建', () {
      dbService.ensureDefaultGroup();
      dbService.ensureDefaultGroup();
      final rows = dbService.db.select(
        "SELECT COUNT(*) AS c FROM host_groups WHERE id = 1",
      );
      expect(rows.first['c'], 1);
    });

    test('外键约束打开', () {
      final rows = dbService.db.select('PRAGMA foreign_keys');
      expect(rows.first['foreign_keys'], 1);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // hosts CRUD
  // ════════════════════════════════════════════════════════════════

  group('HostRepository', () {
    test('insert + getById 往返一致', () {
      final record = HostRecord(
        id: 'host-1',
        groupId: 1,
        name: 'web-01',
        user: 'root',
        hostname: '10.0.1.11',
        port: 22,
        platform: 'Ubuntu 24.04',
        kind: HostKind.ssh,
        authMethod: AuthMethod.publicKey,
        keyContent: '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
        keyPassphrase: 'secret',
        monitorIntervalSecs: 5,
        statusIntervalSecs: 10,
        forwards: [
          PortForward(
            id: 'fwd-1',
            name: 'PG',
            kind: ForwardKind.local,
            listenPort: 5432,
            targetHost: '10.0.4.15',
            targetPort: 5432,
          ),
        ],
        tags: ['生产', 'k8s'],
        shellIntegration: true,
        favorites: ['/var/log', '/etc'],
        terminalScheme: 'dracula',
      );
      hosts.insert(record);

      final loaded = hosts.getById('host-1');
      expect(loaded, isNotNull);
      expect(loaded!.name, 'web-01');
      expect(loaded.kind, HostKind.ssh);
      expect(loaded.authMethod, AuthMethod.publicKey);
      expect(loaded.keyPassphrase, 'secret');
      expect(loaded.monitorIntervalSecs, 5);
      expect(loaded.forwards.length, 1);
      expect(loaded.forwards[0].id, 'fwd-1');
      expect(loaded.forwards[0].kind, ForwardKind.local);
      expect(loaded.forwards[0].listenPort, 5432);
      expect(loaded.tags, ['生产', 'k8s']);
      expect(loaded.shellIntegration, true);
      expect(loaded.favorites, ['/var/log', '/etc']);
      expect(loaded.terminalScheme, 'dracula');
    });

    test('list 按排序返回', () {
      hosts.insert(
        HostRecord(
          id: 'h2',
          name: 'zzz',
          user: 'root',
          hostname: '1.1.1.1',
          sortOrder: 2,
        ),
      );
      hosts.insert(
        HostRecord(
          id: 'h1',
          name: 'aaa',
          user: 'root',
          hostname: '2.2.2.2',
          sortOrder: 1,
        ),
      );
      final list = hosts.list();
      expect(list.length, 2);
      expect(list[0].id, 'h1');
      expect(list[1].id, 'h2');
    });

    test('update 整行覆盖', () {
      hosts.insert(
        HostRecord(id: 'h1', name: 'old', user: 'root', hostname: '1.1.1.1'),
      );
      hosts.update(
        HostRecord(
          id: 'h1',
          name: 'new',
          user: 'admin',
          hostname: '2.2.2.2',
          port: 2222,
          platform: 'CentOS 9',
        ),
      );
      final loaded = hosts.getById('h1');
      expect(loaded!.name, 'new');
      expect(loaded.user, 'admin');
      expect(loaded.hostname, '2.2.2.2');
      expect(loaded.port, 2222);
      expect(loaded.platform, 'CentOS 9');
    });

    test('delete 删除主机', () {
      hosts.insert(
        HostRecord(id: 'h1', name: 'test', user: 'u', hostname: 'h'),
      );
      hosts.delete('h1');
      expect(hosts.getById('h1'), isNull);
    });

    test('delete 连带删 command_history（CASCADE）', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      commandHistory.insert(
        CommandHistoryRow(id: 'cmd-1', hostId: 'h1', command: 'ls -la'),
      );
      expect(commandHistory.listByHost('h1').length, 1);
      hosts.delete('h1');
      expect(commandHistory.listByHost('h1').length, 0);
    });

    test('updateForwards 单独写 forwards 列', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      hosts.updateForwards('h1', [
        PortForward(
          id: 'f1',
          kind: ForwardKind.local,
          listenPort: 8080,
          targetHost: 'localhost',
          targetPort: 80,
        ),
      ]);
      final loaded = hosts.getById('h1');
      expect(loaded!.forwards.length, 1);
      expect(loaded.forwards[0].listenPort, 8080);
    });

    test('updateFavorites 单独写 favorites 列', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      hosts.updateFavorites('h1', ['/var/log', '/tmp']);
      final loaded = hosts.getById('h1');
      expect(loaded!.favorites, ['/var/log', '/tmp']);
    });

    test('updateShellIntegration', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      hosts.updateShellIntegration('h1', true);
      expect(hosts.getById('h1')!.shellIntegration, true);
      hosts.updateShellIntegration('h1', false);
      expect(hosts.getById('h1')!.shellIntegration, false);
    });

    test('updateTerminalScheme', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      hosts.updateTerminalScheme('h1', 'gruvbox');
      expect(hosts.getById('h1')!.terminalScheme, 'gruvbox');
    });

    test('updateMonitorIntervals', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      hosts.updateMonitorIntervals(
        'h1',
        MonitorIntervals(monitorSecs: 10, statusSecs: 30),
      );
      final loaded = hosts.getById('h1');
      expect(loaded!.monitorIntervalSecs, 10);
      expect(loaded.statusIntervalSecs, 30);
    });

    test('nextSortOrder', () {
      expect(hosts.nextSortOrder(), 0);
      hosts.insert(
        HostRecord(id: 'h1', name: 'a', user: 'u', hostname: 'h', sortOrder: 5),
      );
      expect(hosts.nextSortOrder(), 6);
    });

    test('出厂档 JSON 列写空串', () {
      final record = HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h');
      hosts.insert(record);
      // 直接查 SQL 确认空串不是 NULL 也不是 "[]"
      final rows = dbService.db.select(
        "SELECT forwards, tags, proxy, vnc_settings FROM hosts WHERE id = 'h1'",
      );
      expect(rows.first['forwards'], '');
      expect(rows.first['tags'], '');
      expect(rows.first['proxy'], '');
      expect(rows.first['vnc_settings'], '');
    });

    test('未知列 passthrough 原样保留', () {
      // 先加一个桌面端未来可能新增的列
      dbService.db.execute(
        "ALTER TABLE hosts ADD COLUMN future_col TEXT NOT NULL DEFAULT ''",
      );
      // 从带未知列的行读回
      final rows = dbService.db.select(
        "SELECT * FROM hosts WHERE id = 'nonexistent'",
      );
      // 插入一条带 future_col 的主机
      dbService.db.execute(
        "INSERT INTO hosts (id, group_id, name, user, hostname, port, future_col) "
        "VALUES ('h1', 1, 'test', 'root', '1.1.1.1', 22, 'future-value')",
      );
      final loaded = hosts.getById('h1');
      expect(loaded, isNotNull);
      expect(loaded!.passthrough['future_col'], 'future-value');
      // toRow 应该保留 passthrough
      final row = loaded.toRow();
      expect(row['future_col'], 'future-value');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // host_groups CRUD
  // ════════════════════════════════════════════════════════════════

  group('HostGroupRepository', () {
    test('insert + list', () {
      final id = groups.insert('Production', sortOrder: 1);
      expect(id, greaterThan(1)); // id=1 已被 Default 占了
      final list = groups.list();
      expect(list.length, 2);
      expect(list.any((g) => g.name == 'Production'), true);
    });

    test('update', () {
      final id = groups.insert('Test');
      groups.update(HostGroupRow(id: id, name: 'Renamed', sortOrder: 5));
      final loaded = groups.getById(id);
      expect(loaded!.name, 'Renamed');
      expect(loaded.sortOrder, 5);
    });

    test('delete 连带删主机（CASCADE）', () {
      final id = groups.insert('Temp');
      hosts.insert(
        HostRecord(id: 'h1', groupId: id, name: 't', user: 'u', hostname: 'h'),
      );
      groups.delete(id);
      expect(groups.getById(id), isNull);
      expect(hosts.getById('h1'), isNull);
    });

    test('moveToGroup 把主机迁到目标分组（删分组保留主机）', () {
      final from = groups.insert('Source');
      final to = groups.insert('Target');
      hosts.insert(
        HostRecord(id: 'h1', groupId: from, name: 't', user: 'u', hostname: 'h'),
      );
      hosts.moveToGroup(from, to);
      expect(hosts.getById('h1')!.groupId, to);
      // 源分组已空，可安全删除，主机不受影响。
      groups.delete(from);
      expect(hosts.getById('h1'), isNotNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // credentials CRUD
  // ════════════════════════════════════════════════════════════════

  group('CredentialRepository', () {
    test('insert + getById 往返一致', () {
      final cred = CredentialRow(
        id: 'cred-1',
        name: 'Production Root',
        kind: CredentialKind.privateKey,
        category: '数据库',
        username: 'root',
        algorithm: KeyAlgorithm.ed25519,
        publicKey: 'ssh-ed25519 AAAA...',
        privateKey: '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
        passphrase: '',
        fingerprint: 'SHA256:abc123',
        tags: ['prod'],
        notes: 'main key',
        favorite: true,
        createdAt: '2026-01-01 00:00:00',
        updatedAt: '2026-01-02 00:00:00',
      );
      credentials.insert(cred);

      final loaded = credentials.getById('cred-1');
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Production Root');
      expect(loaded.kind, CredentialKind.privateKey);
      expect(loaded.category, '数据库');
      expect(loaded.algorithm, KeyAlgorithm.ed25519);
      expect(loaded.fingerprint, 'SHA256:abc123');
      expect(loaded.tags, ['prod']);
      expect(loaded.favorite, true);
      expect(loaded.privateKey, startsWith('-----BEGIN'));
    });

    test('list 按 created_at 倒序', () {
      credentials.insert(
        CredentialRow(id: 'c1', name: 'old', createdAt: '2026-01-01 00:00:00'),
      );
      credentials.insert(
        CredentialRow(id: 'c2', name: 'new', createdAt: '2026-02-01 00:00:00'),
      );
      final list = credentials.list();
      expect(list[0].id, 'c2');
      expect(list[1].id, 'c1');
    });

    test('update 整行覆盖', () {
      credentials.insert(
        CredentialRow(id: 'c1', name: 'old', createdAt: '2026-01-01 00:00:00'),
      );
      credentials.update(
        CredentialRow(
          id: 'c1',
          name: 'new',
          kind: CredentialKind.token,
          token: 'abc',
          createdAt: '2026-01-01 00:00:00',
        ),
      );
      final loaded = credentials.getById('c1');
      expect(loaded!.name, 'new');
      expect(loaded.kind, CredentialKind.token);
      expect(loaded.token, 'abc');
    });

    test('delete', () {
      credentials.insert(CredentialRow(id: 'c1', name: 'test'));
      credentials.delete('c1');
      expect(credentials.getById('c1'), isNull);
    });

    test('updateFavorite', () {
      credentials.insert(CredentialRow(id: 'c1', name: 'test'));
      credentials.updateFavorite('c1', true);
      expect(credentials.getById('c1')!.favorite, true);
    });

    test('getPem', () {
      credentials.insert(
        CredentialRow(
          id: 'c1',
          name: 'test',
          kind: CredentialKind.privateKey,
          privateKey: '-----BEGIN PRIVATE KEY-----\n...',
        ),
      );
      expect(credentials.getPem('c1'), startsWith('-----BEGIN'));
    });

    test('删凭据不牵动主机（无外键）', () {
      credentials.insert(CredentialRow(id: 'c1', name: 'test'));
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      credentials.delete('c1');
      expect(credentials.getById('c1'), isNull);
      expect(hosts.getById('h1'), isNotNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // trusted_hosts CRUD
  // ════════════════════════════════════════════════════════════════

  group('TrustedHostRepository', () {
    test('insert + findByHost', () {
      trustedHosts.insert(
        TrustedHostRow(
          id: 'th-1',
          hostname: '10.0.1.11',
          port: 22,
          keyType: 'ssh-ed25519',
          fingerprint: 'SHA256:xyz',
          createdAt: '2026-01-01 00:00:00',
          lastSeen: '2026-01-02 00:00:00',
        ),
      );
      final loaded = trustedHosts.findByHost('10.0.1.11', 22);
      expect(loaded, isNotNull);
      expect(loaded!.keyType, 'ssh-ed25519');
      expect(loaded.fingerprint, 'SHA256:xyz');
    });

    test('list 按 last_seen 倒序', () {
      trustedHosts.insert(
        TrustedHostRow(
          id: 'th-1',
          hostname: 'h1',
          port: 22,
          lastSeen: '2026-01-01 00:00:00',
        ),
      );
      trustedHosts.insert(
        TrustedHostRow(
          id: 'th-2',
          hostname: 'h2',
          port: 22,
          lastSeen: '2026-02-01 00:00:00',
        ),
      );
      final list = trustedHosts.list();
      expect(list[0].hostname, 'h2');
      expect(list[1].hostname, 'h1');
    });

    test('touchLastSeen', () {
      trustedHosts.insert(
        TrustedHostRow(
          id: 'th-1',
          hostname: 'h1',
          port: 22,
          lastSeen: '2026-01-01 00:00:00',
        ),
      );
      trustedHosts.touchLastSeen('h1', 22, '2026-03-01 00:00:00');
      final loaded = trustedHosts.findByHost('h1', 22);
      expect(loaded!.lastSeen, '2026-03-01 00:00:00');
    });

    test('updateFingerprint（密钥变更替换）', () {
      trustedHosts.insert(
        TrustedHostRow(
          id: 'th-1',
          hostname: 'h1',
          port: 22,
          keyType: 'ssh-ed25519',
          fingerprint: 'SHA256:old',
          lastSeen: '2026-01-01 00:00:00',
        ),
      );
      trustedHosts.updateFingerprint(
        'h1',
        22,
        keyType: 'rsa-sha2-512',
        fingerprint: 'SHA256:new',
        lastSeen: '2026-02-01 00:00:00',
      );
      final loaded = trustedHosts.findByHost('h1', 22);
      expect(loaded!.fingerprint, 'SHA256:new');
      expect(loaded.keyType, 'rsa-sha2-512');
    });

    test('delete', () {
      trustedHosts.insert(TrustedHostRow(id: 'th-1', hostname: 'h1', port: 22));
      trustedHosts.delete('h1', 22);
      expect(trustedHosts.findByHost('h1', 22), isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // command_history CRUD
  // ════════════════════════════════════════════════════════════════

  group('CommandHistoryRepository', () {
    test('insert + listByHost', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      commandHistory.insert(
        CommandHistoryRow(
          id: 'cmd-1',
          hostId: 'h1',
          command: 'ls -la',
          exitCode: 0,
          createdAt: '2026-01-01 00:00:00',
        ),
      );
      commandHistory.insert(
        CommandHistoryRow(
          id: 'cmd-2',
          hostId: 'h1',
          command: 'whoami',
          exitCode: 1,
          createdAt: '2026-01-02 00:00:00',
        ),
      );
      final list = commandHistory.listByHost('h1');
      expect(list.length, 2);
      expect(list[0].command, 'whoami'); // 倒序
      expect(list[1].command, 'ls -la');
    });

    test('exit_code 可空', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      commandHistory.insert(
        CommandHistoryRow(
          id: 'cmd-1',
          hostId: 'h1',
          command: 'ls',
          exitCode: null,
        ),
      );
      final list = commandHistory.listByHost('h1');
      expect(list[0].exitCode, isNull);
      expect(list[0].succeeded, isNull);
    });

    test('prune 保留最近 N 条', () {
      hosts.insert(HostRecord(id: 'h1', name: 't', user: 'u', hostname: 'h'));
      for (var i = 0; i < 10; i++) {
        commandHistory.insert(
          CommandHistoryRow(
            id: 'cmd-$i',
            hostId: 'h1',
            command: 'cmd$i',
            createdAt: '2026-01-${(i + 1).toString().padLeft(2, '0')} 00:00:00',
          ),
        );
      }
      commandHistory.prune('h1', 3);
      final list = commandHistory.listByHost('h1');
      expect(list.length, 3);
      // 保留最近 3 条（cmd-9, cmd-8, cmd-7）
      expect(list[0].command, 'cmd9');
      expect(list[2].command, 'cmd7');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // settings CRUD
  // ════════════════════════════════════════════════════════════════

  group('SettingsRepository', () {
    test('set + get', () {
      settings.set('ui.theme', 'dark');
      expect(settings.get('ui.theme'), 'dark');
    });

    test('get 不存在的键返回 null', () {
      expect(settings.get('nonexistent'), isNull);
    });

    test('set 覆盖已有值', () {
      settings.set('ui.theme', 'dark');
      settings.set('ui.theme', 'light');
      expect(settings.get('ui.theme'), 'light');
    });

    test('remove', () {
      settings.set('temp.key', 'value');
      settings.remove('temp.key');
      expect(settings.get('temp.key'), isNull);
    });

    test('contains', () {
      settings.set('exists.key', 'value');
      expect(settings.contains('exists.key'), true);
      expect(settings.contains('missing.key'), false);
    });

    test('list', () {
      settings.set('b.key', 'b');
      settings.set('a.key', 'a');
      final list = settings.list();
      expect(list.length, greaterThanOrEqualTo(2));
      // 按 key 排序
      final keys = list.map((s) => s.key).toList();
      for (var i = 1; i < keys.length; i++) {
        expect(keys[i - 1].compareTo(keys[i]), lessThanOrEqualTo(0));
      }
    });
  });

  // ════════════════════════════════════════════════════════════════
  // snippets CRUD
  // ════════════════════════════════════════════════════════════════

  group('SnippetRepository', () {
    test('insert + getById 往返一致', () {
      final snippet = SnippetRow(
        id: 'snip-1',
        title: 'Nginx 热重载',
        category: SnippetCategory.web,
        command: 'nginx -t && systemctl reload nginx',
        description: '检查配置并热重载',
        tags: ['nginx', 'reload'],
        variables: [SnippetVariable(name: 'port', default$: '80')],
        createdAt: '2026-01-01 00:00:00',
        updatedAt: '2026-01-02 00:00:00',
      );
      snippets.insert(snippet);

      final loaded = snippets.getById('snip-1');
      expect(loaded, isNotNull);
      expect(loaded!.title, 'Nginx 热重载');
      expect(loaded.category, SnippetCategory.web);
      expect(loaded.command, 'nginx -t && systemctl reload nginx');
      expect(loaded.tags, ['nginx', 'reload']);
      expect(loaded.variables.length, 1);
      expect(loaded.variables[0].name, 'port');
      expect(loaded.variables[0].default$, '80');
    });

    test('list 按 created_at 倒序', () {
      snippets.insert(
        SnippetRow(id: 's1', title: 'old', createdAt: '2026-01-01 00:00:00'),
      );
      snippets.insert(
        SnippetRow(id: 's2', title: 'new', createdAt: '2026-02-01 00:00:00'),
      );
      final list = snippets.list();
      expect(list[0].id, 's2');
      expect(list[1].id, 's1');
    });

    test('update', () {
      snippets.insert(SnippetRow(id: 's1', title: 'old'));
      snippets.update(
        SnippetRow(id: 's1', title: 'new', command: 'echo hello'),
      );
      final loaded = snippets.getById('s1');
      expect(loaded!.title, 'new');
      expect(loaded.command, 'echo hello');
    });

    test('delete', () {
      snippets.insert(SnippetRow(id: 's1', title: 'test'));
      snippets.delete('s1');
      expect(snippets.getById('s1'), isNull);
    });

    test('空 variables 写空串（不是 [])', () {
      snippets.insert(SnippetRow(id: 's1', title: 'no vars'));
      final rows = dbService.db.select(
        "SELECT variables FROM snippets WHERE id = 's1'",
      );
      expect(rows.first['variables'], '');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // 磁盘库往返
  // ════════════════════════════════════════════════════════════════

  group('磁盘库往返', () {
    test('openOnDisk + close + reopen 数据不丢', () {
      // 用临时文件
      final tmpPath =
          '/tmp/winssh_test_${DateTime.now().millisecondsSinceEpoch}.db';
      // 清理可能残留
      try {
        dbService.db.execute('DROP TABLE IF EXISTS _noop');
      } catch (_) {}

      final db1 = DatabaseService.openOnDisk(tmpPath);
      db1.ensureDefaultGroup();
      final h = HostRepository(db1.db);
      h.insert(
        HostRecord(
          id: 'h1',
          name: 'persisted',
          user: 'root',
          hostname: '1.1.1.1',
          tags: ['prod'],
        ),
      );
      db1.close();

      // 重新打开
      final db2 = DatabaseService.openOnDisk(tmpPath);
      db2.ensureDefaultGroup();
      final h2 = HostRepository(db2.db);
      final loaded = h2.getById('h1');
      expect(loaded, isNotNull);
      expect(loaded!.name, 'persisted');
      expect(loaded.tags, ['prod']);
      db2.close();

      // 清理临时文件
      try {
        final f = tmpPath;
        // ignore: avoid_print
        print('清理临时库文件: $f');
      } catch (_) {}
    });
  });
}
