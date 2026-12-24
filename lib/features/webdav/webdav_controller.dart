import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../domain/webdav.dart';
import '../../engine/api.dart';
import '../../engine/webdav/dart_webdav_api.dart';
import '../../state/downloads_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/toast.dart';

/// WebDAV 条目排序键：目录恒在前，组内按此键排序，名称升序兜底。
enum WebdavSort { name, size, time }

/// WebDAV 文件浏览器控制器（支持留在全局会话中，保留深层路径与已加载目录缓存）。
class WebdavController extends GetxController {
  WebdavController({
    this.initialHostId,
    this.initialPath,
    this.initialSessionId,
  });

  final String? initialHostId;
  final String? initialPath;
  final String? initialSessionId;

  String hostId = '';
  SessionEntry? sessionEntry;

  final path = '/'.obs;
  final entries = <WebdavEntry>[].obs;
  final loading = false.obs;
  final error = RxnString();
  final uploading = false.obs;
  final quota = Rxn<WebdavQuota>();

  final sort = WebdavSort.name.obs;
  final searchOpen = false.obs;
  final filterQuery = ''.obs;
  final filterCtrl = TextEditingController();

  final selecting = false.obs;
  final selected = <String>{}.obs;

  StreamSubscription<TransferProgress>? _transferSub;

  HostRow? get host {
    if (Get.isRegistered<HostsController>()) {
      final live = Get.find<HostsController>().byId(hostId);
      if (live != null) return live;
    }
    return sessionEntry?.host;
  }

  /// 主机配置的初始根目录（剥离挂载点后的面板路径）。
  String get homePath {
    final h = host;
    if (h == null) return '/';
    try {
      final parsed = parseWebdavEndpoint(h.hostname);
      return webdavHomeWithin(parsed.mount, h.webdavSettings.root);
    } catch (_) {
      return normalizeWebdavPanelPath(h.webdavSettings.root);
    }
  }

  /// 当前路径的所有段（不含空段）。
  List<String> get segments =>
      path.value.split('/').where((s) => s.isNotEmpty).toList(growable: false);

  /// 导航栏副标题使用的认证模式。
  WebdavAuthMode get effectiveAuthMode =>
      sessionEntry?.webdavDetectedAuth.value ??
      host?.webdavSettings.auth ??
      WebdavAuthMode.auto;

  @override
  void onInit() {
    super.onInit();
    String? requestedSessionId = initialSessionId;
    String? requestedPath = initialPath;
    if (initialHostId != null && initialHostId!.isNotEmpty) {
      hostId = initialHostId!;
    } else {
      final args = Get.arguments;
      if (args is String) {
        hostId = args;
      } else if (args is Map) {
        hostId = (args['hostId'] as String?) ?? '';
        requestedSessionId ??= args['sessionId'] as String?;
        requestedPath ??= args['path'] as String?;
      }
    }

    if (Get.isRegistered<SessionsController>()) {
      final sessions = Get.find<SessionsController>();
      if (requestedSessionId != null && requestedSessionId.isNotEmpty) {
        sessionEntry = sessions.byId(requestedSessionId);
        if (sessionEntry != null && hostId.isEmpty) {
          hostId = sessionEntry!.host.id;
        }
      }
      if (sessionEntry == null && hostId.isNotEmpty) {
        final h = host;
        if (h != null) {
          sessionEntry = sessions.openWebdav(h, initialPath: requestedPath);
        }
      }
    }

    var restoredFromCache = false;
    if (sessionEntry != null) {
      if (requestedPath != null && requestedPath.isNotEmpty) {
        final norm = normalizeWebdavPanelPath(requestedPath);
        path.value = norm;
        if (sessionEntry!.webdavPath.value != norm) {
          sessionEntry!.webdavPath.value = norm;
          sessionEntry!.webdavEntries.clear();
        }
      } else {
        path.value = sessionEntry!.webdavPath.value;
      }
      sort.value = WebdavSort.values.firstWhere(
        (s) => s.name == sessionEntry!.webdavSortName,
        orElse: () => WebdavSort.name,
      );
      if (sessionEntry!.webdavFilter.isNotEmpty) {
        filterQuery.value = sessionEntry!.webdavFilter;
        filterCtrl.text = sessionEntry!.webdavFilter;
        searchOpen.value = true;
      }
      if (sessionEntry!.webdavEntries.isNotEmpty) {
        entries.assignAll(sessionEntry!.webdavEntries);
        restoredFromCache = true;
      }
    } else if (requestedPath != null && requestedPath.isNotEmpty) {
      path.value = normalizeWebdavPanelPath(requestedPath);
    } else {
      path.value = homePath;
    }

    // 同一台 WebDAV 主机、同一目标目录上传完成即自动刷新列表。
    _transferSub = Engine.instance.transfers.onProgress.listen((p) {
      if (!p.isWebdav ||
          p.sessionId != 'webdav:$hostId' ||
          p.direction != TransferDirection.up ||
          p.state != TransferState.done) {
        return;
      }
      final norm = normalizeWebdavPanelPath(p.remotePath);
      final idx = norm.lastIndexOf('/');
      final dir = idx <= 0 ? '/' : norm.substring(0, idx);
      if (dir == path.value) load();
    });

    if (hostId.isNotEmpty) {
      load(silent: restoredFromCache);
      _loadQuota();
    }
  }

