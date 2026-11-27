import 'dart:convert';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/api.dart';
import 'settings_controller.dart';
import 'transfers_controller.dart';

/// 主机列表状态：搜索即时过滤、最近连接倒序（§5.1）。
/// 最近连接时间为 UI 元数据，存 KV（§6.1 / §5.7 P1 口径）。
class HostsController extends GetxController {
  final hosts = <HostRow>[].obs;
  final query = ''.obs;
  final loading = false.obs;
  final starred = <String>{}.obs;

  final Map<String, int> _lastConnected = {};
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
    _prefs ??= await SharedPreferences.getInstance();
    // 「每次询问」标记以 settings app.prompt_hosts 为准（§6.2）。
    final promptIds = await _promptHostIds();
    hosts.assignAll(
      rows.map((h) => h.copyWith(promptEveryTime: promptIds.contains(h.id))),
    );
    for (final h in hosts) {
      _lastConnected[h.id] = _prefs!.getInt('host.last_connected.${h.id}') ?? 0;
    }
    starred.assignAll(await _starredHostIds());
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

  List<HostRow> get filtered {
    final q = query.trim().toLowerCase();
    final list = hosts.where((h) {
      if (q.isEmpty) return true;
      return h.name.toLowerCase().contains(q) ||
          h.hostname.toLowerCase().contains(q) ||
          h.user.toLowerCase().contains(q);
    }).toList();
    list.sort((a, b) {
      // 收藏置顶（§5.1 P1），其余按最近连接倒序、再按名称。
      final sa = starred.contains(a.id);
      final sb = starred.contains(b.id);
      if (sa != sb) return sa ? -1 : 1;
      final la = _lastConnected[a.id] ?? 0;
      final lb = _lastConnected[b.id] ?? 0;
      if (la != lb) return lb.compareTo(la);
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  HostRow? byId(String id) {
    for (final h in hosts) {
      if (h.id == id) return h;
    }
    return null;
  }

  int? lastConnectedMs(String id) {
    final ms = _lastConnected[id] ?? 0;
    return ms == 0 ? null : ms;
  }

  bool isStarred(String id) => starred.contains(id);

  /// 收藏切换：App 侧元数据，存 settings app.starred_hosts（§5.1 收藏口径）。
  Future<void> toggleStar(String id) async {
    final ids = await _starredHostIds();
    if (!ids.remove(id)) ids.add(id);
    await Engine.instance.settings.set(
      SettingsController.kStarredHosts,
      jsonEncode(ids.toList()),
    );
    starred.assignAll(ids);
  }

  Future<Set<String>> _starredHostIds() async {
    final raw = await Engine.instance.settings.get(
      SettingsController.kStarredHosts,
    );
    if (raw == null || raw.isEmpty) return {};
    try {
      return (jsonDecode(raw) as List).cast<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  Future<HostRow> create(HostRow draft) async {
    final row = await _api.create(draft);
    await _mirrorPromptFlag(row);
    await load();
    return row;
  }

  // 命名避开 GetxController.update（通知刷新语义）。
  Future<void> updateHost(HostRow row) async {
    await _api.update(row);
    await _mirrorPromptFlag(row);
    await load();
  }

  Future<void> remove(String id) async {
    // 删除进行中传输的目标主机：先取消任务（§10），经会话表反查归属。
    final transfers = Get.find<TransfersController>();
    for (final t in transfers.tasks) {
      if ((t.state == TransferState.queued ||
              t.state == TransferState.running) &&
          transfers.sessionHostId(t.sessionId) == id) {
        transfers.cancel(t.id);
      }
    }
    await _api.remove(id);
    final ids = await _promptHostIds();
    ids.remove(id);
    await Engine.instance.settings.set(
      SettingsController.kPromptHosts,
      jsonEncode(ids.toList()),
    );
    final starredIds = await _starredHostIds();
    if (starredIds.remove(id)) {
      await Engine.instance.settings.set(
        SettingsController.kStarredHosts,
        jsonEncode(starredIds.toList()),
      );
    }
    await load();
  }

  Future<void> recordConnect(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastConnected[id] = now;
    await _prefs?.setInt('host.last_connected.$id', now);
    hosts.refresh();
  }
}
