/// SFTP 包装：错误经 guard 落 mock 同款 SftpError（UI 按 code 走文案）。
library;

import '../api.dart';
import '../frb/api/sftp.dart' as frb_sftp;
import 'mappers.dart';

class EngineSftpApi implements SftpApi {
  @override
  Future<SftpChannelApi> open(String sessionId) => guard(
    () async => EngineSftpChannel(await frb_sftp.sftpOpen(sessionId: sessionId)),
  );
}

class EngineSftpChannel implements SftpChannelApi {
  EngineSftpChannel(this._handle);

  final frb_sftp.SftpHandle _handle;

  @override
  Future<String> realPath(String path) =>
      guard(() => _handle.realPath(path: path));

  @override
  Future<List<RemoteEntry>> list(String path) => guard(
    () async =>
        (await _handle.list(path: path)).map(remoteEntryFromFrb).toList(),
  );

  @override
  Future<RemoteEntry> stat(String path) =>
      guard(() async => remoteEntryFromFrb(await _handle.stat(path: path)));

  @override
  Future<void> mkdir(String path) => guard(() => _handle.mkdir(path: path));

  @override
  Future<void> rename(String from, String to) =>
      guard(() => _handle.rename(from: from, to: to));

  @override
  Future<void> remove(String path) => guard(() => _handle.remove(path: path));

  @override
  Future<void> removeDir(String path, {required bool recursive}) =>
      guard(() => _handle.removeDir(path: path, recursive: recursive));

  @override
  void close() => _handle.close();
}