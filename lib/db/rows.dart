/// 各表的行模型：与桌面端 `winssh-db/src/entities/` 逐列对齐。
///
/// 这些类是纯数据行——不含业务规则（业务规则在 `domain/`），
/// 也不含 SeaORM 那种 ORM 关系映射（Dart 侧直接 SQL ↔ 结构体）。
library;

import '../domain/enums.dart';
import '../domain/models.dart';

// ════════════════════════════════════════════════════════════════
// host_groups 表行
// ════════════════════════════════════════════════════════════════

class HostGroupRow {
  const HostGroupRow({
    required this.id,
    required this.name,
    this.sortOrder = 0,
  });

  final int id;
  final String name;
  final int sortOrder;

  factory HostGroupRow.fromRow(Map<String, dynamic> row) => HostGroupRow(
        id: (row['id'] as num?)?.toInt() ?? 0,
        name: (row['name'] ?? '').toString(),
        sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'name': name,
        'sort_order': sortOrder,
      };
}

// ════════════════════════════════════════════════════════════════
// credentials 表行
// ════════════════════════════════════════════════════════════════

/// `credentials` 表的完整行。与桌面端 entities/credential.rs 对齐。
/// 三档凭据（password/private_key/token）共用一个结构，
/// 用不上的字段是空串——与桌面端一致。
class CredentialRow {
  const CredentialRow({
    required this.id,
    required this.name,
    this.kind = CredentialKind.password,
    this.category = '',
    this.username = '',
    this.password = '',
    this.algorithm = KeyAlgorithm.ed25519,
    this.publicKey = '',
    this.privateKey = '',
    this.passphrase = '',
    this.fingerprint = '',
    this.token = '',
    this.tags = const [],
    this.notes = '',
    this.favorite = false,
    this.createdAt = '',
    this.updatedAt = '',
  });

  final String id;
  final String name;
  final CredentialKind kind;
  final String category;
  final String username;
  final String password;
  final KeyAlgorithm algorithm;
  final String publicKey;
  final String privateKey;
  final String passphrase;
  final String fingerprint;
  final String token;
  final List<String> tags;
  final String notes;
  final bool favorite;
  final String createdAt;
  final String updatedAt;

  /// 这一档凭据里那段要打码的东西（密码/私钥/令牌）。
  String get secret => switch (kind) {
        CredentialKind.password => password,
        CredentialKind.privateKey => privateKey,
        CredentialKind.token => token,
      };

  factory CredentialRow.fromRow(Map<String, dynamic> row) {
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

    return CredentialRow(
      id: (row['id'] ?? '').toString(),
      name: (row['name'] ?? '').toString(),
      kind: CredentialKind.fromStrOrDefault(getString('kind') ?? ''),
      category: getString('category') ?? '',
      username: getString('username') ?? '',
      password: getString('password') ?? '',
      algorithm: KeyAlgorithm.fromStrOrDefault(getString('algorithm') ?? ''),
      publicKey: getString('public_key') ?? '',
      privateKey: getString('private_key') ?? '',
      passphrase: getString('passphrase') ?? '',
      fingerprint: getString('fingerprint') ?? '',
      token: getString('token') ?? '',
      tags: decodeTags(getString('tags') ?? ''),
      notes: getString('notes') ?? '',
      favorite: (getInt('favorite') ?? 0) != 0,
      createdAt: getString('created_at') ?? '',
      updatedAt: getString('updated_at') ?? '',
    );
  }

