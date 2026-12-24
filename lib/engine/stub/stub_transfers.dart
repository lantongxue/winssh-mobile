import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../domain/webdav.dart';
import '../api.dart';
import '../file_store_base.dart';
import '../s3/dart_s3_api.dart';
import 'stub_s3.dart';
import 'stub_sftp.dart';
import 'stub_webdav.dart';

/// 占位传输引擎：进度节流 ≤4 次/秒/任务（§3.5），
/// 同一连接最多 2 个并行传输、其余排队（§5.6 设计常量）。
class StubTransfersApi implements TransfersApi, FtpTransfersApi {
  StubTransfersApi(
    this._files,
    this._fsResolver,
    this._hostLabelResolver, {
    this.s3,
    this.webdav,
    this.ftp,
  });

  static const int maxParallelPerSession = 2;
  static const Duration tick = Duration(milliseconds: 250);

  final FileStore _files;
  final StubFs? Function(String sessionId) _fsResolver;
  final String Function(String sessionId) _hostLabelResolver;
  final StubS3Api? s3;
  final StubWebdavApi? webdav;
  final FtpApi? ftp;

  final Map<String, TransferProgress> _tasks = {};
  final Map<String, Timer> _timers = {};
  final Map<String, _Stage> _stages = {};
  final Map<String, HostRow> _s3Hosts = {};
  final Map<String, Uint8List> _s3Payloads = {};
  final Map<String, HostRow> _webdavHosts = {};
  final Map<String, Uint8List> _webdavPayloads = {};
  final Map<String, HostRow> _ftpHosts = {};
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
    if (t.isS3) {
      _startS3(t);
      return;
    }
    if (t.isWebdav) {
      _startWebdav(t);
      return;
    }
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

