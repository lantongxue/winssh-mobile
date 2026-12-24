/// 真实传输引擎（design §5.6 / §8.2 / §8.3）。
///
/// - 下载：独立 SFTP channel 流式写盘，不经内存缓冲；
/// - 上传：UI 分块暂存到磁盘 → commit 后独立 channel 流式上传；
/// - 同一连接最多 2 个并行，其余排队；进度节流 ≤4 次/秒/任务；
/// - 取消立即生效（关闭/中止底层 SFTP 操作），下载残file即删。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart' as ssh2;
import 'package:path_provider/path_provider.dart';
import 'package:webdav_client_plus/webdav_client_plus.dart' as wdav;

import '../../domain/webdav.dart';
import '../api.dart';
import '../s3/dart_s3_api.dart';
import '../s3/s3_client.dart';
import '../ssh/dart_ssh_api.dart';
import '../ssh/dart_ssh_session.dart';
import '../webdav/dart_webdav_api.dart';

class DartTransfersApi implements TransfersApi, FtpTransfersApi {
  DartTransfersApi(
    this._ssh, {
    this._ftp,
    Future<Directory> Function()? stagingDir,
  }) : _stagingDirProvider = stagingDir;

  static const int maxParallelPerSession = 2;
  static const Duration _progressInterval = Duration(milliseconds: 250);

  /// S3 分片上传出厂片大小（8 MiB，与桌面端 `winssh-service/src/s3_service.rs` 同档）。
  static const int s3DefaultPartSize = 8 * 1024 * 1024;
  static const int s3MaxParts = 10000;
  static const Duration _s3AbortTimeout = Duration(seconds: 30);

  final DartSshApi _ssh;
  final FtpApi? _ftp;
  final Future<Directory> Function()? _stagingDirProvider;

  final Map<String, _Task> _tasks = {};
  final Map<String, _Stage> _stages = {};
  final _progressCtrl = StreamController<TransferProgress>.broadcast();
  int _seq = 0;
  Future<Directory>? _stagingDirFuture;

  @override
  Stream<TransferProgress> get onProgress => _progressCtrl.stream;

  // ── 上传暂存（§8.2）────────────────────────────────────────

  Future<Directory> _stagingDir() => _stagingDirFuture ??= _createStagingDir();

