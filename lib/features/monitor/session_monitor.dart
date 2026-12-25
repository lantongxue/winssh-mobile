import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../domain/models.dart';
import '../../engine/api.dart';
import '../../engine/monitor/monitor_collector.dart';
import '../../engine/monitor/monitor_models.dart';
import '../../engine/monitor/monitor_parser.dart';
import '../../engine/monitor/monitor_probe.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';

/// 绑定到单条 SSH [SessionEntry] 的性能监控运行时。
///
/// 生命周期与会话绑定，按活跃观察者（终端迷你条 / 监控概览页 / 进程管理页）
/// 自动切换采样档位与间隔；零观察者或后台挂起时零轮询开销。
class SessionMonitor {
  SessionMonitor(this.entry) {
    _stateWorker = ever<SessionState>(entry.state, _onSessionStateChanged);
  }

  static const Duration retryInterval = Duration(seconds: 10);

  final SessionEntry entry;
  final MonitorCollector _collector = MonitorCollector();

  final telemetry = Rxn<MonitorTelemetry>();
  final error = RxnString();
  final unsupported = false.obs;
  final polling = false.obs;
  final paused = false.obs;

  int _stripViewers = 0;
  int _overviewViewers = 0;
  int _processViewers = 0;
  bool _inBackground = false;
  bool _disposed = false;
  bool _inFlight = false;
  int _generation = 0;
  Timer? _timer;
  Worker? _stateWorker;

  bool get hasAnyViewer =>
      _stripViewers > 0 || _overviewViewers > 0 || _processViewers > 0;

  bool get isFullViewActive => _overviewViewers > 0 || _processViewers > 0;

  MonitorIntervals get intervals => entry.host.monitorIntervals;

  /// 获取某 PID 已积累的后台趋势曲线，用于进程详情抽屉无冷启动渲染。
  List<ProcessTrendPoint> processHistory(int pid) =>
      _collector.processHistory(pid);

  /// 挂载终端迷你条观察者（轻量采样）。返回卸载回调。
  VoidCallback attachStrip() {
    _stripViewers++;
    _reconcilePolling(immediate: telemetry.value == null);
    var detached = false;
    return () {
      if (detached) return;
      detached = true;
      _stripViewers = (_stripViewers - 1).clamp(0, 1 << 20);
      _reconcilePolling();
    };
  }

  /// 挂载监控概览页观察者（全量采样 + 每核 + 前 40 进程）。返回卸载回调。
  VoidCallback attachOverview() {
    _overviewViewers++;
    _reconcilePolling(immediate: true);
    var detached = false;
    return () {
      if (detached) return;
      detached = true;
      _overviewViewers = (_overviewViewers - 1).clamp(0, 1 << 20);
      _reconcilePolling();
    };
  }

  /// 挂载进程列表页观察者（全量不截断进程列表）。返回卸载回调。
  VoidCallback attachProcesses() {
    _processViewers++;
    _reconcilePolling(immediate: true);
    var detached = false;
    return () {
      if (detached) return;
      detached = true;
      _processViewers = (_processViewers - 1).clamp(0, 1 << 20);
      _reconcilePolling();
    };
  }

  void setPaused(bool value) {
    if (paused.value == value) return;
    paused.value = value;
    if (value) {
      _cancelTimer();
    } else {
      _reconcilePolling(immediate: true);
    }
  }

