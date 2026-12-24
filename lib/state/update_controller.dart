/// 自动更新全局控制器：启动与回前台周期检查、偏好持久化、下载与安装状态共享。
///
/// 对齐桌面端 `winssh-pro` 的行为约定：
/// - 启动后检查一次，之后每 24 小时回前台时再检查一次（不后台常驻）；
/// - 预发布构建（`-dev` / `-beta`）不自动检查，用户仍可手动点「立即检查」；
/// - 命中「跳过此版本」时启动自动检查不弹窗，出现更高版本仍会提示；
/// - 自动检查失败只静默忽略，不打扰用户；手动检查失败必给明确反馈；
/// - 下载状态进程级共享，关闭更新弹层后下载不中断，重新打开继续看进度。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../engine/api.dart';
import '../features/settings/update_sheet.dart';
import '../ui/toast.dart';
import '../updater/platform_bridge.dart';
import '../updater/update_models.dart';
import '../updater/update_service.dart';

class UpdateController extends GetxController with WidgetsBindingObserver {
  UpdateController({
    UpdateService? service,
    UpdatePlatformBridge? platformBridge,
    bool? enableAutoCheck,
    DateTime Function()? clock,
    this._onPresentUpdate,
  }) : service = service ?? UpdateService(),
       platformBridge =
           platformBridge ?? const MethodChannelUpdatePlatformBridge(),
       enableAutoCheck = enableAutoCheck ?? !Get.testMode,
       _clock = clock ?? DateTime.now;

  /// 持久化键名（`app.*` 前缀与桌面端 `update.preferences` 隔离，
  /// 防止 `.wspbak` 跨端恢复时互相覆盖 `skipped_version`）。
  static const String kUpdatePreferences = 'app.update_preferences';

  /// 两次自动检查的最小间隔（与桌面端 24 小时循环一致）。
  static const Duration autoCheckInterval = Duration(hours: 24);

  /// 自动检查失败后的退避间隔（避免离线反复切前台时频繁重试）。
  static const Duration failedRetryCooldown = Duration(minutes: 30);

  final UpdateService service;
  final UpdatePlatformBridge platformBridge;
  final bool enableAutoCheck;
  final DateTime Function() _clock;
  final void Function(AvailableUpdate update)? _onPresentUpdate;

  final appInfo = MethodChannelUpdatePlatformBridge.fallbackAppInfo().obs;
  final autoCheckUpdates = true.obs;
  final skippedVersion = ''.obs;
  final checking = false.obs;
  final availableUpdate = Rxn<AvailableUpdate>();
  final downloadState = UpdateDownloadState.idle.obs;
  final loaded = false.obs;

  /// 更新弹层当前是否打开（后台下载完成时据此决定是否发完成 Toast）。
  bool sheetOpen = false;

  bool _autoChecking = false;
  DateTime? _lastAutoCheckSucceededAt;
  DateTime? _lastAutoCheckFailedAt;
  String? _promptedVersion;
  UpdateCancelToken? _cancelToken;

  SettingsApi get _settings => Engine.instance.settings;

  String get currentVersion => appInfo.value.version;

  /// 是否显示未跳过的「有新版本」角标。
  bool get hasUnacknowledgedUpdate {
    final u = availableUpdate.value;
    return u != null && u.version != skippedVersion.value;
  }