  Future<Directory> _createStagingDir() async {
    if (_stagingDirProvider != null) return _stagingDirProvider();
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}/winssh_staging');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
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
      ftpHost: _ftp?.hostForSession(sessionId),
    );
    return id;
  }

  @override
  Future<void> uploadChunk(String stageId, String dataBase64) async {
    final stage = _stages[stageId];
    if (stage == null) throw StateError('unknown stage');
    final bytes = base64Decode(dataBase64);
    final dir = await _stagingDir();
    stage.path ??= '${dir.path}/$stageId.part';
    stage.file ??= await File(stage.path!).open(mode: FileMode.write);
    await stage.file!.writeFrom(bytes);
  }

  @override
  Future<String> uploadCommit(String stageId) async {
    final stage = _stages.remove(stageId);
    if (stage == null) throw StateError('unknown stage');
    await stage.file?.close();
    stage.file = null;
    // 空文件也落一个 0 字节暂存文件，上传路径统一。
    if (stage.path == null) {
      final dir = await _stagingDir();
      stage.path = '${dir.path}/$stageId.part';
      await File(stage.path!).writeAsBytes(const []);
    }
    final id = 't${++_seq}';
    final task =
        _Task(
            TransferProgress(
              id: id,
              direction: TransferDirection.up,
              protocol: stage.ftpHost == null
                  ? TransferProtocol.sftp
                  : TransferProtocol.ftp,
              sessionId: stage.sessionId,
              remotePath: stage.remotePath,
              localPath: '',
              done: 0,
              total: stage.totalSize,
              bytesPerSec: 0,
              state: TransferState.queued,
              hostLabel:
                  stage.ftpHost?.displayName ?? _ssh.hostLabel(stage.sessionId),
              createdAt: DateTime.now(),
            ),
          )
          ..stagingPath = stage.path
          ..ftpHost = stage.ftpHost;
    _tasks[id] = task;
    _publish(task);
    _pump();
    return id;
  }

  @override
  void uploadAbort(String stageId) {
    final stage = _stages.remove(stageId);
    if (stage == null) return;
    unawaited(_closeStage(stage));
  }

  Future<void> _closeStage(_Stage stage) async {
    try {
      await stage.file?.close();
    } catch (_) {}
    stage.file = null;
    final path = stage.path;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  // ── 下载 / 上传任务 ────────────────────────────────────────

  @override
  Future<String> download(
    String sessionId,
    String remotePath,
    String localPath,
  ) async {
    final id = 't${++_seq}';
    final task = _Task(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: _ftp?.hostForSession(sessionId) == null
            ? TransferProtocol.sftp
            : TransferProtocol.ftp,
        sessionId: sessionId,
        remotePath: remotePath,
        localPath: localPath,
        done: 0,
        total: 0,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel:
            _ftp?.hostForSession(sessionId)?.displayName ??
            _ssh.hostLabel(sessionId),
        createdAt: DateTime.now(),
      ),
    );
    task.ftpHost = _ftp?.hostForSession(sessionId);
    _tasks[id] = task;
    _publish(task);
    _pump();
    return id;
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
    final task = _Task(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: TransferProtocol.s3,
        sessionId: 's3:${host.id}',
        remotePath: panelPath,
        localPath: localPath,
        done: 0,
        total: totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: '${host.displayName} · ${loc.bucket}',
        createdAt: DateTime.now(),
      ),
    )..s3Host = host;
    _tasks[id] = task;
    _publish(task);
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
    final dir = await _stagingDir();
    final seq = ++_seq;
    final stagingPath = '${dir.path}/s3_$seq.part';
    final raf = await File(stagingPath).open(mode: FileMode.write);
    var actualSize = 0;
    try {
      await for (final chunk in data) {
        if (chunk.isEmpty) continue;
        await raf.writeFrom(chunk);
        actualSize += chunk.length;
      }
      await raf.flush();
    } catch (_) {
      try {
        await raf.close();
      } catch (_) {}
      try {
        await File(stagingPath).delete();
      } catch (_) {}
      rethrow;
    }
    await raf.close();

    final finalSize = actualSize > 0 ? actualSize : totalSize;
    final id = 't${++_seq}';
    final task =
        _Task(
            TransferProgress(
              id: id,
              direction: TransferDirection.up,
              protocol: TransferProtocol.s3,
              sessionId: 's3:${host.id}',
              remotePath: panelPath,
              localPath: '',
              done: 0,
              total: finalSize,
              bytesPerSec: 0,
              state: TransferState.queued,
              hostLabel: '${host.displayName} · ${loc.bucket}',
              createdAt: DateTime.now(),
            ),
          )
          ..stagingPath = stagingPath
          ..s3Host = host;
    _tasks[id] = task;
    _publish(task);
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
    if (norm == '/') {
      throw const EngineException('不支持下载根目录');
    }
    DartWebdavApi.parseEndpointFor(host);
    final id = 't${++_seq}';
    final task = _Task(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: TransferProtocol.webdav,
        sessionId: 'webdav:${host.id}',
        remotePath: norm,
        localPath: localPath,
        done: 0,
        total: totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: host.displayName,
        createdAt: DateTime.now(),
      ),
    )..webdavHost = host;
    _tasks[id] = task;
    _publish(task);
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
    if (norm == '/') {
      throw const EngineException('不支持上传到根目录路径');
    }
    DartWebdavApi.parseEndpointFor(host);
    final dir = await _stagingDir();
    final seq = ++_seq;
    final stagingPath = '${dir.path}/webdav_$seq.part';
    final raf = await File(stagingPath).open(mode: FileMode.write);
    var actualSize = 0;
    try {
      await for (final chunk in data) {
        if (chunk.isEmpty) continue;
        await raf.writeFrom(chunk);
        actualSize += chunk.length;
      }
      await raf.flush();
    } catch (_) {
      try {
        await raf.close();
      } catch (_) {}
      try {
        await File(stagingPath).delete();
      } catch (_) {}
      rethrow;
    }
    await raf.close();

    final finalSize = actualSize > 0 ? actualSize : totalSize;
    final id = 't${++_seq}';
    final task =
        _Task(
            TransferProgress(
              id: id,
              direction: TransferDirection.up,
              protocol: TransferProtocol.webdav,
              sessionId: 'webdav:${host.id}',
              remotePath: norm,
              localPath: '',
              done: 0,
              total: finalSize,
              bytesPerSec: 0,
              state: TransferState.queued,
              hostLabel: host.displayName,
              createdAt: DateTime.now(),
            ),
          )
          ..stagingPath = stagingPath
          ..webdavHost = host;
    _tasks[id] = task;
    _publish(task);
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
    final id = 't${++_seq}';
    final task = _Task(
      TransferProgress(
        id: id,
        direction: TransferDirection.down,
        protocol: TransferProtocol.ftp,
        sessionId: 'ftp:${host.id}',
        remotePath: remotePath,
        localPath: localPath,
        done: 0,
        total: totalSize,
        bytesPerSec: 0,
        state: TransferState.queued,
        hostLabel: host.displayName,
        createdAt: DateTime.now(),
      ),
    )..ftpHost = host;
    _tasks[id] = task;
    _publish(task);
    _pump();
    return id;
  }

  @override
  Future<String> ftpUpload(
    HostRow host,
    String remotePath,
    int totalSize,
    Stream<Uint8List> data,
  ) async {
    final dir = await _stagingDir();
    final stagingPath = '${dir.path}/ftp_${++_seq}.part';
    final raf = await File(stagingPath).open(mode: FileMode.write);
    var actualSize = 0;
    try {
      await for (final chunk in data) {
        if (chunk.isEmpty) continue;
        await raf.writeFrom(chunk);
        actualSize += chunk.length;
      }
      await raf.flush();
    } catch (_) {
      try {
        await raf.close();
      } catch (_) {}
      try {
        await File(stagingPath).delete();
      } catch (_) {}
      rethrow;
    } finally {
      try {
        await raf.close();
      } catch (_) {}
    }
    final id = 't${++_seq}';
    final task =
        _Task(
            TransferProgress(
              id: id,
              direction: TransferDirection.up,
              protocol: TransferProtocol.ftp,
              sessionId: 'ftp:${host.id}',
              remotePath: remotePath,
              localPath: '',
              done: 0,
              total: actualSize > 0 ? actualSize : totalSize,
              bytesPerSec: 0,
              state: TransferState.queued,
              hostLabel: host.displayName,
              createdAt: DateTime.now(),
            ),
          )
          ..stagingPath = stagingPath
          ..ftpHost = host;
    _tasks[id] = task;
    _publish(task);
    _pump();
    return id;
  }

  int _runningCount(String sessionId) => _tasks.values
      .where(
        (t) =>
            t.progress.sessionId == sessionId &&
            t.progress.state == TransferState.running,
      )
      .length;

  void _pump() {
    for (final task in _tasks.values.toList()) {
      if (task.progress.state != TransferState.queued) continue;
      if (_runningCount(task.progress.sessionId) >= maxParallelPerSession) {
        continue;
      }
      _start(task);
    }
  }

  void _start(_Task task) {
    _setState(task, TransferState.running);
    task.lastTickMs = DateTime.now().millisecondsSinceEpoch;
    task.lastBytes = 0;
    final Future<void> run;
    if (task.progress.isS3) {
      run = task.progress.direction == TransferDirection.up
          ? _runS3Upload(task)
          : _runS3Download(task);
    } else if (task.progress.isWebdav) {
      run = task.progress.direction == TransferDirection.up
          ? _runWebdavUpload(task)
          : _runWebdavDownload(task);
    } else if (task.progress.isFtp) {
      run = task.progress.direction == TransferDirection.up
          ? _runFtpUpload(task)
          : _runFtpDownload(task);
    } else {
      run = task.progress.direction == TransferDirection.up
          ? _runUpload(task)
          : _runDownload(task);
    }
    unawaited(run.whenComplete(_pump));
  }

  Future<void> _runFtpDownload(_Task task) async {
    final host = task.ftpHost;
    final ftpApi = _ftp;
    if (host == null || ftpApi == null) {
      _fail(task, '缺少 FTP 主机配置');
      return;
    }
    FtpChannelApi? channel;
    try {
      if (task.cancelled) {
        _setState(task, TransferState.cancelled);
        return;
      }
      final local = File(task.progress.localPath);
      await local.parent.create(recursive: true);
      channel = await ftpApi.openTransfer(host);
      final active = channel;
      task.abort = () async {
        active.close();
      };
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        return;
      }
      await active.download(
        task.progress.remotePath,
        task.progress.localPath,
        onProgress: (done, total) {
          if (total > 0) _setTotal(task, total);
          _progress(task, done);
        },
      );
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
        return;
      }
      final total = task.progress.total;
      if (total > 0) _progress(task, total, force: true);
      _setState(task, TransferState.done);
    } catch (e) {
      await _deleteLocal(task.progress.localPath);
      if (task.cancelled) {
        _setState(task, TransferState.cancelled);
      } else {
        _fail(task, e is FileSystemException ? '写盘失败' : _ftpError(e));
      }
    } finally {
      task.abort = null;
      channel?.close();
    }
  }

  Future<void> _runFtpUpload(_Task task) async {
    final host = task.ftpHost;
    final ftpApi = _ftp;
    final stagingPath = task.stagingPath;
    if (host == null || ftpApi == null) {
      _fail(task, '缺少 FTP 主机配置');
      return;
    }
    if (stagingPath == null || !await File(stagingPath).exists()) {
      _fail(task, '暂存文件已丢失');
      return;
    }
    FtpChannelApi? channel;
    try {
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      final file = File(stagingPath);
      final total = await file.length();
      _setTotal(task, total);
      channel = await ftpApi.openTransfer(host);
      final active = channel;
      task.abort = () async {
        active.close();
      };
      if (task.cancelled) {
        await _deleteStaging(task);
        return;
      }
      await active.upload(
        stagingPath,
        task.progress.remotePath,
        onProgress: (done, size) {
          if (size > 0) _setTotal(task, size);
          _progress(task, done);
        },
      );
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      _progress(task, total, force: true);
      _setState(task, TransferState.done);
      await _deleteStaging(task);
    } catch (e) {
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
      } else {
        _fail(task, e is FileSystemException ? '读盘失败' : _ftpError(e));
      }
    } finally {
      task.abort = null;
      channel?.close();
    }
  }

  Future<void> _runWebdavDownload(_Task task) async {
    final host = task.webdavHost;
    if (host == null) {
      _fail(task, '缺少 WebDAV 主机配置');
      return;
    }
    final cancelToken = wdav.CancelToken();
    WebdavDownloadStream? downloadStream;
    IOSink? sink;
    try {
      if (task.cancelled) {
        _setState(task, TransferState.cancelled);
        return;
      }
      final local = File(task.progress.localPath);
      await local.parent.create(recursive: true);
      final target = sink = local.openWrite();
      task.abort = () async {
        if (!cancelToken.isCancelled) cancelToken.cancel('cancelled');
        downloadStream?.close();
        try {
          await target.close();
        } catch (_) {}
      };

      downloadStream = await DartWebdavApi.openDownloadStream(
        host,
        task.progress.remotePath,
        cancelToken: cancelToken,
      );
      if (downloadStream.contentLength != null &&
          downloadStream.contentLength! > 0) {
        _setTotal(task, downloadStream.contentLength!);
      }
      var downloaded = 0;
      await for (final chunk in downloadStream.stream) {
        if (task.cancelled) break;
        target.add(chunk);
        downloaded += chunk.length;
        _progress(task, downloaded);
      }
      await target.flush();
      await target.close();
      sink = null;
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
        return;
      }
      if (task.progress.total == 0 && downloaded > 0) {
        _setTotal(task, downloaded);
      }
      _progress(task, downloaded, force: true);
      _setState(task, TransferState.done);
    } catch (e) {
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
      } else {
        await _deleteLocal(task.progress.localPath);
        _fail(
          task,
          e is FileSystemException ? '写盘失败' : DartWebdavApi.describeError(e),
        );
      }
    } finally {
      task.abort = null;
      if (!cancelToken.isCancelled) cancelToken.cancel('finished');
      downloadStream?.close();
      try {
        await sink?.close();
      } catch (_) {}
    }
  }

  Future<void> _runWebdavUpload(_Task task) async {
    final host = task.webdavHost;
    if (host == null) {
      _fail(task, '缺少 WebDAV 主机配置');
      return;
    }
    final stagingPath = task.stagingPath;
    if (stagingPath == null || !await File(stagingPath).exists()) {
      _fail(task, '暂存文件已丢失');
      return;
    }

    final cancelToken = wdav.CancelToken();
    try {
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      final file = File(stagingPath);
      final fileSize = await file.length();
      _setTotal(task, fileSize);
      task.abort = () async {
        if (!cancelToken.isCancelled) cancelToken.cancel('cancelled');
      };

      await DartWebdavApi.uploadFileStream(
        host,
        task.progress.remotePath,
        file,
        fileSize,
        onProgress: (sent) => _progress(task, sent),
        cancelToken: cancelToken,
      );

      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      _progress(task, fileSize, force: true);
      _setState(task, TransferState.done);
      await _deleteStaging(task);
    } catch (e) {
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
      } else {
        _fail(
          task,
          e is FileSystemException ? '读盘失败' : DartWebdavApi.describeError(e),
        );
      }
    } finally {
      task.abort = null;
      if (!cancelToken.isCancelled) cancelToken.cancel('finished');
    }
  }

  static int _s3PartSizeFor(int fileSize) {
    var part = s3DefaultPartSize;
    while (part * s3MaxParts < fileSize) {
      part *= 2;
    }
    return part;
  }

  Future<void> _runS3Download(_Task task) async {
    final host = task.s3Host;
    if (host == null) {
      _fail(task, '缺少 S3 主机配置');
      return;
    }
    final cancelToken = S3CancelToken();
    S3Client? client;
    S3DownloadStream? downloadStream;
    IOSink? sink;
    try {
      client = DartS3Api.clientFor(host);
      final loc = DartS3Api.locateObject(host, task.progress.remotePath);
      if (task.cancelled) {
        _setState(task, TransferState.cancelled);
        return;
      }
      final local = File(task.progress.localPath);
      await local.parent.create(recursive: true);
      final target = sink = local.openWrite();
      task.abort = () async {
        cancelToken.cancel();
        downloadStream?.close();
        try {
          await target.close();
        } catch (_) {}
      };

      downloadStream = await client.getObject(
        loc.bucket,
        loc.key,
        cancelToken: cancelToken,
      );
      if (downloadStream.contentLength != null &&
          downloadStream.contentLength! > 0) {
        _setTotal(task, downloadStream.contentLength!);
      }
      var downloaded = 0;
      await for (final chunk in downloadStream.stream) {
        if (task.cancelled) break;
        target.add(chunk);
        downloaded += chunk.length;
        _progress(task, downloaded);
      }
      await target.flush();
      await target.close();
      sink = null;
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
        return;
      }
      if (task.progress.total == 0 && downloaded > 0) {
        _setTotal(task, downloaded);
      }
      _progress(task, downloaded, force: true);
      _setState(task, TransferState.done);
    } catch (e) {
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
      } else {
        await _deleteLocal(task.progress.localPath);
        _fail(
          task,
          e is FileSystemException ? '写盘失败' : DartS3Api.describeError(e),
        );
      }
    } finally {
      task.abort = null;
      cancelToken.cancel();
      downloadStream?.close();
      client?.close(force: task.cancelled);
      try {
        await sink?.close();
      } catch (_) {}
    }
  }

  Future<void> _runS3Upload(_Task task) async {
    final host = task.s3Host;
    if (host == null) {
      _fail(task, '缺少 S3 主机配置');
      return;
    }
    final stagingPath = task.stagingPath;
    if (stagingPath == null || !await File(stagingPath).exists()) {
      _fail(task, '暂存文件已丢失');
      return;
    }

    final cancelToken = S3CancelToken();
    RandomAccessFile? raf;
    S3Client? client;
    S3Location? loc;
    String? uploadId;

    try {
      client = DartS3Api.clientFor(host);
      loc = DartS3Api.locateObject(host, task.progress.remotePath);
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }

      final file = File(stagingPath);
      final fileSize = await file.length();
      _setTotal(task, fileSize);
      task.abort = () async {
        cancelToken.cancel();
      };

      final partSize = _s3PartSizeFor(fileSize);
      if (fileSize <= partSize) {
        final bytes = await file.readAsBytes();
        await client.putObject(
          loc.bucket,
          loc.key,
          bytes,
          contentType: 'application/octet-stream',
          onProgress: (sent) => _progress(task, sent),
          cancelToken: cancelToken,
        );
      } else {
        final partTotal = (fileSize + partSize - 1) ~/ partSize;
        _setParts(task, 0, partTotal);
        uploadId = await client.createMultipartUpload(
          loc.bucket,
          loc.key,
          contentType: 'application/octet-stream',
        );
        if (task.cancelled) {
          throw const EngineException('已取消');
        }
        raf = await file.open(mode: FileMode.read);
        final completedParts = <S3CompletedPart>[];
        var uploadedBefore = 0;

        for (var partNum = 1; partNum <= partTotal; partNum++) {
          if (task.cancelled) {
            throw const EngineException('已取消');
          }
          final remaining = fileSize - uploadedBefore;
          final len = remaining < partSize ? remaining : partSize;
          final chunk = await raf.read(len);
          _setParts(task, partNum, partTotal);
          final etag = await client.uploadPart(
            loc.bucket,
            loc.key,
            uploadId,
            partNum,
            chunk,
            onProgress: (sent) => _progress(task, uploadedBefore + sent),
            cancelToken: cancelToken,
          );
          completedParts.add(S3CompletedPart(partNumber: partNum, etag: etag));
          uploadedBefore += chunk.length;
          _progress(task, uploadedBefore, force: true);
        }
        await raf.close();
        raf = null;

        if (task.cancelled) {
          throw const EngineException('已取消');
        }
        await client.completeMultipartUpload(
          loc.bucket,
          loc.key,
          uploadId,
          completedParts,
        );
        uploadId = null;
      }

      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      _progress(task, fileSize, force: true);
      _setState(task, TransferState.done);
      await _deleteStaging(task);
    } catch (e) {
      if (uploadId != null && client != null && loc != null) {
        try {
          await client
              .abortMultipartUpload(loc.bucket, loc.key, uploadId)
              .timeout(_s3AbortTimeout);
        } catch (_) {}
      }
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
      } else {
        _fail(
          task,
          e is FileSystemException ? '读盘失败' : DartS3Api.describeError(e),
        );
      }
    } finally {
      task.abort = null;
      cancelToken.cancel();
      client?.close(force: task.cancelled);
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  Future<void> _runDownload(_Task task) async {
    final session = _ssh.session(task.progress.sessionId);
    if (session == null) {
      _fail(task, '连接中断');
      return;
    }
    ssh2.SftpClient? sftp;
    IOSink? sink;
    try {
      sftp = await session.openSftpClient();
      if (task.cancelled) {
        _setState(task, TransferState.cancelled);
        return;
      }
      final attrs = await sftp.stat(task.progress.remotePath);
      if (attrs.isDirectory) {
        _fail(task, '这是一个目录');
        return;
      }
      final total = attrs.size ?? 0;
      _setTotal(task, total);

      final local = File(task.progress.localPath);
      await local.parent.create(recursive: true);
      final target = sink = local.openWrite();
      final channel = sftp;
      task.abort = () async {
        // 关 channel 让挂起的读立刻失败；关 sink 让写端收口。
        try {
          await channel.close();
        } catch (_) {}
        try {
          await target.close();
        } catch (_) {}
      };

      await sftp.download(
        task.progress.remotePath,
        sink,
        length: total,
        onProgress: (bytes) => _progress(task, bytes),
      );
      await sink.flush();
      await sink.close();
      sink = null;
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
        return;
      }
      _progress(task, total, force: true);
      _setState(task, TransferState.done);
    } catch (e) {
      if (task.cancelled) {
        await _deleteLocal(task.progress.localPath);
        _setState(task, TransferState.cancelled);
      } else {
        await _deleteLocal(task.progress.localPath);
        _fail(task, _mapError(e, session, download: true));
      }
    } finally {
      task.abort = null;
      try {
        await sink?.close();
      } catch (_) {}
      try {
        await sftp?.close();
      } catch (_) {}
    }
  }

  Future<void> _runUpload(_Task task) async {
    final session = _ssh.session(task.progress.sessionId);
    if (session == null) {
      _fail(task, '连接中断');
      return;
    }
    final stagingPath = task.stagingPath;
    if (stagingPath == null || !await File(stagingPath).exists()) {
      _fail(task, '暂存文件已丢失');
      return;
    }
    ssh2.SftpClient? sftp;
    ssh2.SftpFile? remote;
    try {
      sftp = await session.openSftpClient();
      if (task.cancelled) {
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      remote = await sftp.open(
        task.progress.remotePath,
        mode:
            ssh2.SftpFileOpenMode.write |
            ssh2.SftpFileOpenMode.create |
            ssh2.SftpFileOpenMode.truncate,
      );
      final stream = File(stagingPath).openRead().map(
        (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
      );
      final writer = remote.write(
        stream,
        onProgress: (bytes) => _progress(task, bytes),
      );
      final openRemote = remote;
      task.abort = () async {
        await writer.abort();
        try {
          await openRemote.close();
        } catch (_) {}
      };

      await writer.done;
      await remote.close();
      remote = null;

      if (task.cancelled) {
        await _removeRemote(sftp, task.progress.remotePath);
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
        return;
      }
      _progress(task, task.progress.total, force: true);
      _setState(task, TransferState.done);
      await _deleteStaging(task);
    } catch (e) {
      if (task.cancelled) {
        await _removeRemote(sftp, task.progress.remotePath);
        await _deleteStaging(task);
        _setState(task, TransferState.cancelled);
      } else {
        await _removeRemote(sftp, task.progress.remotePath);
        _fail(task, _mapError(e, session, download: false));
      }
    } finally {
      task.abort = null;
      try {
        await remote?.close();
      } catch (_) {}
      try {
        await sftp?.close();
      } catch (_) {}
    }
  }

  @override
  void cancel(String transferId) {
    final task = _tasks[transferId];
    if (task == null) return;
    final state = task.progress.state;
    if (state != TransferState.queued && state != TransferState.running) return;
    task.cancelled = true;
    final abort = task.abort;
    task.abort = null;
    if (abort != null) unawaited(abort());
    if (state == TransferState.queued) {
      if (task.progress.direction == TransferDirection.up) {
        unawaited(_deleteStaging(task));
      }
      _setState(task, TransferState.cancelled);
      _pump();
    } else {
      _setState(task, TransferState.cancelled);
    }
  }

  @override
  Future<String> retry(String transferId) async {
    final task = _tasks[transferId];
    if (task == null) throw StateError('unknown transfer');
    if (task.progress.direction == TransferDirection.up) {
      final path = task.stagingPath;
      if (path == null || !await File(path).exists()) {
        _fail(task, '暂存文件已丢失');
        return transferId;
      }
    }
    task.cancelled = false;
    task.abort = null;
    task.lastBytes = 0;
    task.lastTickMs = DateTime.now().millisecondsSinceEpoch;
    task.progress = _rebuild(
      task.progress,
      done: 0,
      bytesPerSec: 0,
      state: TransferState.queued,
      error: '',
    );
    _publish(task);
    _pump();
    return transferId;
  }

  @override
  Future<List<TransferProgress>> list() async {
    final values = _tasks.values.map((t) => t.progress).toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
    return values;
  }

  @override
  void clearFinished() {
    final removed = _tasks.values
        .where(
          (t) =>
              t.progress.state == TransferState.done ||
              t.progress.state == TransferState.failed ||
              t.progress.state == TransferState.cancelled,
        )
        .toList();
    for (final task in removed) {
      _tasks.remove(task.progress.id);
      if (task.progress.direction == TransferDirection.up) {
        unawaited(_deleteStaging(task));
      }
    }
  }

  @override
  void remove(String transferId) {
    final task = _tasks[transferId];
    if (task == null) return;
    final s = task.progress.state;
    if (s != TransferState.done &&
        s != TransferState.failed &&
        s != TransferState.cancelled) {
      return;
    }
    _tasks.remove(transferId);
    if (task.progress.direction == TransferDirection.up) {
      unawaited(_deleteStaging(task));
    }
  }

  // ── 进度 / 状态 ───────────────────────────────────────────

  void _progress(_Task task, int bytes, {bool force = false}) {
    final total = task.progress.total;
    final done = total > 0 ? (bytes > total ? total : bytes) : bytes;
    task.progress = task.progress.copyWith(done: done);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - task.lastTickMs < _progressInterval.inMilliseconds) {
      return;
    }
    final elapsed = now - task.lastTickMs;
    final bps = elapsed > 0
        ? ((done - task.lastBytes) * 1000 / elapsed).round()
        : 0;
    task.lastBytes = done;
    task.lastTickMs = now;
    task.progress = task.progress.copyWith(bytesPerSec: bps < 0 ? 0 : bps);
    _publish(task);
  }

  void _setTotal(_Task task, int total) {
    if (task.progress.total == total) return;
    task.progress = _rebuild(task.progress, total: total);
    _publish(task);
  }

  void _setParts(_Task task, int partIndex, int partTotal) {
    task.progress = _rebuild(
      task.progress,
      partIndex: partIndex,
      partTotal: partTotal,
    );
    _publish(task);
  }

  void _setState(_Task task, TransferState state, {String? error}) {
    task.progress = _rebuild(
      task.progress,
      state: state,
      bytesPerSec: 0,
      error:
          error ?? (state == TransferState.failed ? task.progress.error : ''),
    );
    _publish(task);
  }

  void _fail(_Task task, String error) {
    if (task.cancelled) {
      _setState(task, TransferState.cancelled);
      return;
    }
    task.progress = _rebuild(task.progress, error: error);
    _setState(task, TransferState.failed);
  }

  void _publish(_Task task) {
    if (_progressCtrl.isClosed) return;
    _progressCtrl.add(task.progress);
  }

  static TransferProgress _rebuild(
    TransferProgress p, {
    int? total,
    int? done,
    int? bytesPerSec,
    TransferState? state,
    int? partIndex,
    int? partTotal,
    String? error,
  }) {
    return TransferProgress(
      id: p.id,
      direction: p.direction,
      protocol: p.protocol,
      sessionId: p.sessionId,
      remotePath: p.remotePath,
      localPath: p.localPath,
      done: done ?? p.done,
      total: total ?? p.total,
      bytesPerSec: bytesPerSec ?? p.bytesPerSec,
      state: state ?? p.state,
      partIndex: partIndex ?? p.partIndex,
      partTotal: partTotal ?? p.partTotal,
      error: error ?? p.error,
      hostLabel: p.hostLabel,
      createdAt: p.createdAt,
    );
  }

  // ── 本地/远端清理 ─────────────────────────────────────────

  Future<void> _deleteLocal(String path) async {
    if (path.isEmpty) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  Future<void> _deleteStaging(_Task task) async {
    final path = task.stagingPath;
    task.stagingPath = null;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  Future<void> _removeRemote(ssh2.SftpClient? sftp, String path) async {
    if (sftp == null) return;
    try {
      await sftp.remove(path);
    } catch (_) {}
  }

  String _mapError(Object e, DartSshSession session, {required bool download}) {
    if (e is ssh2.SftpStatusError) {
      return switch (e.code) {
        2 => '文件不存在',
        3 => '无权限',
        _ => 'SFTP 失败',
      };
    }
    if (e is ssh2.SftpAbortError) return '连接中断';
    if (e is ssh2.SSHError) return '连接中断';
    if (e is FileSystemException) return download ? '写盘失败' : '读盘失败';
    if (e is EngineException) return e.message;
    if (session.state != SessionState.ready) return '连接中断';
    return '传输失败';
  }

  String _ftpError(Object error) => error is EngineException
      ? error.message
      : error.toString().replaceFirst('FTPConnectException: ', '');

  void dispose() {
    for (final task in _tasks.values) {
      task.cancelled = true;
      final abort = task.abort;
      task.abort = null;
      if (abort != null) unawaited(abort());
    }
    for (final stage in _stages.values) {
      unawaited(_closeStage(stage));
    }
    _stages.clear();
    _progressCtrl.close();
  }
}

class _Task {
  _Task(this.progress);

  TransferProgress progress;
  bool cancelled = false;
  Future<void> Function()? abort;
  String? stagingPath;
  HostRow? s3Host;
  HostRow? webdavHost;
  HostRow? ftpHost;
  int lastTickMs = 0;
  int lastBytes = 0;
}

class _Stage {
  _Stage({
    required this.sessionId,
    required this.remotePath,
    required this.totalSize,
    this.ftpHost,
  });

  final String sessionId;
  final String remotePath;
  final int totalSize;
  final HostRow? ftpHost;
  String? path;
  RandomAccessFile? file;
}
