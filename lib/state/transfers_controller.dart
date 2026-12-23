import 'dart:async';

import 'package:get/get.dart';

import '../engine/api.dart';
import 'sessions_controller.dart';

/// 全局传输表（§5.6）：进度事件 ≤4/s/任务，角标 = 进行中数量。
class TransfersController extends GetxController {
  final tasks = <TransferProgress>[].obs;
  StreamSubscription<TransferProgress>? _sub;

  TransfersApi get _api => Engine.instance.transfers;

  @override
  void onInit() {
    super.onInit();
    _sub = _api.onProgress.listen(_upsert);
    _api.list().then((list) => tasks.assignAll(list));
  }

  @override
  void onClose() {
    _sub?.cancel();
    super.onClose();
  }

  void _upsert(TransferProgress p) {
    final idx = tasks.indexWhere((t) => t.id == p.id);
    if (idx >= 0) {
      tasks[idx] = p;
    } else {
      tasks.add(p);
    }
  }

  int get activeCount => tasks
      .where(
        (t) =>
            t.state == TransferState.queued || t.state == TransferState.running,
      )
      .length;

  String? sessionHostId(String sessionId) {
    if (sessionId.startsWith('s3:')) return sessionId.substring(3);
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

  /// 删除单条记录（不删本地文件，文件管理在存储页 §5.8）。
  void remove(String id) {
    _api.remove(id);
    tasks.removeWhere((t) => t.id == id);
  }

  void clearFinished() {
    _api.clearFinished();
    tasks.removeWhere(
      (t) =>
          t.state == TransferState.done ||
          t.state == TransferState.failed ||
          t.state == TransferState.cancelled,
    );
  }
}
