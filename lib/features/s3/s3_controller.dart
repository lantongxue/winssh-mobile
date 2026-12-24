import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../domain/s3.dart';
import '../../engine/api.dart';
import '../../engine/s3/dart_s3_api.dart';
import '../../state/downloads_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/toast.dart';

/// S3 对象排序键：存储桶与目录恒在前，组内按此键排序，名称升序兜底。
enum S3Sort { name, size, time }

/// S3 对象浏览器控制器（支持留在全局会话中，保留深层路径与已加载目录缓存）。
///
/// - 固定桶模式：`/` 即该桶根，可直接上传、新建目录、重命名、删除、批量操作；
/// - 根模式（未填 Bucket）：`/` 只读列出全部存储桶（不支持新建/删除桶），
///   点进任意存储桶后解锁全部对象管理能力。
class S3Controller extends GetxController {
  S3Controller({this.initialHostId, this.initialPath, this.initialSessionId});

  final String? initialHostId;
  final String? initialPath;
  final String? initialSessionId;

  String hostId = '';
  SessionEntry? sessionEntry;

  final path = '/'.obs;
  final entries = <S3Entry>[].obs;
  final loading = false.obs;
  final error = RxnString();
  final uploading = false.obs;

  final sort = S3Sort.name.obs;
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

  bool get isRootMode {
    final h = host;
    return h != null && DartS3Api.isRootMode(h);
  }

  /// 当前是否正处于根模式的存储桶列表根目录（只读）。
  bool get isAtRootList => isRootMode && path.value == '/';

  /// 当前路径是否允许写入操作（上传 / 新建目录 / 多选删除）。
  bool get canWrite => host != null && !isAtRootList;

  /// 当前所在的存储桶名；根模式停留在 `/` 时返回 null。
  String? get currentBucket {
    final h = host;
    if (h == null) return null;
    final fixed = h.s3Settings.bucket.trim();
    if (fixed.isNotEmpty) return fixed;
    if (path.value == '/') return null;
    final segs = segments;
    return segs.isEmpty ? null : segs.first;
  }

  /// 当前面板路径的所有段（不含空段）。
  List<String> get segments =>
      path.value.split('/').where((s) => s.isNotEmpty).toList(growable: false);

  /// 桶内前缀路径段（根模式下自动剥掉首段桶名）。
  List<String> get prefixSegments {
    final segs = segments;
    if (!isRootMode) return segs;
    if (segs.length <= 1) return const [];
    return segs.sublist(1);
  }

  /// 供导航栏副标题展示的解析后 Region。
  String get resolvedRegion {
    final h = host;
    if (h == null) return 'us-east-1';
    return resolveS3Region(h.s3Settings.region, h.hostname);
  }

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

