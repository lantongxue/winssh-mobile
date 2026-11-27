/// 传输引擎包装：进度流构造即注册（引擎侧 sink 先就位，事件不丢）。
library;

import 'dart:async';

import '../api.dart';
import '../frb/api/transfers.dart' as frb_t;
import '../frb/api/types.dart' as frb;
import 'mappers.dart';

class EngineTransfersApi implements TransfersApi {
  EngineTransfersApi() {
    _sub = frb_t.transfersEvents().listen(
      (p) => _progress.add(transferFromFrb(p)),
      onError: (Object _) {},
    );
  }

  final _progress = StreamController<TransferProgress>.broadcast();
  late final StreamSubscription<frb.TransferProgress> _sub;

  @override
  Stream<TransferProgress> get onProgress => _progress.stream;

  @override
  Future<String> download(
    String sessionId,
    String remotePath,
    String localPath,
  ) => guard(
    () => frb_t.transfersDownload(
      sessionId: sessionId,
      remotePath: remotePath,
      localPath: localPath,
    ),
  );

  @override
  Future<String> uploadStage(
    String sessionId,
    String remotePath,
    int totalSize,
  ) => guard(
    () => frb_t.transfersUploadStage(
      sessionId: sessionId,
      remotePath: remotePath,
      totalSize: totalSize,
    ),
  );

  @override
  Future<void> uploadChunk(String stageId, String dataBase64) => guard(
    () => frb_t.transfersUploadChunk(stageId: stageId, dataBase64: dataBase64),
  );

  @override
  Future<String> uploadCommit(String stageId) =>
      guard(() => frb_t.transfersUploadCommit(stageId: stageId));

  @override
  void uploadAbort(String stageId) =>
      frb_t.transfersUploadAbort(stageId: stageId);

  @override
  void cancel(String transferId) =>
      frb_t.transfersCancel(transferId: transferId);

  @override
  Future<String> retry(String transferId) =>
      guard(() => frb_t.transfersRetry(transferId: transferId));

  @override
  Future<List<TransferProgress>> list() => guard(
    () async => (await frb_t.transfersList()).map(transferFromFrb).toList(),
  );

  @override
  void clearFinished() => frb_t.transfersClearFinished();

  void dispose() {
    _sub.cancel();
    _progress.close();
  }
}