  /// App 前后台切换联动（由 [SessionsController] 转发）。
  void onAppLifecycleChanged(AppLifecycleState state) {
    if (_disposed) return;
    final shouldPause = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>().monitorPauseInBackground.value
        : true;
    if (state == AppLifecycleState.resumed) {
      final wasBg = _inBackground;
      _inBackground = false;
      if (wasBg && hasAnyViewer && !paused.value) {
        _reconcilePolling(immediate: true);
      }
    } else if (shouldPause &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.inactive)) {
      _inBackground = true;
      _cancelTimer();
    }
  }

  /// 立即执行一次采集（刷新按钮、重新检测或结束进程后调用）。
  Future<void> refreshNow() async {
    if (_disposed || entry.state.value != SessionState.ready) return;
    unsupported.value = false;
    _cancelTimer();
    await _pollOnce(force: true);
  }

  /// 向远端进程发送 SIGTERM / SIGKILL。
  Future<void> killProcess(int pid, {bool force = false}) async {
    if (_disposed || entry.state.value != SessionState.ready) {
      throw const EngineException('连接已断开');
    }
    final cmd = buildKillProcessCommand(pid, force: force);
    final res = await entry.session.exec(
      cmd,
      timeout: const Duration(seconds: 8),
    );
    if (res.exitCode != null && res.exitCode != 0) {
      final msg = res.stderr.trim().isNotEmpty
          ? res.stderr.trim()
          : 'exit ${res.exitCode}';
      throw EngineException(msg);
    }
    if (!_disposed && hasAnyViewer) {
      unawaited(refreshNow());
    }
  }

  /// 单次采集指定 PID 的进程详情原始样本（供 [ProcessDetailSheet] 轮询）。
  Future<ProcessDetailSample> pollProcessDetail(
    int pid, {
    required bool withMetadata,
    required bool withWindow,
  }) async {
    if (_disposed || entry.state.value != SessionState.ready) {
      throw const EngineException('连接已断开');
    }
    final script = buildProcessDetailScript(
      pid,
      withMetadata: withMetadata,
      withWindow: withWindow,
    );
    final res = await entry.session.exec(
      script,
      timeout: const Duration(seconds: 12),
    );
    return parseProcessDetailProbe(res.stdout);
  }

  /// 更新本主机采集节奏：先在当前会话即时生效并重排定时器，再异步写回 SQLite。
  Future<void> updateIntervals(MonitorIntervals next) async {
    final clamped = next.clamped();
    final updated = entry.host.copyWith(
      monitorIntervalSecs: clamped.monitorSecs,
      statusIntervalSecs: clamped.statusSecs,
    );
    entry.host = updated;
    entry.hostRevision.value++;
    _reconcilePolling(immediate: false);
    if (Get.isRegistered<HostsController>()) {
      await Get.find<HostsController>().updateHost(updated);
    }
  }

  void _onSessionStateChanged(SessionState state) {
    if (_disposed) return;
    if (state == SessionState.ready) {
      error.value = null;
      if (hasAnyViewer && !paused.value && !_inBackground) {
        _reconcilePolling(immediate: true);
      }
    } else if (state == SessionState.connecting) {
      // 重连换了新连接，旧连接上的累计计数器不能再用于相减。
      _generation++;
      _cancelTimer();
      _collector.reset();
      unsupported.value = false;
      error.value = null;
    } else if (state == SessionState.disconnected ||
        state == SessionState.failed) {
      _generation++;
      _cancelTimer();
      polling.value = false;
      if (telemetry.value != null) {
        error.value = 'monitor.errDisconnected'.tr;
      }
    }
  }

  MonitorProbeOptions _currentOptions() {
    if (_processViewers > 0) return const MonitorProbeOptions.allProcesses();
    if (_overviewViewers > 0) return const MonitorProbeOptions.full();
    return const MonitorProbeOptions.light();
  }

  Duration _currentInterval() {
    if (error.value != null) return retryInterval;
    final iv = intervals;
    return Duration(
      seconds: isFullViewActive ? iv.monitorSecs : iv.statusSecs,
    );
  }

  void _reconcilePolling({bool immediate = false}) {
    if (_disposed) return;
    if (!hasAnyViewer ||
        paused.value ||
        _inBackground ||
        unsupported.value ||
        entry.state.value != SessionState.ready) {
      _cancelTimer();
      return;
    }
    if (immediate) {
      _cancelTimer();
      unawaited(_pollOnce());
    } else if (_timer == null && !_inFlight) {
      _scheduleNext();
    }
  }

  void _scheduleNext() {
    _cancelTimer();
    if (_disposed ||
        !hasAnyViewer ||
        paused.value ||
        _inBackground ||
        unsupported.value ||
        entry.state.value != SessionState.ready) {
      return;
    }
    _timer = Timer(_currentInterval(), () {
      _timer = null;
      unawaited(_pollOnce());
    });
  }

  Future<void> _pollOnce({bool force = false}) async {
    if (_disposed || entry.state.value != SessionState.ready) return;
    if (!force && (!hasAnyViewer || paused.value || _inBackground)) return;
    if (_inFlight) return;

    final gen = _generation;
    final options = _currentOptions();
    _inFlight = true;
    polling.value = true;

    final sw = Stopwatch()..start();
    try {
      final res = await entry.session.exec(
        buildMonitorScript(options),
        timeout: const Duration(seconds: 12),
      );
      sw.stop();
      if (_disposed || gen != _generation) return;

      final sample = parseMonitorProbe(res.stdout);
      final windowMs = (sample.windowSecs * 1000.0).round();
      final rttMs = (sw.elapsedMilliseconds - windowMs).clamp(1, 99999);

      final snapshot = _collector.ingest(sample, latencyMs: rttMs);
      unsupported.value = false;
      error.value = null;
      telemetry.value = snapshot;
    } on MonitorProbeException catch (e) {
      if (_disposed || gen != _generation) return;
      if (e.kind == MonitorProbeErrorKind.unsupportedOs) {
        unsupported.value = true;
        error.value = null;
        return; // 非 Linux 主机不循环空打
      }
      error.value = 'monitor.errIncomplete'.tr;
    } on EngineException catch (e) {
      if (_disposed || gen != _generation) return;
      error.value = e.message;
    } catch (e) {
      if (_disposed || gen != _generation) return;
      error.value = '$e';
    } finally {
      _inFlight = false;
      if (!_disposed) {
        polling.value = false;
        _scheduleNext();
      }
    }
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _cancelTimer();
    _stateWorker?.dispose();
    _stateWorker = null;
  }
}