  @override
  void onClose() {
    _transferSub?.cancel();
    filterCtrl.dispose();
    super.onClose();
  }

  Future<void> _loadQuota() async {
    final h = host;
    if (h == null || isClosed) return;
    try {
      final q = await Engine.instance.webdav.readQuota(h, path.value);
      if (!isClosed) quota.value = q;
    } catch (_) {
      // 配额查询属可选增强，失败静默忽略。
    }
  }

  Future<void> load({bool silent = false}) async {
    final h = host;
    if (h == null || isClosed) return;
    final targetPath = path.value;
    if (!silent) {
      loading.value = true;
    }
    error.value = null;
    try {
      final list = await Engine.instance.webdav.list(h, targetPath);
      if (isClosed || path.value != targetPath) return;
      entries.assignAll(list);
      sessionEntry?.host = h;
      sessionEntry?.webdavPath.value = targetPath;
      sessionEntry?.webdavEntries.assignAll(list);
      selected.removeWhere((name) => !entries.any((e) => e.name == name));
    } on EngineException catch (e) {
      if (!isClosed && (!silent || entries.isEmpty)) error.value = e.message;
    } catch (e) {
      if (!isClosed && (!silent || entries.isEmpty)) {
        error.value = DartWebdavApi.describeError(e);
      }
    } finally {
      if (!isClosed && !silent) loading.value = false;
    }
  }