  Map<String, dynamic> toRow() => {
        'id': id,
        'name': name,
        'kind': kind.asStr,
        'category': category,
        'username': username,
        'password': password,
        'algorithm': algorithm.asStr,
        'public_key': publicKey,
        'private_key': privateKey,
        'passphrase': passphrase,
        'fingerprint': fingerprint,
        'token': token,
        'tags': encodeTags(tags),
        'notes': notes,
        'favorite': favorite ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  CredentialRow copyWith({
    String? id,
    String? name,
    CredentialKind? kind,
    String? category,
    String? username,
    String? password,
    KeyAlgorithm? algorithm,
    String? publicKey,
    String? privateKey,
    String? passphrase,
    String? fingerprint,
    String? token,
    List<String>? tags,
    String? notes,
    bool? favorite,
    String? createdAt,
    String? updatedAt,
  }) {
    return CredentialRow(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      category: category ?? this.category,
      username: username ?? this.username,
      password: password ?? this.password,
      algorithm: algorithm ?? this.algorithm,
      publicKey: publicKey ?? this.publicKey,
      privateKey: privateKey ?? this.privateKey,
      passphrase: passphrase ?? this.passphrase,
      fingerprint: fingerprint ?? this.fingerprint,
      token: token ?? this.token,
      tags: tags ?? this.tags,
      notes: notes ?? this.notes,
      favorite: favorite ?? this.favorite,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

// ════════════════════════════════════════════════════════════════
// snippets 表行
// ════════════════════════════════════════════════════════════════

/// `snippets` 表的完整行。与桌面端 entities/snippet.rs 对齐。
class SnippetRow {
  const SnippetRow({
    required this.id,
    required this.title,
    this.category = SnippetCategory.docker,
    this.command = '',
    this.description = '',
    this.tags = const [],
    this.variables = const [],
    this.createdAt = '',
    this.updatedAt = '',
  });

  final String id;
  final String title;
  final SnippetCategory category;
  final String command;
  final String description;
  final List<String> tags;
  final List<SnippetVariable> variables;
  final String createdAt;
  final String updatedAt;

  factory SnippetRow.fromRow(Map<String, dynamic> row) {
    String? getString(String key) {
      final v = row[key];
      if (v == null) return null;
      return v.toString();
    }

    return SnippetRow(
      id: (row['id'] ?? '').toString(),
      title: (row['title'] ?? '').toString(),
      category: SnippetCategory.fromStrOrDefault(getString('category') ?? ''),
      command: getString('command') ?? '',
      description: getString('description') ?? '',
      tags: decodeTags(getString('tags') ?? ''),
      variables: decodeVariables(getString('variables') ?? ''),
      createdAt: getString('created_at') ?? '',
      updatedAt: getString('updated_at') ?? '',
    );
  }

  Map<String, dynamic> toRow() => {
        'id': id,
        'title': title,
        'category': category.asStr,
        'command': command,
        'description': description,
        'tags': encodeTags(tags),
        'variables': encodeVariables(variables),
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

// ════════════════════════════════════════════════════════════════
// trusted_hosts 表行
// ════════════════════════════════════════════════════════════════

/// `trusted_hosts` 表的完整行。与桌面端 entities/trusted_host.rs 对齐。
/// hostname + port 联合唯一。
class TrustedHostRow {
  const TrustedHostRow({
    required this.id,
    required this.hostname,
    this.port = 22,
    this.keyType = '',
    this.fingerprint = '',
    this.createdAt = '',
    this.lastSeen = '',
  });

  final String id;
  final String hostname;
  final int port;
  final String keyType;
  final String fingerprint;
  final String createdAt;
  final String lastSeen;

  factory TrustedHostRow.fromRow(Map<String, dynamic> row) {
    String? getString(String key) {
      final v = row[key];
      if (v == null) return null;
      return v.toString();
    }

    return TrustedHostRow(
      id: (row['id'] ?? '').toString(),
      hostname: (row['hostname'] ?? '').toString(),
      port: (row['port'] as num?)?.toInt() ?? 22,
      keyType: getString('key_type') ?? '',
      fingerprint: getString('fingerprint') ?? '',
      createdAt: getString('created_at') ?? '',
      lastSeen: getString('last_seen') ?? '',
    );
  }

  Map<String, dynamic> toRow() => {
        'id': id,
        'hostname': hostname,
        'port': port,
        'key_type': keyType,
        'fingerprint': fingerprint,
        'created_at': createdAt,
        'last_seen': lastSeen,
      };
}

// ════════════════════════════════════════════════════════════════
// command_history 表行
// ════════════════════════════════════════════════════════════════

/// `command_history` 表的完整行。与桌面端 entities/command_history.rs 对齐。
/// `exit_code` 可空——OSC 133;D 不带退出码时就是不知道。
class CommandHistoryRow {
  const CommandHistoryRow({
    required this.id,
    required this.hostId,
    required this.command,
    this.exitCode,
    this.createdAt = '',
  });

  final String id;
  final String hostId;
  final String command;
  final int? exitCode;
  final String createdAt;

  /// 这条命令跑成了没有。没带退出码返回 null。
  bool? get succeeded => exitCode == null ? null : (exitCode == 0);

  factory CommandHistoryRow.fromRow(Map<String, dynamic> row) {
    final ec = row['exit_code'];
    return CommandHistoryRow(
      id: (row['id'] ?? '').toString(),
      hostId: (row['host_id'] ?? '').toString(),
      command: (row['command'] ?? '').toString(),
      exitCode: ec == null ? null : (ec is int ? ec : int.tryParse(ec.toString())),
      createdAt: (row['created_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toRow() => {
        'id': id,
        'host_id': hostId,
        'command': command,
        'exit_code': exitCode,
        'created_at': createdAt,
      };
}

// ════════════════════════════════════════════════════════════════
// settings 表行
// ════════════════════════════════════════════════════════════════

/// `settings` 表的行：键值对。值一律字符串，结构化自编码 JSON。
class SettingRow {
  const SettingRow({
    required this.key,
    this.value = '',
  });

  final String key;
  final String value;

  factory SettingRow.fromRow(Map<String, dynamic> row) => SettingRow(
        key: (row['key'] ?? '').toString(),
        value: (row['value'] ?? '').toString(),
      );

  Map<String, dynamic> toRow() => {
        'key': key,
        'value': value,
      };
}
