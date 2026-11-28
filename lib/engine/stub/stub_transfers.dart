import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../api.dart';
import '../file_store_base.dart';
import 'stub_sftp.dart';

/// 占位传输引擎：进度节流 ≤4 次/秒/任务（§3.5），
/// 同一连接最多 2 个并行传输、其余排队（§5.6 设计常量）。
class StubTransfersApi implements TransfersApi {
  StubTransfersApi(this._files, this._fsResolver, this._hostLabelResolver);

  static const int maxParallelPerSession = 2;
  static const Duration tick = Duration(milliseconds: 250);

  final FileStore _files;
  final StubFs? Function(String sessionId) _fsResolver;
  final String Function(String sessionId) _hostLabelResolver;

  final Map<String, TransferProgress> _tasks = {};
  final Map<String, Timer> _timers = {};
  final Map<String, _Stage> _stages = {};
  final _progress = StreamController<TransferProgress>.broadcast();
  int _seq = 0;

  @override
  Stream<TransferProgress> get onProgress => _progress.stream;

  void _emit(TransferProgress p) {
    _tasks[p.id] = p;
    if (!_progress.isClosed) _progress.add(p);
  }

  int _runningCount(String sessionId) => _tasks.values
      .where(
        (t) => t.sessionId == sessionId && t.state == TransferState.running,
      )
      .length;

  void _pump() {
    for (final t in _tasks.values.toList()) {
      if (t.state != TransferState.queued) continue;
      if (_runningCount(t.sessionId) >= maxParallelPerSession) continue;
      _start(t.id);
    }
  }

  void _start(String id) {
    final t = _tasks[id];
    if (t == null) return;
    final fs = _fsResolver(t.sessionId);
    if (fs == null) {
      _emit(t.copyWith(state: TransferState.failed, error: '连接中断'));
      return;
    }
    _emit(t.copyWith(state: TransferState.running));
    final step = (t.total / 16).ceil().clamp(1, 1 << 30);
    _timers[id] = Timer.periodic(tick, (timer) {
      final current = _tasks[id];
      if (current == null || current.state != TransferState.running) {
        timer.cancel();
        return;
      }
      final done = (current.done + step).clamp(0, current.total);
      if (done >= current.total) {
        timer.cancel();
        _timers.remove(id);
        _finish(current, fs);
      } else {
        _emit(
          current.copyWith(
            done: done,
            bytesPerSec: step * (1000 ~/ tick.inMilliseconds),
          ),
        );
      }
    });
  }

  void _finish(TransferProgress t, StubFs fs) {
    try {
      if (t.direction == TransferDirection.down) {
        final bytes = fs.readBytes(t.remotePath);
        _files.writeBytes(t.localPath, bytes);
      } else {
        fs.writeRemote(t.remotePath, fs.readBytes(t.remotePath));
      }
      _emit(
        t.copyWith(done: t.total, state: TransferState.done, bytesPerSec: 0),
      );
    } catch (_) {
      _emit(t.copyWith(state: TransferState.failed, error: '写盘失败'));
    }
    _pump();
  }

  @override
  Future<String> download(
    String sessionId,
    String remotePath,
    String localPath,
  ) async {
    final fs = _fsResolver(sessionId);
    final id = 't${++_seq}';
    final total = fs?.node(remotePath)?.size ?? 0;
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        sessionId: sessionId,
        remotePath: remotePath,
        localPath: localPath,
        done: 0,
        total: total,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: _hostLabelResolver(sessionId),
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  Future<String> uploadStage(
    String sessionId,
    String remotePath,
    int totalSize,
  ) async {
    final id = 'st${++_seq}';
    _stages[id] = _Stage(
      sessionId: sessionId,
      remotePath: remotePath,
      totalSize: totalSize,
    );
    return id;
  }

  @override
  Future<void> uploadChunk(String stageId, String dataBase64) async {
    final stage = _stages[stageId];
    if (stage == null) throw StateError('unknown stage');
    stage.bytes.add(base64Decode(dataBase64));
  }

  @override
  Future<String> uploadCommit(String stageId) async {
    final stage = _stages.remove(stageId);
    if (stage == null) throw StateError('unknown stage');
    final fs = _fsResolver(stage.sessionId);
    fs?.writeRemote(stage.remotePath, stage.bytes.toBytes());
    final id = 't${++_seq}';
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.up,
        sessionId: stage.sessionId,
        remotePath: stage.remotePath,
        localPath: '',
        done: 0,
        total: stage.totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: _hostLabelResolver(stage.sessionId),
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  void uploadAbort(String stageId) {
    _stages.remove(stageId);
  }

  @override
  void cancel(String transferId) {
    final t = _tasks[transferId];
    if (t == null) return;
    if (t.state != TransferState.queued && t.state != TransferState.running) {
      return;
    }
    _timers.remove(transferId)?.cancel();
    _emit(t.copyWith(state: TransferState.cancelled, bytesPerSec: 0));
    _pump();
  }

  @override
  Future<String> retry(String transferId) async {
    final t = _tasks[transferId];
    if (t == null) throw StateError('unknown transfer');
    _emit(
      t.copyWith(
        done: 0,
        state: TransferState.queued,
        bytesPerSec: 0,
        error: '',
      ),
    );
    _pump();
    return transferId;
  }

  @override
  Future<List<TransferProgress>> list() async {
    final values = _tasks.values.toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    return values;
  }

  @override
  void clearFinished() {
    _tasks.removeWhere(
      (_, t) =>
          t.state == TransferState.done ||
          t.state == TransferState.failed ||
          t.state == TransferState.cancelled,
    );
  }

  @override
  void remove(String transferId) {
    final t = _tasks[transferId];
    if (t == null) return;
    if (t.state != TransferState.done &&
        t.state != TransferState.failed &&
        t.state != TransferState.cancelled) {
      return;
    }
    _tasks.remove(transferId);
  }

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _progress.close();
  }
}

class _Stage {
  _Stage({
    required this.sessionId,
    required this.remotePath,
    required this.totalSize,
  });

  final String sessionId;
  final String remotePath;
  final int totalSize;
  final BytesBuilder bytes = BytesBuilder();
}