  /// 当前可见条目：应用筛选 → 目录恒在前 → 按排序键排序，名称升序兜底。
  List<WebdavEntry> get visible {
    final q = filterQuery.value.trim().toLowerCase();
    final list = q.isEmpty
        ? entries.toList()
        : entries
              .where((e) => e.name.toLowerCase().contains(q))
              .toList();

    list.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final primary = switch (sort.value) {
        WebdavSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        WebdavSort.size => b.size.compareTo(a.size),
        WebdavSort.time => (b.modified?.millisecondsSinceEpoch ?? 0).compareTo(
          a.modified?.millisecondsSinceEpoch ?? 0,
        ),
      };
      if (primary != 0) return primary;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  int get visibleDirCount => visible.where((e) => e.isDir).length;

  int get visibleTotalBytes => visible
      .where((e) => e.isFile)
      .fold<int>(0, (acc, e) => acc + e.size);

  // ── 筛选与排序 ───────────────────────────────────────────

  void openSearch() => searchOpen.value = true;

  void closeSearch() {
    searchOpen.value = false;
    filterCtrl.clear();
    filterQuery.value = '';
    sessionEntry?.webdavFilter = '';
  }

  void setFilter(String value) {
    filterQuery.value = value;
    sessionEntry?.webdavFilter = value;
  }

  void setSort(WebdavSort next) {
    sort.value = next;
    sessionEntry?.webdavSortName = next.name;
  }

  void cycleSort() {
    setSort(
      switch (sort.value) {
        WebdavSort.name => WebdavSort.size,
        WebdavSort.size => WebdavSort.time,
        WebdavSort.time => WebdavSort.name,
      },
    );
  }

  // ── 多选模式 ─────────────────────────────────────────────

  bool isSelected(String name) => selected.contains(name);

  void toggleSelect(String name) {
    if (!selected.remove(name)) selected.add(name);
  }

  void enterSelect() {
    selecting.value = true;
  }

  void exitSelect() {
    selecting.value = false;
    selected.clear();
  }

  void toggleSelectAll() {
    final names = visible.map((e) => e.name).toSet();
    if (names.isNotEmpty && names.every(selected.contains)) {
      selected.clear();
    } else {
      selected.assignAll(names);
    }
  }

  int get selectedFileCount => visible
      .where((e) => selected.contains(e.name) && e.isFile)
      .length;

  int get selectedTotalBytes => entries
      .where((e) => selected.contains(e.name) && e.isFile)
      .fold<int>(0, (acc, e) => acc + e.size);

  // ── 目录跳转 ─────────────────────────────────────────────

  String join(String name) =>
      path.value == '/' ? '/$name' : '${path.value}/$name';

  void _navigateTo(String nextPath) {
    final normalized = normalizeWebdavPanelPath(nextPath);
    if (normalized == path.value) return;
    exitSelect();
    if (filterQuery.value.isNotEmpty) {
      filterCtrl.clear();
      filterQuery.value = '';
    }
    path.value = normalized;
    sessionEntry?.webdavPath.value = normalized;
    sessionEntry?.webdavEntries.clear();
    sessionEntry?.webdavFilter = '';
    load();
  }

  void enter(WebdavEntry entry) {
    if (!entry.isDir) return;
    _navigateTo(entry.path);
  }

  /// 返回上级；已在 `/` 返回 false（交由导航栈弹页）。
  bool goUp() {
    if (path.value == '/') return false;
    final idx = path.value.lastIndexOf('/');
    final parent = idx <= 0 ? '/' : path.value.substring(0, idx);
    _navigateTo(parent);
    return true;
  }

  void jumpToRoot() => _navigateTo('/');

  void jumpToHome() => _navigateTo(homePath);

  void jumpToSegment(int index) {
    final segs = segments;
    if (index < 0 || index >= segs.length) return;
    _navigateTo('/${segs.sublist(0, index + 1).join('/')}');
  }

  // ── CRUD 与传输 ──────────────────────────────────────────

  String? _validateName(String value, {String? original}) {
    if (value.isEmpty) return 'sftp.nameEmpty'.tr;
    if (value.contains('/')) return 'sftp.nameSlash'.tr;
    if (value != original && entries.any((e) => e.name == value)) {
      return 'sftp.nameExists'.tr;
    }
    return null;
  }

  Future<void> createDir(BuildContext context) async {
    final h = host;
    if (h == null) return;
    final name = await showAppTextDialog(
      context,
      title: 'sftp.newDir'.tr,
      label: 'sftp.dirName'.tr,
      confirmLabel: 'common.create'.tr,
      validate: (v) => _validateName(v),
    );
    if (name == null) return;
    try {
      await Engine.instance.webdav.createDir(h, join(name));
      await load();
      AppToast.success('sftp.dirCreated'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (e) {
      AppToast.error(DartWebdavApi.describeError(e));
    }
  }

  Future<void> rename(BuildContext context, WebdavEntry e) async {
    final h = host;
    if (h == null) return;
    final name = await showAppTextDialog(
      context,
      title: 'sftp.rename'.tr,
      label: 'sftp.newName'.tr,
      initialValue: e.name,
      confirmLabel: 'common.save'.tr,
      validate: (v) => _validateName(v, original: e.name),
    );
    if (name == null || name == e.name) return;
    try {
      await Engine.instance.webdav.rename(
        h,
        e.path,
        join(name),
        isDir: e.isDir,
      );
      await load();
      AppToast.success('sftp.renamed'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartWebdavApi.describeError(err));
    }
  }

  Future<void> delete(BuildContext context, WebdavEntry e) async {
    final h = host;
    if (h == null) return;
    final ok = await showAppConfirm(
      context,
      title: 'sftp.deleteTitle'.tr,
      message: e.isDir
          ? 'sftp.deleteDirMessage'.trParams({'name': e.name})
          : 'sftp.deleteFileMessage'.trParams({'name': e.name}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    try {
      await Engine.instance.webdav.remove(h, e);
      await load();
      AppToast.success('sftp.deleted'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartWebdavApi.describeError(err));
    }
  }

  Future<void> download(WebdavEntry e) async {
    final h = host;
    if (h == null || !e.isFile) return;
    try {
      final store = Get.find<DownloadsController>().store;
      final localPath = await store.downloadPath(h.id, e.name);
      await Engine.instance.transfers.webdavDownload(
        h,
        e.path,
        localPath,
        totalSize: e.size,
      );
      AppToast.success('sftp.addedToTransfers'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartWebdavApi.describeError(err));
    }
  }

  Future<void> batchDownload() async {
    final h = host;
    if (h == null) return;
    final files = visible
        .where((e) => selected.contains(e.name) && e.isFile)
        .toList();
    if (files.isEmpty) return;
    final store = Get.find<DownloadsController>().store;
    for (final e in files) {
      final localPath = await store.downloadPath(h.id, e.name);
      await Engine.instance.transfers.webdavDownload(
        h,
        e.path,
        localPath,
        totalSize: e.size,
      );
    }
    AppToast.success('sftp.addedToTransfers'.tr);
    exitSelect();
  }

  Future<void> batchDelete(BuildContext context) async {
    final h = host;
    if (h == null) return;
    final items = visible.where((e) => selected.contains(e.name)).toList();
    if (items.isEmpty) return;
    final ok = await showAppConfirm(
      context,
      title: 'sftp.deleteTitle'.tr,
      message: 'sftp.batchDeleteMessage'.trParams({'count': '${items.length}'}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    var failed = 0;
    for (final e in items) {
      try {
        await Engine.instance.webdav.remove(h, e);
      } catch (_) {
        failed++;
      }
    }
    exitSelect();
    await load();
    if (failed > 0) {
      AppToast.error('sftp.batchDeleteFailed'.trParams({'n': '$failed'}));
    } else {
      AppToast.success('sftp.deleted'.tr);
    }
  }

  Future<void> upload() async {
    final h = host;
    if (h == null) return;
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    uploading.value = true;
    try {
      for (final file in files) {
        final size = await file.length() ?? 0;
        await Engine.instance.transfers.webdavUpload(
          h,
          join(file.name),
          size,
          file.readAsByteStream(),
        );
      }
      AppToast.success('sftp.addedToTransfers'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('sftp.uploadFailed'.tr);
    } finally {
      uploading.value = false;
    }
  }

  Future<WebdavEntry?> loadDetail(WebdavEntry e) async {
    final h = host;
    if (h == null) return null;
    try {
      return await Engine.instance.webdav.stat(h, e.path);
    } catch (_) {
      return null;
    }
  }

  String entryUrl(WebdavEntry e) {
    final h = host;
    if (h == null) return e.path;
    try {
      return Engine.instance.webdav.absoluteUrl(h, e.path);
    } catch (_) {
      return e.path;
    }
  }

  void copyPath(WebdavEntry e) {
    Clipboard.setData(ClipboardData(text: e.path));
    AppToast.success('common.copied'.tr);
  }

  void copyUrl(WebdavEntry e) {
    Clipboard.setData(ClipboardData(text: entryUrl(e)));
    AppToast.success('common.copied'.tr);
  }
}
