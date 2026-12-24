import 'dart:async';

import 'package:get/get.dart';

import '../engine/api.dart';
import 'downloads_controller.dart';
import 'sessions_controller.dart';

/// 全局传输表（§5.6）：进度事件 ≤4/s/任务，角标 = 进行中数量。
class TransfersController extends GetxController {
  final tasks = <TransferProgress>[].obs;
  final selecting = false.obs;
  final selected = <String>{}.obs;
  final Map<String, Rx<TransferProgress>> _progressById = {};
  StreamSubscription<TransferProgress>? _sub;

  TransfersApi get _api => Engine.instance.transfers;

  @override
  void onInit() {
    super.onInit();
    _sub = _api.onProgress.listen(_upsert);
    _api.list().then((list) {
      final ids = list.map((task) => task.id).toSet();
      _progressById.removeWhere((id, _) => !ids.contains(id));
      for (final task in list) {
        final progress = _progressById[task.id];
        if (progress == null) {
          _progressById[task.id] = task.obs;
        } else {
          progress.value = task;
        }
      }
      tasks.value = list.toList(growable: true);
    });
  }

  @override
  void onClose() {
    _sub?.cancel();
    _progressById.clear();
    super.onClose();
  }

  Rx<TransferProgress> progressOf(String id) {
    final progress = _progressById[id];
    if (progress == null) {
      throw StateError('Unknown transfer task: $id');
    }
    return progress;
  }

  void _upsert(TransferProgress p) {
    final idx = tasks.indexWhere((t) => t.id == p.id);
    if (idx >= 0) {
      final progress = _progressById[p.id] ??= tasks[idx].obs;
      final stateChanged = progress.value.state != p.state;
      progress.value = p;
      // The list is the structural snapshot used for grouping and sorting.
      // Per-byte changes stay in the per-task Rx and update only that card.
      if (stateChanged) tasks[idx] = p;
    } else {
      _progressById[p.id] = p.obs;
      tasks.add(p);
    }
  }

  /// 是否属于可删除的已结束记录（进行中/排队中需先取消）。
  static bool isDeletable(TransferProgress p) =>
      p.state == TransferState.done ||
      p.state == TransferState.failed ||
      p.state == TransferState.cancelled;

  /// 是否关联已落盘的本地下载文件。
  static bool hasDownloadedFile(TransferProgress p) =>
      p.state == TransferState.done &&
      p.direction == TransferDirection.down &&
      p.localPath.isNotEmpty;

  int get activeCount => tasks
      .where(
        (t) =>
            t.state == TransferState.queued || t.state == TransferState.running,
      )
      .length;

  List<TransferProgress> get deletableTasks =>
      tasks.where(isDeletable).toList();

  List<TransferProgress> get selectedTasks =>
      tasks.where((t) => selected.contains(t.id) && isDeletable(t)).toList();

  bool get allDeletableSelected {
    final all = deletableTasks;
    return all.isNotEmpty && all.every((t) => selected.contains(t.id));
  }

  void enterSelect([String? initialId]) {
    selecting.value = true;
    selected.clear();
    if (initialId != null) {
      final hit = tasks.firstWhereOrNull((t) => t.id == initialId);
      if (hit != null && isDeletable(hit)) {
        selected.add(initialId);
      }
    }
  }

  void exitSelect() {
    selecting.value = false;
    selected.clear();
  }

  void toggleSelect(String id) {
    if (selected.contains(id)) {
      selected.remove(id);
    } else {
      selected.add(id);
    }
  }

  void toggleSelectAll() {
    final ids = deletableTasks.map((t) => t.id).toSet();
    if (ids.isEmpty) return;
    if (ids.every(selected.contains)) {
      selected.clear();
    } else {
      selected.assignAll(ids);
    }
  }

  String? sessionHostId(String sessionId) {
    if (sessionId.startsWith('s3:')) return sessionId.substring(3);
    if (sessionId.startsWith('webdav:')) return sessionId.substring(7);
    if (sessionId.startsWith('ftp:')) return sessionId.substring(4);
    return Get.find<SessionsController>().hostIdOfSession(sessionId);
  }

  /// 展示排序：进行中（running/queued）置顶，其余按时间倒序。
  List<TransferProgress> get sorted {
    final list = tasks.toList();
    int rank(TransferState s) => switch (s) {
      TransferState.running => 0,
      TransferState.queued => 1,
      TransferState.failed => 2,
      TransferState.done => 3,
      TransferState.cancelled => 4,
    };
    list.sort((a, b) {
      final r = rank(a.state).compareTo(rank(b.state));
      if (r != 0) return r;
      return (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));
    });
    return list;
  }

  void cancel(String id) => _api.cancel(id);

  Future<void> retry(String id) => _api.retry(id);

  /// 删除单条记录（仅删记录本身）。
  void remove(String id) {
    _api.remove(id);
    tasks.removeWhere((t) => t.id == id);
    _progressById.remove(id);
    selected.remove(id);
    if (selecting.value && deletableTasks.isEmpty) {
      selecting.value = false;
    }
  }

  /// 删除单条或多条已结束记录，可选同时删除对应的已下载本地文件。
  Future<({int records, int files})> removeTasks(
    Iterable<TransferProgress> targets, {
    bool deleteLocalFiles = false,
  }) async {
    final list = <TransferProgress>[];
    final seenIds = <String>{};
    for (final t in targets) {
      if (isDeletable(t) && seenIds.add(t.id)) {
        list.add(t);
      }
    }
    if (list.isEmpty) return (records: 0, files: 0);

    var deletedFiles = 0;
    if (deleteLocalFiles) {
      final paths = list
          .where(hasDownloadedFile)
          .map((t) => t.localPath)
          .toSet();
      if (paths.isNotEmpty && Get.isRegistered<DownloadsController>()) {
        await Get.find<DownloadsController>().deleteMany(paths);
        deletedFiles = paths.length;
      }
    }

    for (final t in list) {
      _api.remove(t.id);
    }
    final removedIds = list.map((t) => t.id).toSet();
    tasks.removeWhere((t) => removedIds.contains(t.id));
    _progressById.removeWhere((id, _) => removedIds.contains(id));
    selected.removeAll(removedIds);
    if (selecting.value && deletableTasks.isEmpty) {
      selecting.value = false;
    }
    return (records: list.length, files: deletedFiles);
  }

  /// 清空全部已结束记录，可选同时删除对应的已下载本地文件。
  Future<({int records, int files})> clearFinishedTasks({
    bool deleteLocalFiles = false,
  }) async {
    final res = await removeTasks(
      deletableTasks,
      deleteLocalFiles: deleteLocalFiles,
    );
    _api.clearFinished();
    return res;
  }

  void clearFinished() {
    _api.clearFinished();
    final removedIds = tasks.where(isDeletable).map((t) => t.id).toSet();
    tasks.removeWhere(isDeletable);
    _progressById.removeWhere((id, _) => removedIds.contains(id));
    selected.clear();
    selecting.value = false;
  }
}