  /// 当前平台与该更新包是否支持应用内下载安装（仅 Android 且有可用 APK）。
  bool canInstallInApp(AvailableUpdate update) {
    return appInfo.value.isAndroid &&
        update.asset != null &&
        update.asset!.url.isNotEmpty;
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    unawaited(initialize());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel();
    _cancelToken = null;
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(maybeAutoCheck());
    }
  }

  /// 加载应用运行时信息与更新偏好，随后触发启动自动检查。
  Future<void> initialize() async {
    try {
      appInfo.value = await platformBridge.getAppInfo();
    } catch (_) {
      // 保留 fallbackAppInfo，不阻断启动。
    }
    try {
      final raw = await _settings.get(kUpdatePreferences);
      final prefs = UpdatePreferences.decode(raw);
      autoCheckUpdates.value = prefs.autoCheckUpdates;
      skippedVersion.value = prefs.skippedVersion;
    } catch (_) {
      // 读库失败按出厂默认值处理。
    } finally {
      loaded.value = true;
    }

    if (enableAutoCheck) {
      await maybeAutoCheck();
    }
  }

  /// 切换「启动时检查更新」开关并持久化。
  Future<void> setAutoCheckUpdates(bool enabled) async {
    autoCheckUpdates.value = enabled;
    await _persistPreferences();
  }

  /// 记住「跳过此版本」并持久化。
  Future<void> skipVersion(String version) async {
    var cleaned = version.trim();
    while (cleaned.startsWith('v')) {
      cleaned = cleaned.substring(1);
    }
    skippedVersion.value = cleaned;
    await _persistPreferences();
  }

  Future<void> _persistPreferences() async {
    final prefs = UpdatePreferences(
      autoCheckUpdates: autoCheckUpdates.value,
      skippedVersion: skippedVersion.value,
    );
    try {
      await _settings.set(kUpdatePreferences, prefs.encode());
    } catch (_) {}
  }

  /// 启动或回前台时的静默自动检查。
  ///
  /// - 仅在正式版（非预发布）且开启自动检查时执行；
  /// - 距上次成功检查不足 24 小时或上次失败不足 30 分钟时跳过；
  /// - 发现未跳过的新版本时弹出更新弹层；失败静默忽略。
  Future<void> maybeAutoCheck() async {
    if (!enableAutoCheck || !loaded.value) return;
    if (!autoCheckUpdates.value) return;
    if (_autoChecking || checking.value) return;
    if (!UpdateService.isCheckable(appInfo.value.version)) return;

    final now = _clock();
    if (_lastAutoCheckSucceededAt != null &&
        now.difference(_lastAutoCheckSucceededAt!) < autoCheckInterval) {
      return;
    }
    if (_lastAutoCheckFailedAt != null &&
        now.difference(_lastAutoCheckFailedAt!) < failedRetryCooldown) {
      return;
    }

    _autoChecking = true;
    try {
      final update = await service.checkUpdate(
        appInfo.value,
        skipPrerelease: true,
      );
      _lastAutoCheckSucceededAt = _clock();
      _lastAutoCheckFailedAt = null;

      if (update == null) {
        availableUpdate.value = null;
        return;
      }

      availableUpdate.value = update;
      if (update.version != skippedVersion.value &&
          _promptedVersion != update.version) {
        _promptedVersion = update.version;
        _schedulePresentUpdate(update);
      }
    } catch (_) {
      // 启动自动检查失败不弹窗打扰用户。
      _lastAutoCheckFailedAt = _clock();
    } finally {
      _autoChecking = false;
    }
  }

  /// 手动「检查更新」：无论是否关闭自动检查或跳过过该版本，均立即请求并反馈结果。
  Future<AvailableUpdate?> checkNow({BuildContext? context}) async {
    if (checking.value) return null;
    checking.value = true;
    try {
      final update = await service.checkUpdate(
        appInfo.value,
        skipPrerelease: false,
      );
      _lastAutoCheckSucceededAt = _clock();
      _lastAutoCheckFailedAt = null;

      if (update == null) {
        availableUpdate.value = null;
        AppToast.success('update.upToDate'.tr);
        return null;
      }

      availableUpdate.value = update;
      if (downloadState.value.version != update.version &&
          !downloadState.value.isBusy) {
        downloadState.value = UpdateDownloadState.idle;
      }
      if (context != null && context.mounted) {
        unawaited(showUpdateSheet(context, update));
      } else {
        _schedulePresentUpdate(update);
      }
      return update;
    } catch (e) {
      AppToast.error('update.checkFailed'.trParams({'error': '$e'}));
      return null;
    } finally {
      checking.value = false;
    }
  }

  /// 开始下载并校验更新包（仅 Android；关闭弹层后仍继续在后台下载）。
  Future<void> startDownload(AvailableUpdate update) async {
    if (downloadState.value.isBusy) return;

    if (appInfo.value.isIos) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.manual,
        version: update.version,
        manualReason: UpdateManualReason.iosPlatform,
      );
      return;
    }
    if (!appInfo.value.isAndroid) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.manual,
        version: update.version,
        manualReason: UpdateManualReason.unsupportedPlatform,
      );
      return;
    }

    final asset = update.asset;
    if (asset == null || asset.url.isEmpty) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.manual,
        version: update.version,
        manualReason: UpdateManualReason.noAsset,
      );
      return;
    }
    if (asset.sha256.isEmpty) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.manual,
        version: update.version,
        manualReason: UpdateManualReason.missingChecksum,
      );
      return;
    }

    final token = UpdateCancelToken();
    _cancelToken = token;

    try {
      await service.downloadAndVerify(
        update,
        currentVersion: appInfo.value.version,
        cancelToken: token,
        onState: (state) {
          if (!token.isCancelled) {
            downloadState.value = state;
          }
        },
      );
      if (!token.isCancelled && !sheetOpen) {
        AppToast.success(
          'update.readyToast'.trParams({'version': update.version}),
        );
      }
    } on UpdateCancelledException {
      downloadState.value = UpdateDownloadState.idle;
    } on UpdateManualException catch (e) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.manual,
        version: update.version,
        manualReason: e.reason,
      );
    } catch (e) {
      downloadState.value = UpdateDownloadState(
        phase: UpdatePhase.failed,
        version: update.version,
        errorMessage: '$e',
      );
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }

  /// 取消正在进行的下载（校验或安装阶段不可取消，同桌面端语义）。
  void cancelDownload() {
    final phase = downloadState.value.phase;
    if (phase == UpdatePhase.verifying || phase == UpdatePhase.installing) {
      return;
    }
    _cancelToken?.cancel();
    _cancelToken = null;
    downloadState.value = UpdateDownloadState.idle;
  }

  /// 调起 Android 系统包安装器安装已校验通过的 APK。
  Future<InstallLaunchResult> installReady() async {
    final current = downloadState.value;
    final path = current.packagePath;
    if (path == null || path.isEmpty) {
      return const InstallLaunchResult(
        InstallLaunchStatus.failed,
        message: 'No downloaded package',
      );
    }

    downloadState.value = current.copyWith(
      phase: UpdatePhase.installing,
      clearError: true,
      clearManualReason: true,
    );

    final result = await platformBridge.installApk(path);
    switch (result.status) {
      case InstallLaunchStatus.launched:
        // 保持 ready 态并保留 packagePath：若用户在系统安装框取消，可直接再次点安装免重下。
        downloadState.value = current.copyWith(
          phase: UpdatePhase.ready,
          clearError: true,
          clearManualReason: true,
        );
      case InstallLaunchStatus.permissionDenied:
        downloadState.value = current.copyWith(
          phase: UpdatePhase.manual,
          manualReason: UpdateManualReason.installPermissionDenied,
          clearError: true,
        );
      case InstallLaunchStatus.unsupported:
        downloadState.value = current.copyWith(
          phase: UpdatePhase.manual,
          manualReason: appInfo.value.isIos
              ? UpdateManualReason.iosPlatform
              : UpdateManualReason.unsupportedPlatform,
          clearError: true,
        );
      case InstallLaunchStatus.failed:
        downloadState.value = current.copyWith(
          phase: UpdatePhase.failed,
          errorMessage: result.message ?? 'update.installFailed'.tr,
          clearManualReason: true,
        );
    }
    return result;
  }

  /// 打开外部发布页（iOS 更新路径 / Android 手动兜底路径）。
  Future<void> openReleasePage(AvailableUpdate update) async {
    final url = update.externalPageUrl.trim();
    if (url.isEmpty) return;
    final opened = await platformBridge.openUrl(url);
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      AppToast.info('update.urlCopied'.tr);
    }
  }

  void _schedulePresentUpdate(AvailableUpdate update) {
    final custom = _onPresentUpdate;
    if (custom != null) {
      custom(update);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed || sheetOpen) return;
      final ctx = _activeOverlayContext();
      if (ctx != null && ctx.mounted) {
        unawaited(showUpdateSheet(ctx, update));
      }
    });
  }

  static BuildContext? _activeOverlayContext() {
    final root = Get.key.currentState?.context;
    if (root is! Element) return null;
    BuildContext? found;
    void visit(Element e) {
      if (found != null) return;
      if (Overlay.maybeOf(e) != null) {
        found = e;
        return;
      }
      e.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return found;
  }
}
