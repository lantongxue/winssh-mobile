/// 自动更新核心服务：检查更新、按平台/ABI 挑包、流式下载与 SHA-256 校验。
///
/// 对齐桌面端 `winssh-pro/crates/winssh-updater` 的接口契约：
/// - 检查接口：`GET https://winssh.net/api/v1/mobile/update?version=<v>&os=<os>&arch=<arch>`
///   （编译期可用 `--dart-define=WINSSH_UPDATE_ENDPOINT=...` 覆盖）；
/// - 响应格式：`update_available`、`latest`、`notes`、`published_at`、`release_url`、`assets[]`；
/// - 移动端流式下载 APK 至 `<temp>/updates/<version>/`，边落盘 `.part` 边计算
///   增量 SHA-256（恒定低内存，不整包缓冲进 RAM），校验通过才原子重命名为最终文件。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../utils/temp_dir.dart';
import 'semver.dart';
import 'update_models.dart';

/// 更新检查或下载失败（展示给用户或记日志）。
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 无法自动下载/安装，需要退化为手动路径（打开下载页或提示授权）。
class UpdateManualException implements Exception {
  const UpdateManualException(this.reason);

  final UpdateManualReason reason;

  @override
  String toString() => 'UpdateManualException($reason)';
}

/// 下载任务已被用户主动取消。
class UpdateCancelledException implements Exception {
  const UpdateCancelledException();

  @override
  String toString() => 'UpdateCancelledException';
}

/// 可取消下载令牌：取消时立即中止底层 HTTP 连接。
class UpdateCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in copy) {
      try {
        listener();
      } catch (_) {}
    }
  }
}

/// 自动更新业务服务（纯 Dart，支持测试注入本地 HTTP 服务与缓存目录）。
class UpdateService {
  UpdateService({
    String? endpoint,
    HttpClient Function()? httpClientFactory,
    this._updatesRootOverride,
  }) : endpoint = (endpoint != null && endpoint.trim().isNotEmpty)
           ? endpoint.trim()
           : defaultEndpoint,
       _httpClientFactory = httpClientFactory ?? _defaultHttpClient;

  /// 默认更新检查接口（与桌面端 `/api/v1/update` 对应）。
  ///
  /// 调试指向本地或测试地址：
  /// `flutter run --dart-define=WINSSH_UPDATE_ENDPOINT=http://127.0.0.1:9000/api/v1/mobile/update`
  static const String defaultEndpoint = String.fromEnvironment(
    'WINSSH_UPDATE_ENDPOINT',
    defaultValue: 'https://winssh.net/api/v1/mobile/update',
  );

  /// 与桌面端一致的超时档位。
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration readTimeout = Duration(seconds: 30);
  static const Duration reportInterval = Duration(milliseconds: 120);
  static const int maxRedirects = 10;

  final String endpoint;
  final HttpClient Function() _httpClientFactory;
  final String? _updatesRootOverride;

  static HttpClient _defaultHttpClient() => HttpClient();

  /// 当前版本是否适合做启动自动检查（预发布 `-dev`/`-beta` 不自动打扰）。
  static bool isCheckable(String currentVersion) {
    final parsed = AppVersion.parse(currentVersion);
    return parsed != null && !parsed.isPrerelease;
  }

  /// 构造带 `version`/`os`/`arch` 参数的检查请求 URI。
  Uri buildCheckUri(AppRuntimeInfo info) {
    final base = Uri.parse(endpoint);
    final mergedQuery = Map<String, String>.from(base.queryParameters)
      ..['version'] = info.version
      ..['os'] = info.os
      ..['arch'] = info.arch;
    return base.replace(queryParameters: mergedQuery);
  }