  void _startS3(TransferProgress t) {
    final s3Api = s3;
    final host = _s3Hosts[t.id];
    if (s3Api == null || host == null) {
      _emit(t.copyWith(state: TransferState.failed, error: 'S3 引擎未初始化'));
      return;
    }
    _emit(t.copyWith(state: TransferState.running));
    final step = (t.total / 4).ceil().clamp(1, 1 << 30);
    _timers[t.id] = Timer.periodic(tick, (timer) {
      final current = _tasks[t.id];
      if (current == null || current.state != TransferState.running) {
        timer.cancel();
        return;
      }
      final done = (current.done + step).clamp(0, current.total);
      if (done >= current.total) {
        timer.cancel();
        _timers.remove(t.id);
        try {
          if (current.direction == TransferDirection.down) {
            final bytes = s3Api.readBytes(host, current.remotePath);
            _files.writeBytes(current.localPath, bytes);
          } else {
            final payload = _s3Payloads.remove(current.id) ?? Uint8List(0);
            s3Api.writeBytes(host, current.remotePath, payload);
          }
          _emit(
            current.copyWith(
              done: current.total,
              state: TransferState.done,
              bytesPerSec: 0,
            ),
          );
        } catch (e) {
          _emit(current.copyWith(state: TransferState.failed, error: '$e'));
        }
        _pump();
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

  void _startWebdav(TransferProgress t) {
    final webdavApi = webdav;
    final host = _webdavHosts[t.id];
    if (webdavApi == null || host == null) {
      _emit(t.copyWith(state: TransferState.failed, error: 'WebDAV 引擎未初始化'));
      return;
    }
    _emit(t.copyWith(state: TransferState.running));
    final step = (t.total / 4).ceil().clamp(1, 1 << 30);
    _timers[t.id] = Timer.periodic(tick, (timer) {
      final current = _tasks[t.id];
      if (current == null || current.state != TransferState.running) {
        timer.cancel();
        return;
      }
      final done = (current.done + step).clamp(0, current.total);
      if (done >= current.total) {
        timer.cancel();
        _timers.remove(t.id);
        try {
          if (current.direction == TransferDirection.down) {
            final bytes = webdavApi.readBytes(host, current.remotePath);
            _files.writeBytes(current.localPath, bytes);
          } else {
            final payload = _webdavPayloads.remove(current.id) ?? Uint8List(0);
            webdavApi.writeBytes(host, current.remotePath, payload);
          }
          _emit(
            current.copyWith(
              done: current.total,
              state: TransferState.done,
              bytesPerSec: 0,
            ),
          );
        } catch (e) {
          _emit(current.copyWith(state: TransferState.failed, error: '$e'));
        }
        _pump();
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
        protocol: sessionId.startsWith('ftp_')
            ? TransferProtocol.ftp
            : TransferProtocol.sftp,
        sessionId: sessionId,
        remotePath: remotePath,
        localPath: localPath,
        done: 0,
        total: total,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: _hostLabel(sessionId),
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
        protocol: stage.sessionId.startsWith('ftp_')
            ? TransferProtocol.ftp
            : TransferProtocol.sftp,
        sessionId: stage.sessionId,
        remotePath: stage.remotePath,
        localPath: '',
        done: 0,
        total: stage.totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: _hostLabel(stage.sessionId),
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
  Future<String> s3Download(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  }) async {
    final loc = DartS3Api.locateObject(host, panelPath);
    final id = 't${++_seq}';
    var total = totalSize;
    if (total == 0 && s3 != null) {
      try {
        total = s3!.readBytes(host, panelPath).length;
      } catch (_) {}
    }
    _s3Hosts[id] = host;
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: TransferProtocol.s3,
        sessionId: 's3:${host.id}',
        remotePath: panelPath,
        localPath: localPath,
        done: 0,
        total: total,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: '${host.displayName} · ${loc.bucket}',
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  Future<String> s3Upload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  ) async {
    final loc = DartS3Api.locateObject(host, panelPath);
    final builder = BytesBuilder();
    await for (final chunk in data) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    final id = 't${++_seq}';
    _s3Hosts[id] = host;
    _s3Payloads[id] = bytes;
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.up,
        protocol: TransferProtocol.s3,
        sessionId: 's3:${host.id}',
        remotePath: panelPath,
        localPath: '',
        done: 0,
        total: bytes.isNotEmpty ? bytes.length : totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: '${host.displayName} · ${loc.bucket}',
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  Future<String> webdavDownload(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  }) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    final id = 't${++_seq}';
    var total = totalSize;
    if (total == 0 && webdav != null) {
      try {
        total = webdav!.readBytes(host, norm).length;
      } catch (_) {}
    }
    _webdavHosts[id] = host;
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: TransferProtocol.webdav,
        sessionId: 'webdav:${host.id}',
        remotePath: norm,
        localPath: localPath,
        done: 0,
        total: total,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: host.displayName,
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  Future<String> webdavUpload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  ) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    final builder = BytesBuilder();
    await for (final chunk in data) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    final id = 't${++_seq}';
    _webdavHosts[id] = host;
    _webdavPayloads[id] = bytes;
    _emit(
      TransferProgress(
        id: id,
        direction: TransferDirection.up,
        protocol: TransferProtocol.webdav,
        sessionId: 'webdav:${host.id}',
        remotePath: norm,
        localPath: '',
        done: 0,
        total: bytes.isNotEmpty ? bytes.length : totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: host.displayName,
        createdAt: DateTime.now(),
      ),
    );
    _pump();
    return id;
  }

  @override
  Future<String> ftpDownload(
    HostRow host,
    String remotePath,
    String localPath, {
    int totalSize = 0,
  }) async {
    final sessionId = await _prepareFtpSession(host);
    return download(sessionId, remotePath, localPath);
  }

  @override
  Future<String> ftpUpload(
    HostRow host,
    String remotePath,
    int totalSize,
    Stream<Uint8List> data,
  ) async {
    final sessionId = await _prepareFtpSession(host);
    final stageId = await uploadStage(sessionId, remotePath, totalSize);
    try {
      await for (final chunk in data) {
        if (chunk.isEmpty) continue;
        await uploadChunk(stageId, base64Encode(chunk));
      }
      return await uploadCommit(stageId);
    } catch (_) {
      uploadAbort(stageId);
      rethrow;
    }
  }

  Future<String> _prepareFtpSession(HostRow host) async {
    final ftpApi = ftp;
    if (ftpApi == null) {
      throw const EngineUnavailableException('测试引擎不执行 FTP 文件传输');
    }
    final sessionId = 'ftp_transfer_${host.id}';
    final channel = await ftpApi.openTransfer(host);
    channel.close();
    _ftpHosts[sessionId] = host;
    return sessionId;
  }

  @override
  void cancel(String transferId) {
    final t = _tasks[transferId];
    if (t == null) return;
    if (t.state != TransferState.queued && t.state != TransferState.running) {
      return;
    }
    _timers.remove(transferId)?.cancel();
    _s3Payloads.remove(transferId);
    _webdavPayloads.remove(transferId);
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
    final removedIds = _tasks.entries
        .where(
          (e) =>
              e.value.state == TransferState.done ||
              e.value.state == TransferState.failed ||
              e.value.state == TransferState.cancelled,
        )
        .map((e) => e.key)
        .toList();
    for (final id in removedIds) {
      _tasks.remove(id);
      _s3Hosts.remove(id);
      _s3Payloads.remove(id);
      _webdavHosts.remove(id);
      _webdavPayloads.remove(id);
    }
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
    _s3Hosts.remove(transferId);
    _s3Payloads.remove(transferId);
    _webdavHosts.remove(transferId);
    _webdavPayloads.remove(transferId);
  }

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _progress.close();
  }

  String _hostLabel(String sessionId) =>
      _ftpHosts[sessionId]?.displayName ?? _hostLabelResolver(sessionId);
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