    // 绑定或创建全局 S3 会话，离开页面后依然记住深层路径、排序、过滤与目录缓存。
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
          sessionEntry = sessions.openS3(h, initialPath: requestedPath);
        }
      }
    }

    var restoredFromCache = false;
    if (sessionEntry != null) {
      if (requestedPath != null && requestedPath.isNotEmpty) {
        final norm = normalizeS3PanelPath(requestedPath);
        path.value = norm;
        if (sessionEntry!.s3Path.value != norm) {
          sessionEntry!.s3Path.value = norm;
          sessionEntry!.s3Entries.clear();
        }
      } else {
        path.value = sessionEntry!.s3Path.value;
      }
      sort.value = S3Sort.values.firstWhere(
        (s) => s.name == sessionEntry!.s3SortName,
        orElse: () => S3Sort.name,
      );
      if (sessionEntry!.s3Filter.isNotEmpty) {
        filterQuery.value = sessionEntry!.s3Filter;
        filterCtrl.text = sessionEntry!.s3Filter;
        searchOpen.value = true;
      }
      if (sessionEntry!.s3Entries.isNotEmpty) {
        entries.assignAll(sessionEntry!.s3Entries);
        restoredFromCache = true;
      }
    } else if (requestedPath != null && requestedPath.isNotEmpty) {
      path.value = normalizeS3PanelPath(requestedPath);
    }

    // 同一台 S3 主机、同一目标目录上传完成即自动刷新列表。
    _transferSub = Engine.instance.transfers.onProgress.listen((p) {
      if (!p.isS3 ||
          p.sessionId != 's3:$hostId' ||
          p.direction != TransferDirection.up ||
          p.state != TransferState.done) {
        return;
      }
      final norm = normalizeS3PanelPath(p.remotePath);
      final idx = norm.lastIndexOf('/');
      final dir = idx <= 0 ? '/' : norm.substring(0, idx);
      if (dir == path.value) load();
    });

    if (hostId.isNotEmpty) {
      load(silent: restoredFromCache);
    }
  }

  @override
  void onClose() {
    _transferSub?.cancel();
    filterCtrl.dispose();
    super.onClose();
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
      final list = await Engine.instance.s3.list(h, targetPath);
      if (isClosed || path.value != targetPath) return;
      entries.assignAll(list);
      sessionEntry?.host = h;
      sessionEntry?.s3Path.value = targetPath;
      sessionEntry?.s3Entries.assignAll(list);
      selected.removeWhere((name) => !entries.any((e) => e.name == name));
    } on EngineException catch (e) {
      if (!isClosed && (!silent || entries.isEmpty)) error.value = e.message;
    } catch (e) {
      if (!isClosed && (!silent || entries.isEmpty)) {
        error.value = DartS3Api.describeError(e);
      }
    } finally {
      if (!isClosed && !silent) loading.value = false;
    }
  }

  /// 当前可见条目：应用前缀筛选 → 桶/目录恒在前 → 按排序键排序，名称升序兜底。
  List<S3Entry> get visible {
    final q = filterQuery.value.trim().toLowerCase();
    final list = q.isEmpty
        ? entries.toList()
        : entries
              .where(
                (e) =>
                    e.name.toLowerCase().contains(q) ||
                    e.key.toLowerCase().contains(q),
              )
              .toList();

    int kindRank(S3EntryKind k) => switch (k) {
      S3EntryKind.bucket => 0,
      S3EntryKind.dir => 1,
      S3EntryKind.file => 2,
    };

    list.sort((a, b) {
      final kr = kindRank(a.kind).compareTo(kindRank(b.kind));
      if (kr != 0) return kr;
      final primary = switch (sort.value) {
        S3Sort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        S3Sort.size => b.size.compareTo(a.size),
        S3Sort.time => (b.modified?.millisecondsSinceEpoch ?? 0).compareTo(
          a.modified?.millisecondsSinceEpoch ?? 0,
        ),
      };
      if (primary != 0) return primary;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  int get visibleDirCount =>
      visible.where((e) => e.isDir || e.isBucket).length;

  int get visibleTotalBytes => visible
      .where((e) => e.isFile)
      .fold<int>(0, (acc, e) => acc + e.size);

  // ── 筛选与排序 ───────────────────────────────────────────

  void openSearch() {
    searchOpen.value = true;
  }

  void closeSearch() {
    searchOpen.value = false;
    filterCtrl.clear();
    filterQuery.value = '';
    sessionEntry?.s3Filter = '';
  }

  void setFilter(String value) {
    filterQuery.value = value;
    sessionEntry?.s3Filter = value;
  }

  void setSort(S3Sort next) {
    sort.value = next;
    sessionEntry?.s3SortName = next.name;
  }

  void cycleSort() {
    setSort(
      switch (sort.value) {
        S3Sort.name => S3Sort.size,
        S3Sort.size => S3Sort.time,
        S3Sort.time => S3Sort.name,
      },
    );
  }

  // ── 多选模式（仅桶内可用）────────────────────────────────

  bool isSelected(String name) => selected.contains(name);

  void toggleSelect(String name) {
    if (!selected.remove(name)) selected.add(name);
  }

  void enterSelect() {
    if (!canWrite) return;
    selecting.value = true;
  }

  void exitSelect() {
    selecting.value = false;
    selected.clear();
  }

  void toggleSelectAll() {
    final names = visible
        .where((e) => !e.isBucket)
        .map((e) => e.name)
        .toSet();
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
    final normalized = normalizeS3PanelPath(nextPath);
    if (normalized == path.value) return;
    exitSelect();
    if (filterQuery.value.isNotEmpty) {
      filterCtrl.clear();
      filterQuery.value = '';
    }
    path.value = normalized;
    sessionEntry?.s3Path.value = normalized;
    sessionEntry?.s3Entries.clear();
    sessionEntry?.s3Filter = '';
    load();
  }

  void enter(S3Entry entry) {
    if (entry.isFile) return;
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

  void jumpToRootList() {
    if (!isRootMode) return;
    _navigateTo('/');
  }

  void jumpToBucketRoot() {
    final b = currentBucket;
    if (b == null) return;
    _navigateTo(isRootMode ? '/$b' : '/');
  }

  void jumpToPrefix(int index) {
    final segs = prefixSegments;
    if (index < 0 || index >= segs.length) return;
    final sub = segs.sublist(0, index + 1).join('/');
    if (isRootMode) {
      final b = currentBucket;
      if (b == null) return;
      _navigateTo('/$b/$sub');
    } else {
      _navigateTo('/$sub');
    }
  }

  // ── 对象 CRUD 与预签名 ───────────────────────────────────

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
    if (h == null || !canWrite) return;
    final name = await showAppTextDialog(
      context,
      title: 'sftp.newDir'.tr,
      label: 'sftp.dirName'.tr,
      confirmLabel: 'common.create'.tr,
      validate: (v) => _validateName(v),
    );
    if (name == null) return;
    try {
      await Engine.instance.s3.createDir(h, join(name));
      await load();
      AppToast.success('sftp.dirCreated'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (e) {
      AppToast.error(DartS3Api.describeError(e));
    }
  }

  Future<void> rename(BuildContext context, S3Entry e) async {
    final h = host;
    if (h == null || e.isBucket) return;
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
      await Engine.instance.s3.rename(h, e.path, join(name));
      await load();
      AppToast.success('sftp.renamed'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartS3Api.describeError(err));
    }
  }

  Future<void> delete(BuildContext context, S3Entry e) async {
    final h = host;
    if (h == null || e.isBucket) return;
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
      await Engine.instance.s3.remove(h, e);
      await load();
      AppToast.success('sftp.deleted'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartS3Api.describeError(err));
    }
  }

  Future<void> download(S3Entry e) async {
    final h = host;
    if (h == null || !e.isFile) return;
    try {
      final store = Get.find<DownloadsController>().store;
      final localPath = await store.downloadPath(h.id, e.name);
      await Engine.instance.transfers.s3Download(
        h,
        e.path,
        localPath,
        totalSize: e.size,
      );
      AppToast.success('sftp.addedToTransfers'.tr);
    } on EngineException catch (err) {
      AppToast.error(err.message);
    } catch (err) {
      AppToast.error(DartS3Api.describeError(err));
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
      await Engine.instance.transfers.s3Download(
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
    final items = visible
        .where((e) => selected.contains(e.name) && !e.isBucket)
        .toList();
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
        await Engine.instance.s3.remove(h, e);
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
    if (h == null || !canWrite) return;
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    uploading.value = true;
    try {
      for (final file in files) {
        final size = await file.length() ?? 0;
        await Engine.instance.transfers.s3Upload(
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

  Future<S3ObjectDetail?> loadDetail(S3Entry e) async {
    final h = host;
    if (h == null || !e.isFile) return null;
    try {
      return await Engine.instance.s3.stat(h, e.path);
    } catch (_) {
      return null;
    }
  }

  Future<String> presignUrl(S3Entry e, Duration expires) async {
    final h = host;
    if (h == null) {
      throw const EngineException('找不到该 S3 主机配置');
    }
    return Engine.instance.s3.presignGetUrl(h, e.path, expires: expires);
  }

  void copyKey(S3Entry e) {
    Clipboard.setData(ClipboardData(text: e.key.isEmpty ? e.bucket : e.key));
    AppToast.success('common.copied'.tr);
  }

  void copyS3Uri(S3Entry e) {
    Clipboard.setData(ClipboardData(text: e.s3Uri));
    AppToast.success('common.copied'.tr);
  }
}
