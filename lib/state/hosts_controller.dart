import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/enums.dart';
import '../engine/api.dart';
import 'easytier_controller.dart';
import 'sessions_controller.dart';
import 'settings_controller.dart';
import 'transfers_controller.dart';

/// 分组视图：一个分组 + 当前筛选后组内可见的主机 + 展开态（§5.1）。
class HostGroupView {
  const HostGroupView({
    required this.group,
    required this.hosts,
    required this.expanded,
  });

  final HostGroup group;
  final List<HostRow> hosts;
  final bool expanded;

  String get title => group.name;
  int get count => hosts.length;
}

class _HostSearchIndex {
  const _HostSearchIndex({
    required this.displayName,
    required this.endpoint,
    required this.user,
    required this.hostname,
    required this.s3Bucket,
    required this.s3Preset,
    required this.webdavRoot,
    required this.tags,
  });

  final String displayName;
  final String endpoint;
  final String user;
  final String hostname;
  final String s3Bucket;
  final String s3Preset;
  final String webdavRoot;
  final List<String> tags;
}

class _HostDerivedData {
  const _HostDerivedData({
    required this.presentKinds,
    required this.matchedCount,
    required this.kindCounts,
    required this.groupCounts,
    required this.filtered,
    required this.grouped,
  });

  final List<HostKind> presentKinds;
  final int matchedCount;
  final Map<HostKind, int> kindCounts;
  final Map<int, int> groupCounts;
  final List<HostRow> filtered;
  final List<HostGroupView> grouped;
}

/// 主机列表状态：按 host_groups 分组展示、搜索即时过滤、协议筛选、
/// 组内按桌面端手动顺序展示，连接主机不会改变列表顺序（§5.1）。
/// 最近连接时间为 UI 元数据，存 KV（§6.1 / §5.7 P1 口径）。
class HostsController extends GetxController {
  /// 全部分组，按 host_groups.sort_order → name 排序（引擎给出）。
  final groups = <HostGroup>[].obs;
  final hosts = <HostRow>[].obs;
  final query = ''.obs;

  /// 当前协议筛选；null = 全部。
  final kindFilter = Rxn<HostKind>();

  /// V3 分组快跳筛选；null = 全部分组（与协议/活跃筛选互斥）。
  final groupFilter = RxnInt();

  /// V2/V3 仅看活跃会话主机筛选片（与协议/分组筛选互斥）。
  final activeOnly = false.obs;

  /// 用户手动收起的分组 id。搜索时强制展开、但不清掉这份选择，
  /// 清空搜索后恢复用户自己的开合状态（与桌面端一致）。
  final collapsedGroups = <int>{}.obs;

  final loading = false.obs;
  final recentRevision = 0.obs;

  final Map<String, int> _lastConnected = {};
  final Map<String, HostRow> _hostById = {};
  final Map<int, String> _groupNamesById = {};
  final Map<String, _HostSearchIndex> _searchIndex = {};
  int _dataRevision = 0;
  int _collapseRevision = 0;
  String? _derivedKey;
  _HostDerivedData? _derived;
  SharedPreferences? _prefs;

  HostsApi get _api => Engine.instance.hosts;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading.value = true;
    final rows = await _api.list();
    final groupRows = await _api.groups();
    _prefs ??= await SharedPreferences.getInstance();
    // 「每次询问」标记以 settings app.prompt_hosts 为准（§6.2）。
    final promptIds = await _promptHostIds();
    hosts.assignAll(
      rows.map((h) => h.copyWith(promptEveryTime: promptIds.contains(h.id))),
    );
    groups.assignAll(groupRows);
    _rebuildIndex();

    // 恢复/删除后分组可能已不存在：清掉悬空的收起状态、分组快跳与协议筛选。
    final groupIds = groupRows.map((g) => g.id).toSet();
    collapsedGroups.removeWhere((id) => !groupIds.contains(id));
    if (groupFilter.value != null && !groupIds.contains(groupFilter.value)) {
      groupFilter.value = null;
    }
    final kinds = presentKinds;
    if (kindFilter.value != null && !kinds.contains(kindFilter.value)) {
      kindFilter.value = null;
    }