  /// 检查是否有新版本。
  ///
  /// - 返回 `null`：当前已是最新（或预发布构建在 [skipPrerelease] 为 true 时跳过）；
  /// - 抛出 [UpdateException]：网络失败、非 2xx 响应或响应结构非法。
  Future<AvailableUpdate?> checkUpdate(
    AppRuntimeInfo info, {
    bool skipPrerelease = true,
  }) async {
    final currentVersion = AppVersion.parse(info.version);
    if (currentVersion == null) {
      throw UpdateException('Invalid current version "${info.version}"');
    }
    if (skipPrerelease && currentVersion.isPrerelease) {
      return null;
    }

    final uri = buildCheckUri(info);
    final client = _httpClientFactory()..connectionTimeout = connectTimeout;

    try {
      final request = await client.getUrl(uri).timeout(requestTimeout);
      request.followRedirects = true;
      request.maxRedirects = maxRedirects;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'winssh-mobile/${info.version}',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(requestTimeout);
      final bodyBytes = await _readAllBytes(response).timeout(requestTimeout);
      final status = response.statusCode;
      if (status < 200 || status >= 300) {
        final detail = _extractErrorMessage(bodyBytes);
        throw UpdateException(
          detail == null ? 'HTTP $status' : 'HTTP $status ($detail)',
        );
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bodyBytes));
      } catch (_) {
        throw const UpdateException('Invalid JSON from update endpoint');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const UpdateException('Unexpected response payload');
      }

      final available = decoded['update_available'] == true;
      if (!available) return null;

      final rawLatest = (decoded['latest'] as String? ?? '').trim();
      if (rawLatest.isEmpty) {
        throw const UpdateException('Update response missing latest version');
      }
      final latestVersion = AppVersion.parse(rawLatest);
      if (latestVersion == null) {
        throw UpdateException('Invalid latest version "$rawLatest"');
      }
      // 防御性再比一次：服务端边缘缓存过期时可能把旧版本当成最新返回。
      if (latestVersion <= currentVersion) {
        return null;
      }

      final rawAssets = decoded['assets'];
      final assets = <ReleaseAsset>[];
      if (rawAssets is List) {
        for (final item in rawAssets) {
          if (item is Map<String, dynamic>) {
            final parsed = ReleaseAsset.fromJson(item);
            if (parsed.name.isNotEmpty || parsed.url.isNotEmpty) {
              assets.add(parsed);
            }
          }
        }
      }

      final picked = pickAsset(
        assets,
        os: info.os,
        arch: info.arch,
        supportedAbis: info.supportedAbis,
      );