    for (final h in hosts) {
      _lastConnected[h.id] = _prefs!.getInt('host.last_connected.${h.id}') ?? 0;
    }
    loading.value = false;
  }

  Future<Set<String>> _promptHostIds() async {
    final raw = await Engine.instance.settings.get(
      SettingsController.kPromptHosts,
    );
    if (raw == null || raw.isEmpty) return {};
    try {
      return (jsonDecode(raw) as List).cast<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> _mirrorPromptFlag(HostRow row) async {
    final ids = await _promptHostIds();
    if (row.promptEveryTime) {
      ids.add(row.id);
    } else {
      ids.remove(row.id);
    }
    await Engine.instance.settings.set(
      SettingsController.kPromptHosts,
      jsonEncode(ids.toList()),
    );
  }

  String get _normalizedQuery => query.value.trim().toLowerCase();

  void _rebuildIndex() {
    _dataRevision++;
    _derivedKey = null;
    _derived = null;
    _groupNamesById
      ..clear()
      ..addEntries(groups.map((group) => MapEntry(group.id, group.name)));
    _hostById
      ..clear()
      ..addEntries(hosts.map((host) => MapEntry(host.id, host)));
    _searchIndex
      ..clear()
      ..addEntries(
        hosts.map(
          (host) => MapEntry(
            host.id,
            _HostSearchIndex(
              displayName: host.displayName.toLowerCase(),
              endpoint: host.endpoint.toLowerCase(),
              user: host.user.toLowerCase(),
              hostname: host.hostname.toLowerCase(),
              s3Bucket: host.s3Settings.bucket.toLowerCase(),
              s3Preset: host.s3Settings.preset.toLowerCase(),
              webdavRoot: host.webdavSettings.root.toLowerCase(),
              tags: [for (final tag in host.tags) tag.toLowerCase()],
            ),
          ),
        ),
      );
  }

  String get _viewKey {
    final kind = kindFilter.value?.name ?? '';
    return '$_dataRevision|$_collapseRevision|$_normalizedQuery|$kind|'
        '${groupFilter.value}|${activeOnly.value}';
  }

  void _ensureDerived() {
    // Keep the caller subscribed even when another path (for example load())
    // populated the cache before the widget entered its Obx builder.
    hosts.length;
    groups.length;
    collapsedGroups.length;
    final key = _viewKey;
    if (_derivedKey == key && _derived != null) return;

    final q = _normalizedQuery;
    final kind = kindFilter.value;
    final selectedGroup = groupFilter.value;
    final onlyActive = activeOnly.value;
    final searching = q.isNotEmpty;
    final narrowed =
        searching || kind != null || onlyActive || selectedGroup != null;
    final sessions = onlyActive && Get.isRegistered<SessionsController>()
        ? Get.find<SessionsController>()
        : null;
    final easytier = onlyActive && Get.isRegistered<EasyTierController>()
        ? Get.find<EasyTierController>()
        : null;

    final present = <HostKind>{};
    final kindCounts = <HostKind, int>{};
    final groupCounts = <int, int>{};
    final filtered = <HostRow>[];
    final byGroup = <int, List<HostRow>>{};

    for (final host in hosts) {
      final hostKind = HostKind.fromStrOrDefault(host.kind);
      present.add(hostKind);
      final groupName = _groupName(host.groupId);
      final matchesSearch = _matches(host, groupName, q);
      if (matchesSearch) {
        kindCounts[hostKind] = (kindCounts[hostKind] ?? 0) + 1;
        groupCounts[host.groupId] = (groupCounts[host.groupId] ?? 0) + 1;
      }

      if (matchesSearch && (kind == null || hostKind == kind)) {
        filtered.add(host);
      }

      if (selectedGroup != null && host.groupId != selectedGroup) continue;
      if (onlyActive) {
        final liveSession = sessions?.hasActiveSessionForHost(host.id) ?? false;
        final liveEasyTier = easytier?.isRunning(host.id) ?? false;
        if (!liveSession && !liveEasyTier) continue;
      }
      if (kind != null && hostKind != kind) continue;
      if (!matchesSearch) continue;
      (byGroup[host.groupId] ??= <HostRow>[]).add(host);
    }

    _sortHosts(filtered);
    final orderedKinds = [
      for (final hostKind in HostKind.all)
        if (present.contains(hostKind)) hostKind,
    ];

    final grouped = <HostGroupView>[];
    for (final group in groups) {
      if (selectedGroup != null && group.id != selectedGroup) continue;
      final list = byGroup[group.id] ?? <HostRow>[];
      _sortHosts(list);
      if (list.isEmpty && narrowed && selectedGroup != group.id) continue;
      grouped.add(
        HostGroupView(
          group: group,
          hosts: list,
          expanded:
              searching ||
              onlyActive ||
              selectedGroup == group.id ||
              !collapsedGroups.contains(group.id),
        ),
      );
    }

    // 数据契约里 hosts.group_id 有外键；真遇到悬空引用也不能把主机藏掉。
    if (selectedGroup == null) {
      final known = _groupNamesById.keys.toSet();
      final orphans = <HostRow>[];
      for (final host in hosts) {
        if (known.contains(host.groupId)) continue;
        final hostKind = HostKind.fromStrOrDefault(host.kind);
        if (onlyActive) {
          final liveSession =
              sessions?.hasActiveSessionForHost(host.id) ?? false;
          final liveEasyTier = easytier?.isRunning(host.id) ?? false;
          if (!liveSession && !liveEasyTier) continue;
        }
        if (kind != null && hostKind != kind) continue;
        if (!_matches(host, '', q)) continue;
        orphans.add(host);
      }
      if (orphans.isNotEmpty ||
          (!narrowed && hosts.isNotEmpty && groups.isEmpty)) {
        _sortHosts(orphans);
        grouped.add(
          HostGroupView(
            group: const HostGroup(id: -1, name: ''),
            hosts: orphans,
            expanded: searching || onlyActive || !collapsedGroups.contains(-1),
          ),
        );
      }
    }

    _derivedKey = key;
    _derived = _HostDerivedData(
      presentKinds: orderedKinds,
      matchedCount: q.isEmpty
          ? hosts.length
          : kindCounts.values.fold(0, (sum, count) => sum + count),
      kindCounts: kindCounts,
      groupCounts: groupCounts,
      filtered: filtered,
      grouped: grouped,
    );
  }

  /// 数据里真实出现过的协议，按 [HostKind.all] 的顺序 —— 筛选片顺序因此
  /// 固定，不随哪台主机先建而跳。一台都没有的协议不出片。
  List<HostKind> get presentKinds {
    _ensureDerived();
    return _derived!.presentKinds;
  }

  /// “全部”筛选片上的计数：只看搜索词，不看协议筛选（与桌面端一致，
  /// 换协议时这个数才不会跳来跳去）。
  int get matchedCount {
    _ensureDerived();
    return _derived!.matchedCount;
  }

  /// 各协议在当前搜索词下的主机数（供 V2 筛选片显示如 `SSH 11`）。
  Map<HostKind, int> get kindCounts {
    _ensureDerived();
    return _derived!.kindCounts;
  }

  /// 搜索 + 协议筛选后的扁平常量列表（保留给既有调用方/tests）。
  List<HostRow> get filtered {
    _ensureDerived();
    return _derived!.filtered;
  }

  /// 各分组在当前搜索词下的主机数（供 V3 分组快跳筛选片显示）。
  Map<int, int> get groupCounts {
    _ensureDerived();
    return _derived!.groupCounts;
  }

  /// 最近连接/活跃优先的主机列表（供平板舰队总览与收起图标轨使用）。
  List<HostRow> get recentConnectable {
    recentRevision.value;
    final sessions = Get.isRegistered<SessionsController>()
        ? Get.find<SessionsController>()
        : null;
    final list = hosts.where((h) => h.isSupported).toList();
    list.sort((a, b) {
      final aLive = sessions?.hasActiveSessionForHost(a.id) ?? false;
      final bLive = sessions?.hasActiveSessionForHost(b.id) ?? false;
      if (aLive != bLive) return aLive ? -1 : 1;
      final la = _lastConnected[a.id] ?? 0;
      final lb = _lastConnected[b.id] ?? 0;
      if (la != lb) return lb.compareTo(la);
      if (a.sortOrder != b.sortOrder) return a.sortOrder.compareTo(b.sortOrder);
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  /// 全部已配置的 EasyTier 组网条目（供 SSH 代理选择器与列表联动）。
  List<HostRow> get easyTierHosts =>
      hosts.where((h) => h.isEasyTier).toList(growable: false);

  /// 根据 groupId 查找分组显示名。
  String groupNameOf(int id) => _groupName(id);

  /// 分组视图：始终按分组归类；搜索或协议/活跃/分组筛选时隐藏空分组。
  /// 未筛选时保留空分组（与桌面端一致）。
  List<HostGroupView> get grouped {
    _ensureDerived();
    return _derived!.grouped;
  }

  void _sortHosts(List<HostRow> list) {
    list.sort((a, b) {
      // 主机列表遵循桌面端手动顺序。最近连接只用于专门的快速进入区域，
      // 不参与这里的排序，避免连接后主机被置顶。
      if (a.sortOrder != b.sortOrder) return a.sortOrder.compareTo(b.sortOrder);
      final aName =
          _searchIndex[a.id]?.displayName ?? a.displayName.toLowerCase();
      final bName =
          _searchIndex[b.id]?.displayName ?? b.displayName.toLowerCase();
      return aName.compareTo(bName);
    });
  }

  String _groupName(int id) {
    return _groupNamesById[id] ?? '';
  }

  /// 搜索口径与桌面端一致：名称 / 地址 / 用户名 / 分组名 / 标签；
  /// 支持 `tag:x`、`tag：x`、`#x` 显式按标签过滤。
  bool _matches(HostRow h, String groupName, String q) {
    if (q.isEmpty) return true;

    final index = _searchIndex[h.id];
    if (index == null) return false;

    var tagQuery = '';
    var tagSearch = false;
    if (q.startsWith('tag:') || q.startsWith('tag：')) {
      tagSearch = true;
      tagQuery = q.substring(4).trim();
    } else if (q.startsWith('#')) {
      tagSearch = true;
      tagQuery = q.substring(1).trim();
    }
    if (tagSearch) {
      if (tagQuery.isEmpty) return index.tags.isNotEmpty;
      return index.tags.any((tag) => tag.contains(tagQuery));
    }

    return index.displayName.contains(q) ||
        index.endpoint.contains(q) ||
        index.user.contains(q) ||
        index.hostname.contains(q) ||
        index.s3Bucket.contains(q) ||
        index.s3Preset.contains(q) ||
        index.webdavRoot.contains(q) ||
        groupName.toLowerCase().contains(q) ||
        index.tags.any((tag) => tag.contains(q));
  }

  void setKindFilter(HostKind? kind) {
    if (activeOnly.value) activeOnly.value = false;
    if (groupFilter.value != null) groupFilter.value = null;
    if (kindFilter.value == kind) return;
    kindFilter.value = kind;
  }

  void setGroupFilter(int? groupId) {
    if (activeOnly.value) activeOnly.value = false;
    if (kindFilter.value != null) kindFilter.value = null;
    final next = groupFilter.value == groupId ? null : groupId;
    if (groupFilter.value != next) groupFilter.value = next;
  }

  void setActiveOnly(bool value) {
    if (value) {
      kindFilter.value = null;
      groupFilter.value = null;
    }
    activeOnly.value = value;
  }

  /// 点分组头开合。搜索中也可点：收起选择先记下，清空搜索后生效。
  void toggleGroup(int id) {
    if (!collapsedGroups.remove(id)) collapsedGroups.add(id);
    _collapseRevision++;
    _derivedKey = null;
  }

  /// 重命名分组。名称校验（非空、不重名）由调用方在对话框里做。
  Future<void> renameGroup(int id, String name) async {
    await _api.renameGroup(id, name);
    await load();
  }

  /// 删除分组。
  ///
  /// [deleteHosts] = false：组内主机迁到第一个其他分组，只删分组；
  /// [deleteHosts] = true：分组与组内主机一起删（外键 CASCADE）。
  Future<void> deleteGroup(int id, {bool deleteHosts = false}) async {
    final deletedHostIds = deleteHosts
        ? hosts.where((h) => h.groupId == id).map((h) => h.id).toSet()
        : <String>{};
    await _api.deleteGroup(id, deleteHosts: deleteHosts);
    await _cleanupDeletedHosts(deletedHostIds);
    collapsedGroups.remove(id);
    await load();
  }

  HostRow? byId(String id) => _hostById[id];

  int? lastConnectedMs(String id) {
    recentRevision.value;
    final ms = _lastConnected[id] ?? 0;
    return ms == 0 ? null : ms;
  }

  Future<HostRow> create(HostRow draft) async {
    final row = await _api.create(draft);
    // 「每次询问」是 App 侧元数据，不落 hosts 表；回读行不带这个标记，
    // 必须用草稿（带新 id）镜像，否则新建时设置会被回读行清掉。
    await _mirrorPromptFlag(draft.copyWith(id: row.id));
    // 新建后展开目标分组，让“新建”有看得见的结果（与桌面端一致）。
    collapsedGroups.remove(row.groupId);
    await load();
    return row;
  }

  // 命名避开 GetxController.update（通知刷新语义）。
  Future<void> updateHost(HostRow row) async {
    await _api.update(row);
    await _mirrorPromptFlag(row);
    if (Get.isRegistered<SessionsController>()) {
      Get.find<SessionsController>().syncHostSnapshot(row);
    }
    await load();
  }

  Future<void> remove(String id) async {
    await _cleanupDeletedHosts({id});
    await _api.remove(id);
    final ids = await _promptHostIds();
    ids.remove(id);
    await Engine.instance.settings.set(
      SettingsController.kPromptHosts,
      jsonEncode(ids.toList()),
    );
    await load();
  }

  /// 清理删除主机关联的运行时资源。传输必须先取消，再关闭会话，
  /// 否则会话表反查不到 FTP/SFTP 任务的归属。
  Future<void> _cleanupDeletedHosts(Set<String> hostIds) async {
    if (hostIds.isEmpty) return;
    if (Get.isRegistered<EasyTierController>()) {
      final easytier = Get.find<EasyTierController>();
      for (final id in hostIds) {
        await easytier.stop(id);
      }
    }
    if (Get.isRegistered<TransfersController>()) {
      final transfers = Get.find<TransfersController>();
      for (final t in transfers.tasks.toList()) {
        if ((t.state == TransferState.queued ||
                t.state == TransferState.running) &&
            hostIds.contains(transfers.sessionHostId(t.sessionId))) {
          transfers.cancel(t.id);
        }
      }
    }
    if (Get.isRegistered<SessionsController>()) {
      final sessions = Get.find<SessionsController>();
      for (final id in hostIds) {
        sessions.closeS3ForHost(id);
        sessions.closeWebdavForHost(id);
        sessions.closeFtpForHost(id);
      }
    }
    final promptIds = await _promptHostIds();
    final hadPromptIds = promptIds.any(hostIds.contains);
    promptIds.removeAll(hostIds);
    if (hadPromptIds) {
      await Engine.instance.settings.set(
        SettingsController.kPromptHosts,
        jsonEncode(promptIds.toList()),
      );
    }
  }

  Future<void> recordConnect(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastConnected[id] = now;
    await _prefs?.setInt('host.last_connected.$id', now);
    recentRevision.value++;
  }
}