      return AvailableUpdate(
        version: latestVersion.toString(),
        notes: decoded['notes'] as String? ?? '',
        publishedAt: (decoded['published_at'] as String? ?? '').trim(),
        releaseUrl: (decoded['release_url'] as String? ?? '').trim(),
        asset: picked,
        assets: assets,
      );
    } on UpdateException {
      rethrow;
    } on TimeoutException {
      throw const UpdateException('Request timed out');
    } on SocketException catch (e) {
      throw UpdateException(e.message);
    } on HttpException catch (e) {
      throw UpdateException(e.message);
    } on HandshakeException catch (e) {
      throw UpdateException(e.message);
    } catch (e) {
      throw UpdateException('$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 从服务端返回的产物清单中选择最适合当前平台与 ABI 的更新包。
  ///
  /// Android 优先级：
  /// 1. 与设备 `supportedAbis`（回退 `arch`）精确匹配的拆分 ABI APK；
  /// 2. 服务端已按 `arch` 预过滤后的通用 `kind == 'apk'` 单包（无冲突 ABI 后缀）；
  /// 3. `universal` 全架构兜底包（`kind == 'apk-universal'` / `'universal'` / 文件名含 `universal`）。
  ///
  /// iOS：不下载安装包；仅在服务端显式提供 `appstore` / `testflight` 链接时挑出，
  /// 否则返回 `null`（由调用方打开 `releaseUrl`）。
  static ReleaseAsset? pickAsset(
    List<ReleaseAsset> assets, {
    required String os,
    required String arch,
    List<String> supportedAbis = const [],
  }) {
    if (assets.isEmpty) return null;

    if (os == 'ios') {
      for (final kind in const ['appstore', 'testflight']) {
        for (final a in assets) {
          if (a.kind == kind && a.url.isNotEmpty) return a;
        }
      }
      return null;
    }

    if (os == 'android') {
      final apks = assets.where(_isApkAsset).toList(growable: false);
      if (apks.isEmpty) return null;

      final preferredAbis = _preferredAndroidAbis(arch, supportedAbis);

      // 1. 按设备 ABI 优先级精确匹配。
      for (final abi in preferredAbis) {
        for (final a in apks) {
          if (_detectAndroidAbi(a) == abi) return a;
        }
      }

      // 2. 服务端已筛过的无 ABI 标记 `apk` 产物。
      for (final a in apks) {
        if (a.kind == 'apk' && _detectAndroidAbi(a) == null) return a;
      }

      // 3. Universal 全架构 APK 兜底。
      for (final a in apks) {
        if (_isUniversalApk(a)) return a;
      }

      return null;
    }

    return assets.first;
  }

  static bool _isApkAsset(ReleaseAsset a) {
    final kind = a.kind.toLowerCase();
    final name = a.name.toLowerCase();
    return kind == 'apk' ||
        kind.startsWith('apk-') ||
        kind.startsWith('apk_') ||
        kind == 'universal' ||
        name.endsWith('.apk');
  }

  static bool _isUniversalApk(ReleaseAsset a) {
    final kind = a.kind.toLowerCase();
    final name = a.name.toLowerCase();
    return kind == 'apk-universal' ||
        kind == 'apk_universal' ||
        kind == 'universal' ||
        name.contains('universal');
  }

  static String? _detectAndroidAbi(ReleaseAsset a) {
    final probe = '${a.kind.toLowerCase()} ${a.name.toLowerCase()}';
    if (probe.contains('universal')) return null;
    if (probe.contains('arm64-v8a') ||
        probe.contains('arm64') ||
        probe.contains('aarch64')) {
      return 'arm64-v8a';
    }
    if (probe.contains('armeabi-v7a') ||
        probe.contains('armeabi') ||
        probe.contains('armv7')) {
      return 'armeabi-v7a';
    }
    if (probe.contains('x86_64') ||
        probe.contains('amd64') ||
        RegExp(r'(^|[^a-z0-9])x64([^a-z0-9]|$)').hasMatch(probe)) {
      return 'x86_64';
    }
    if (RegExp(r'(^|[^a-z0-9])x86([^a-z0-9_]|$)').hasMatch(probe)) {
      return 'x86';
    }
    return null;
  }

  static List<String> _preferredAndroidAbis(
    String arch,
    List<String> supportedAbis,
  ) {
    final out = <String>[];
    void addNormalized(String raw) {
      final abi = switch (AppRuntimeInfo.normalizeArch(raw)) {
        'arm64' => 'arm64-v8a',
        'armv7' => 'armeabi-v7a',
        'x64' => 'x86_64',
        'x86' => 'x86',
        _ => raw.trim().toLowerCase(),
      };
      if (abi.isNotEmpty && !out.contains(abi)) {
        out.add(abi);
      }
    }

    for (final raw in supportedAbis) {
      addNormalized(raw);
    }
    if (out.isEmpty && arch.isNotEmpty) {
      addNormalized(arch);
    }
    return out;
  }

  /// 流式下载更新包并校验 SHA-256，返回已校验通过的本地文件路径。
  ///
  /// - 必须提供非空 SHA-256，缺失时抛出 [UpdateManualException(missingChecksum)]；
  /// - 若目标路径已存在且 SHA-256 一致，直接复用本地包跳过重复下载；
  /// - 下载先写入 `.part` 临时文件并同步计算流式 SHA-256，校验通过才重命名，
  ///   失败或取消均清理 `.part` 不留残缺安装包。
  Future<String> downloadAndVerify(
    AvailableUpdate update, {
    required String currentVersion,
    required void Function(UpdateDownloadState state) onState,
    UpdateCancelToken? cancelToken,
  }) async {
    final asset = update.asset;
    if (asset == null || asset.url.isEmpty) {
      throw const UpdateManualException(UpdateManualReason.noAsset);
    }
    if (asset.sha256.isEmpty) {
      throw const UpdateManualException(UpdateManualReason.missingChecksum);
    }
    final uri = Uri.tryParse(asset.url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw UpdateException('Invalid download URL "${asset.url}"');
    }

    final updatesRoot = await _resolveUpdatesRoot();
    final versionDirName = safeVersionDirName(update.version);
    final versionDir = Directory('${updatesRoot.path}/$versionDirName');
    await versionDir.create(recursive: true);

    // 清理旧版本的缓存目录，避免多次升级在缓存里堆积几十 MB 的老 APK。
    unawaited(_cleanupOldVersions(updatesRoot, keepDirName: versionDirName));

    final fileName = safeFileName(asset.name);
    final finalFile = File('${versionDir.path}/$fileName');
    final partFile = File('${versionDir.path}/$fileName.part');

    // 若本地已有完整文件且 SHA-256 吻合，直接复用。
    if (await finalFile.exists()) {
      final existingSize = await finalFile.length();
      final totalHint = asset.size > 0 ? asset.size : existingSize;
      onState(
        UpdateDownloadState(
          phase: UpdatePhase.verifying,
          version: update.version,
          downloaded: existingSize,
          total: totalHint > 0 ? totalHint : null,
        ),
      );
      final existingHash = await computeFileSha256(finalFile);
      if (existingHash == asset.sha256) {
        onState(
          UpdateDownloadState(
            phase: UpdatePhase.ready,
            version: update.version,
            downloaded: existingSize,
            total: totalHint > 0 ? totalHint : null,
            packagePath: finalFile.path,
          ),
        );
        return finalFile.path;
      }
      await _tryDelete(finalFile);
    }

    await _tryDelete(partFile);
    if (cancelToken?.isCancelled == true) {
      throw const UpdateCancelledException();
    }

    final client = _httpClientFactory()..connectionTimeout = connectTimeout;
    cancelToken?.addListener(() => client.close(force: true));

    IOSink? fileSink;
    try {
      final initialTotal = asset.size > 0 ? asset.size : null;
      onState(
        UpdateDownloadState(
          phase: UpdatePhase.downloading,
          version: update.version,
          downloaded: 0,
          total: initialTotal,
          speed: 0,
        ),
      );

      final request = await client.getUrl(uri).timeout(connectTimeout);
      request.followRedirects = true;
      request.maxRedirects = maxRedirects;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'winssh-mobile/$currentVersion',
      );

      final response = await request.close().timeout(readTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateException('Download failed: HTTP ${response.statusCode}');
      }

      final total = response.contentLength > 0
          ? response.contentLength
          : initialTotal;

      fileSink = partFile.openWrite();
      final digestOutput = _SingleDigestSink();
      final hashSink = sha256.startChunkedConversion(digestOutput);

      var downloaded = 0;
      final startedAt = DateTime.now();
      var lastReportAt = startedAt.subtract(reportInterval);

      void emitProgress() {
        final elapsedSecs =
            DateTime.now().difference(startedAt).inMicroseconds / 1000000.0;
        final speed = elapsedSecs > 0.001
            ? (downloaded / elapsedSecs).round()
            : 0;
        onState(
          UpdateDownloadState(
            phase: UpdatePhase.downloading,
            version: update.version,
            downloaded: downloaded,
            total: total,
            speed: speed,
          ),
        );
      }

      emitProgress();

      final iterator = StreamIterator<List<int>>(response);
      try {
        while (await iterator.moveNext().timeout(readTimeout)) {
          if (cancelToken?.isCancelled == true) {
            throw const UpdateCancelledException();
          }
          final chunk = iterator.current;
          if (chunk.isEmpty) continue;
          fileSink.add(chunk);
          hashSink.add(chunk);
          downloaded += chunk.length;

          final now = DateTime.now();
          if (now.difference(lastReportAt) >= reportInterval) {
            lastReportAt = now;
            emitProgress();
          }
        }
      } finally {
        await iterator.cancel();
      }

      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }

      emitProgress();
      await fileSink.flush();
      await fileSink.close();
      fileSink = null;

      onState(
        UpdateDownloadState(
          phase: UpdatePhase.verifying,
          version: update.version,
          downloaded: downloaded,
          total: total ?? downloaded,
        ),
      );

      hashSink.close();
      final actualSha256 = digestOutput.value.toString().toLowerCase();
      if (actualSha256 != asset.sha256) {
        await _tryDelete(partFile);
        throw UpdateException(
          'SHA-256 mismatch (expected ${asset.sha256.substring(0, asset.sha256.length.clamp(0, 12))}…, '
          'got ${actualSha256.substring(0, 12)}…)',
        );
      }

      await _tryDelete(finalFile);
      await partFile.rename(finalFile.path);

      onState(
        UpdateDownloadState(
          phase: UpdatePhase.ready,
          version: update.version,
          downloaded: downloaded,
          total: total ?? downloaded,
          packagePath: finalFile.path,
        ),
      );
      return finalFile.path;
    } on UpdateCancelledException {
      await _safeCloseAndDelete(fileSink, partFile);
      rethrow;
    } on UpdateManualException {
      await _safeCloseAndDelete(fileSink, partFile);
      rethrow;
    } on UpdateException {
      await _safeCloseAndDelete(fileSink, partFile);
      rethrow;
    } on TimeoutException {
      await _safeCloseAndDelete(fileSink, partFile);
      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      throw const UpdateException('Download timed out');
    } catch (e) {
      await _safeCloseAndDelete(fileSink, partFile);
      if (cancelToken?.isCancelled == true) {
        throw const UpdateCancelledException();
      }
      throw UpdateException('$e');
    } finally {
      client.close(force: true);
    }
  }

  /// 流式计算本地文件的 SHA-256 小写十六进制摘要。
  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  /// 清理版本号中的路径危险字符，防止越界目录拼接。
  static String safeVersionDirName(String version) {
    final sanitized = version.replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      return 'unknown';
    }
    return sanitized;
  }

  /// 仅保留文件名末段，剔除任何路径成分。
  static String safeFileName(String assetName) {
    final segments = assetName
        .split(RegExp(r'[/\\]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final candidate = segments.isEmpty ? '' : segments.last;
    if (candidate.isEmpty || candidate == '.' || candidate == '..') {
      return 'update.apk';
    }
    return candidate.replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
  }

  Future<Directory> _resolveUpdatesRoot() async {
    if (_updatesRootOverride != null) {
      final dir = Directory(_updatesRootOverride);
      await dir.create(recursive: true);
      return dir;
    }
    final temp = await appTempDir();
    final updates = Directory('${temp.path}/updates');
    await updates.create(recursive: true);
    return updates;
  }

  Future<void> _cleanupOldVersions(
    Directory updatesRoot, {
    required String keepDirName,
  }) async {
    try {
      await for (final entity in updatesRoot.list()) {
        final name = entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .lastOrNull;
        if (name == null || name == keepDirName) continue;
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<List<int>> _readAllBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  String? _extractErrorMessage(List<int> bodyBytes) {
    if (bodyBytes.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final msg = decoded['message'] ?? decoded['error'];
        if (msg is String && msg.trim().isNotEmpty) {
          return msg.trim();
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _safeCloseAndDelete(IOSink? sink, File partFile) async {
    if (sink != null) {
      try {
        await sink.close();
      } catch (_) {}
    }
    await _tryDelete(partFile);
  }

  Future<void> _tryDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
