import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../domain/models.dart';
import '../../engine/api.dart';
import '../../engine/monitor/monitor_collector.dart';
import '../../engine/monitor/monitor_models.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/chip.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/segmented.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'monitor_charts.dart';
import 'process_detail_sheet.dart';
import 'session_monitor.dart';

enum MonitorTab { overview, processes, policy }

enum _ProcSort { cpu, mem, pid }

/// 服务器性能监控主体视图（手机整页 `MonitorPage` 与平板终端右侧分屏面板共用）。
class MonitorContentView extends StatefulWidget {
  const MonitorContentView({
    super.key,
    required this.monitor,
    this.compact = false,
    this.onRunInTerminal,
  });

  final SessionMonitor monitor;

  /// 平板右侧 340pt 分屏面板时为 true，稍微收紧内边距。
  final bool compact;

  /// 进程详情内执行「终端 cd」后的回调（手机整页用于 pop 回终端）。
  final VoidCallback? onRunInTerminal;

  @override
  State<MonitorContentView> createState() => _MonitorContentViewState();
}

class _MonitorContentViewState extends State<MonitorContentView> {
  MonitorTab _tab = MonitorTab.overview;
  _ProcSort _sort = _ProcSort.cpu;
  bool _coresExpanded = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  late int _editMonitorSecs;
  late int _editStatusSecs;
  bool _savingPolicy = false;

  VoidCallback? _detachViewer;

  @override
  void initState() {
    super.initState();
    final iv = widget.monitor.intervals;
    _editMonitorSecs = iv.monitorSecs;
    _editStatusSecs = iv.statusSecs;
    _attachCurrentTab();
  }

  @override
  void didUpdateWidget(covariant MonitorContentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.monitor != widget.monitor) {
      _detachViewer?.call();
      _detachViewer = null;
      final iv = widget.monitor.intervals;
      _editMonitorSecs = iv.monitorSecs;
      _editStatusSecs = iv.statusSecs;
      _attachCurrentTab();
    }
  }

  @override
  void dispose() {
    _detachViewer?.call();
    _detachViewer = null;
    _searchCtrl.dispose();
    super.dispose();
  }

  void _attachCurrentTab() {
    _detachViewer?.call();
    _detachViewer = _tab == MonitorTab.processes
        ? widget.monitor.attachProcesses()
        : widget.monitor.attachOverview();
  }

  void _switchTab(MonitorTab next) {
    if (_tab == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tab = next;
      if (next == MonitorTab.policy) {
        final iv = widget.monitor.intervals;
        _editMonitorSecs = iv.monitorSecs;
        _editStatusSecs = iv.statusSecs;
      }
    });
    _attachCurrentTab();
  }

  bool get _policyDirty {
    final iv = widget.monitor.intervals;
    return _editMonitorSecs != iv.monitorSecs ||
        _editStatusSecs != iv.statusSecs;
  }

  Future<void> _savePolicy() async {
    setState(() => _savingPolicy = true);
    try {
      await widget.monitor.updateIntervals(
        MonitorIntervals(
          monitorSecs: _editMonitorSecs,
          statusSecs: _editStatusSecs,
        ),
      );
      if (mounted) {
        AppToast.success('monitor.policySaved'.tr);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error('monitor.policySaveFailed'.trParams({'reason': '$e'}));
      }
    } finally {
      if (mounted) setState(() => _savingPolicy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = widget.monitor;
    final hPad = widget.compact ? 10.0 : AppSpacing.lg;

    return Obx(() {
      final data = m.telemetry.value;
      final err = m.error.value;
      final unsupported = m.unsupported.value;
      final sessionState = m.entry.state.value;
      final procCount = data?.processTotal ?? data?.processes.length;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data != null) _SystemRibbon(telemetry: data, compact: widget.compact),
          if (err != null && data != null)
            _StaleBanner(
              message: err,
              disconnected:
                  sessionState == SessionState.disconnected ||
                  sessionState == SessionState.failed,
              onReconnect: () =>
                  Get.find<SessionsController>().reconnect(m.entry),
              onRetry: m.refreshNow,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 8),
            child: AppSegmentedControl<MonitorTab>(
              value: _tab,
              onChanged: _switchTab,
              segments: [
                AppSegment(
                  value: MonitorTab.overview,
                  label: 'monitor.tabOverview'.tr,
                ),
                AppSegment(
                  value: MonitorTab.processes,
                  label: procCount != null
                      ? 'monitor.tabProcessesCount'.trParams({
                          'n': '$procCount',
                        })
                      : 'monitor.tabProcesses'.tr,
                ),
                AppSegment(
                  value: MonitorTab.policy,
                  label: 'monitor.tabPolicy'.tr,
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              MonitorTab.policy => _buildPolicyTab(context, hPad),
              MonitorTab.overview => _buildDataGuard(
                context,
                hPad: hPad,
                data: data,
                err: err,
                unsupported: unsupported,
                sessionState: sessionState,
                builder: (telemetry) =>
                    _buildOverviewTab(context, telemetry, hPad),
              ),
              MonitorTab.processes => _buildDataGuard(
                context,
                hPad: hPad,
                data: data,
                err: err,
                unsupported: unsupported,
                sessionState: sessionState,
                builder: (telemetry) =>
                    _buildProcessesTab(context, telemetry, hPad, t),
              ),
            },
          ),
        ],
      );
    });
  }

  Widget _buildDataGuard(
    BuildContext context, {
    required double hPad,
    required MonitorTelemetry? data,
    required String? err,
    required bool unsupported,
    required SessionState sessionState,
    required Widget Function(MonitorTelemetry telemetry) builder,
  }) {
    if (unsupported) {
      return _UnsupportedView(onRetry: widget.monitor.refreshNow);
    }
    if (data != null) {
      return builder(data);
    }
    if (sessionState == SessionState.disconnected ||
        sessionState == SessionState.failed) {
      return _DisconnectedEmptyView(
        reason: err ?? widget.monitor.entry.reason.value,
        onReconnect: () =>
            Get.find<SessionsController>().reconnect(widget.monitor.entry),
      );
    }
    if (err != null) {
      return _ErrorEmptyView(message: err, onRetry: widget.monitor.refreshNow);
    }
    return _LoadingSkeleton(hPad: hPad);
  }

  Widget _buildOverviewTab(
    BuildContext context,
    MonitorTelemetry data,
    double hPad,
  ) {
    final t = context.tokens;
    final cores = data.cpuPerCore;
    final showCoreToggle = cores.length > 8;
    final visibleCores = (!showCoreToggle || _coresExpanded)
        ? cores
        : cores.sublist(0, 8);
    final corePalette = [
      t.sky,
      t.teal,
      t.magenta,
      t.coral,
      t.warning,
      t.primary,
      t.success,
      t.sky,
    ];
    final rttStats = data.latencySummary;

    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 2, hPad, AppSpacing.xxl),
      children: [
        // 1. CPU 总占用 + 每核环形图
        AppSurface(
          padding: EdgeInsets.all(widget.compact ? 11 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CardHeader(
                icon: AppIcons.cpu,
                iconColor: t.sky,
                title: 'monitor.cpuUsage'.tr,
                value: '${data.cpuPercent.toStringAsFixed(1)}%',
                valueColor: _loadColor(t, data.cpuPercent, defaultColor: t.sky),
              ),
              const SizedBox(height: 8),
              MonitorAreaChart(
                values: data.cpuHistory,
                color: t.sky,
                maxValue: 100,
                height: widget.compact ? 64 : 78,
                formatTooltip: (v, _) => '${v.toStringAsFixed(1)}%',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _BreakdownSwatch(
                    color: t.sky,
                    label:
                        '${'monitor.cpuUser'.tr} ${data.cpuUserPercent.toStringAsFixed(1)}%',
                  ),
                  _BreakdownSwatch(
                    color: t.magenta,
                    label:
                        '${'monitor.cpuSys'.tr} ${data.cpuSysPercent.toStringAsFixed(1)}%',
                  ),
                  _BreakdownSwatch(
                    color: t.warning,
                    label:
                        '${'monitor.cpuIowait'.tr} ${data.cpuIowaitPercent.toStringAsFixed(1)}%',
                  ),
                ],
              ),
              if (cores.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: t.dividerHairline),
                ),
                Row(
                  children: [
                    Text(
                      'monitor.cpuCores'.tr,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'monitor.coresCount'.trParams({'n': '${cores.length}'}),
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: t.teal,
                      ),
                    ),
                    const Spacer(),
                    if (showCoreToggle)
                      GestureDetector(
                        onTap: () =>
                            setState(() => _coresExpanded = !_coresExpanded),
                        child: Text(
                          (_coresExpanded
                                  ? 'monitor.collapseCores'
                                  : 'monitor.expandCores')
                              .trParams({'n': '${cores.length}'}),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: t.primary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: widget.compact ? 10 : 14,
                  runSpacing: 10,
                  alignment: WrapAlignment.start,
                  children: [
                    for (var i = 0; i < visibleCores.length; i++)
                      MonitorCoreRing(
                        index: i,
                        percent: visibleCores[i],
                        color: corePalette[i % corePalette.length],
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. 内存 & Swap
        AppSurface(
          padding: EdgeInsets.all(widget.compact ? 11 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CardHeader(
                icon: AppIcons.layers,
                iconColor: t.teal,
                title: 'monitor.memorySwap'.tr,
                value: '${data.mem.usedPercent.toStringAsFixed(1)}%',
                valueColor: _loadColor(
                  t,
                  data.mem.usedPercent,
                  defaultColor: t.teal,
                ),
              ),
              const SizedBox(height: 8),
              MonitorAreaChart(
                values: data.memoryHistory,
                color: t.teal,
                maxValue: 100,
                height: widget.compact ? 42 : 48,
                formatTooltip: (v, _) => '${v.toStringAsFixed(1)}%',
              ),
              const SizedBox(height: 9),
              MonitorSegmentedBar(
                segments: [
                  (fraction: data.mem.usedPercent / 100.0, color: t.teal),
                  (
                    fraction: data.mem.cachePercent / 100.0,
                    color: t.sky.withValues(alpha: 0.72),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'monitor.memUsedCache'.trParams({
                        'used': '${data.mem.usedGb.toStringAsFixed(1)}G',
                        'cache': '${data.mem.cacheGb.toStringAsFixed(1)}G',
                      }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        color: t.mutedForeground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${data.mem.totalGb.toStringAsFixed(1)} GB',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: t.mutedForeground,
                    ),
                  ),
                ],
              ),
              if (data.mem.swapTotalKb > 0) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(height: 1, color: t.dividerHairline),
                ),
                Row(
                  children: [
                    Text(
                      'Swap',
                      style: TextStyle(
                        fontSize: 11,
                        color: t.mutedForeground,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${data.mem.swapUsedGb.toStringAsFixed(1)} / ${data.mem.swapTotalGb.toStringAsFixed(1)} GB (${data.mem.swapPercent.round()}%)',
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        color: t.mutedForeground,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                MonitorSegmentedBar(
                  height: 5,
                  segments: [
                    (fraction: data.mem.swapPercent / 100.0, color: t.magenta),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3. 网络吞吐
        AppSurface(
          padding: EdgeInsets.all(widget.compact ? 11 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppIcon(
                    AppIcons.arrowUpDown,
                    size: 15,
                    color: t.magenta,
                    preserveColor: true,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'monitor.networkIo'.tr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: t.foreground,
                      ),
                    ),
                  ),
                  if (data.primaryInterface.isNotEmpty)
                    AppBadge(
                      label: data.primaryInterface,
                      tone: AppBadgeTone.muted,
                      monospace: true,
                    ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: _NetTile(
                      label: 'monitor.netIn'.tr,
                      rate: formatRateKbps(data.netInKbps),
                      color: t.teal,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _NetTile(
                      label: 'monitor.netOut'.tr,
                      rate: formatRateKbps(data.netOutKbps),
                      color: t.magenta,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              MonitorAreaChart(
                values: data.netInHistory,
                color: t.teal,
                secondaryValues: data.netOutHistory,
                secondaryColor: t.magenta,
                height: widget.compact ? 46 : 54,
                formatTooltip: (rx, tx) =>
                    '↓${formatRateKbps(rx, compact: true)} · ↑${formatRateKbps(tx ?? 0, compact: true)}',
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${'monitor.bootTotal'.tr} ↓ ${Fmt.bytes(data.netRxTotalBytes)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        color: t.mutedForeground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '↑ ${Fmt.bytes(data.netTxTotalBytes)}',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: t.mutedForeground,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 4. 磁盘空间（多挂载点）
        if (data.disks.isNotEmpty) ...[
          AppSurface(
            padding: EdgeInsets.all(widget.compact ? 11 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AppIcon(
                      AppIcons.hardDrive,
                      size: 15,
                      color: t.coral,
                      preserveColor: true,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'monitor.diskMounts'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: t.foreground,
                        ),
                      ),
                    ),
                    AppBadge(
                      label: 'monitor.mountsCount'.trParams({
                        'n': '${data.disks.length}',
                      }),
                      tone: AppBadgeTone.muted,
                      monospace: true,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < data.disks.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _DiskMountRow(mount: data.disks[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 5. RTT 往返时延
        AppSurface(
          padding: EdgeInsets.all(widget.compact ? 11 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CardHeader(
                icon: AppIcons.gauge,
                iconColor: t.warning,
                title: 'monitor.rttTitle'.tr,
                value: '${data.latencyMs}ms',
                valueColor: data.latencyMs >= 200
                    ? t.destructive
                    : (data.latencyMs >= 80 ? t.warning : t.teal),
              ),
              const SizedBox(height: 8),
              MonitorAreaChart(
                values: data.latencyHistory
                    .map((v) => v.toDouble())
                    .toList(growable: false),
                color: t.warning,
                height: widget.compact ? 40 : 46,
                formatTooltip: (v, _) => '${v.round()}ms',
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Min ${rttStats.min}ms',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: t.mutedForeground,
                    ),
                  ),
                  Text(
                    'Avg ${rttStats.avg}ms',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: t.mutedForeground,
                    ),
                  ),
                  Text(
                    'Max ${rttStats.max}ms',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: t.mutedForeground,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProcessesTab(
    BuildContext context,
    MonitorTelemetry data,
    double hPad,
    AppTokens t,
  ) {
    final q = _query.trim().toLowerCase();
    final filtered = data.processes.where((p) {
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.command.toLowerCase().contains(q) ||
          p.user.toLowerCase().contains(q) ||
          '${p.pid}'.contains(q);
    }).toList();

    switch (_sort) {
      case _ProcSort.cpu:
        filtered.sort((a, b) => b.cpu.compareTo(a.cpu));
      case _ProcSort.mem:
        filtered.sort((a, b) => b.mem.compareTo(a.mem));
      case _ProcSort.pid:
        filtered.sort((a, b) => a.pid.compareTo(b.pid));
    }

    final paused = widget.monitor.paused.value;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _searchCtrl,
                      hint: 'monitor.procSearchHint'.tr,
                      dense: true,
                      prefix: AppIcon(
                        AppIcons.search,
                        size: 15,
                        color: t.mutedForeground,
                        preserveColor: true,
                      ),
                      suffix: _query.isNotEmpty
                          ? GestureDetector(
                              onTap: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: AppIcon(
                                  AppIcons.x,
                                  size: 13,
                                  color: t.mutedForeground,
                                  preserveColor: true,
                                ),
                              ),
                            )
                          : null,
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppIconButton(
                    icon: paused ? AppIcons.play : AppIcons.pause,
                    size: 36,
                    iconSize: 15,
                    subtle: !paused,
                    tinted: paused,
                    tooltip: (paused ? 'monitor.resume' : 'monitor.pause').tr,
                    onPressed: () => widget.monitor.setPaused(!paused),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  AppFilterChip(
                    label: 'monitor.sortCpu'.tr,
                    compact: true,
                    selected: _sort == _ProcSort.cpu,
                    onTap: () => setState(() => _sort = _ProcSort.cpu),
                  ),
                  const SizedBox(width: 6),
                  AppFilterChip(
                    label: 'monitor.sortMem'.tr,
                    compact: true,
                    selected: _sort == _ProcSort.mem,
                    onTap: () => setState(() => _sort = _ProcSort.mem),
                  ),
                  const SizedBox(width: 6),
                  AppFilterChip(
                    label: 'monitor.sortPid'.tr,
                    compact: true,
                    selected: _sort == _ProcSort.pid,
                    onTap: () => setState(() => _sort = _ProcSort.pid),
                  ),
                  const Spacer(),
                  Text(
                    paused
                        ? 'monitor.pausedLabel'.tr
                        : 'monitor.everySecs'.trParams({
                            'n': '${widget.monitor.intervals.monitorSecs}',
                          }),
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: paused ? t.warning : t.faintForeground,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    data.processes.isEmpty
                        ? 'monitor.procsSampling'.tr
                        : 'monitor.procsNoMatch'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      color: t.mutedForeground,
                    ),
                  ),
                )
              : Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, AppSpacing.lg),
                  child: AppSurface(
                    padding: EdgeInsets.zero,
                    clip: true,
                    child: ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: t.dividerHairline),
                      itemBuilder: (context, index) {
                        final p = filtered[index];
                        return _ProcessRow(
                          process: p,
                          onTap: () => showProcessDetailSheet(
                            context,
                            monitor: widget.monitor,
                            initialProcess: p,
                            onRunInTerminal: widget.onRunInTerminal,
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPolicyTab(BuildContext context, double hPad) {
    final t = context.tokens;
    final settings = Get.find<SettingsController>();

    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, AppSpacing.xxl),
      children: [
        _SectionLabel('monitor.policyHostSection'.tr),
        AppSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _IntervalEditor(
                title: 'monitor.intervalPanelTitle'.tr,
                hint: 'monitor.intervalPanelHint'.tr,
                value: _editMonitorSecs,
                min: MonitorIntervals.monitorRange.$1,
                max: MonitorIntervals.monitorRange.$2,
                presets: const [1, 3, 5, 10],
                onChanged: (v) => setState(() => _editMonitorSecs = v),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: t.dividerHairline),
              ),
              _IntervalEditor(
                title: 'monitor.intervalStatusTitle'.tr,
                hint: 'monitor.intervalStatusHint'.tr,
                value: _editStatusSecs,
                min: MonitorIntervals.statusRange.$1,
                max: MonitorIntervals.statusRange.$2,
                presets: const [5, 8, 15, 30],
                onChanged: (v) => setState(() => _editStatusSecs = v),
              ),
              const SizedBox(height: 14),
              AppButton(
                label: 'monitor.policySave'.tr,
                expanded: true,
                loading: _savingPolicy,
                disabled: !_policyDirty,
                onPressed: _savePolicy,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionLabel('monitor.policyGlobalSection'.tr),
        AppSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            children: [
              Obx(
                () => _SwitchRow(
                  title: 'monitor.showTermStrip'.tr,
                  subtitle: 'monitor.showTermStripHint'.tr,
                  value: settings.terminalMonitorStrip.value,
                  onChanged: settings.setTerminalMonitorStrip,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 1, color: t.dividerHairline),
              ),
              Obx(
                () => _SwitchRow(
                  title: 'monitor.pauseInBg'.tr,
                  subtitle: 'monitor.pauseInBgHint'.tr,
                  value: settings.monitorPauseInBackground.value,
                  onChanged: settings.setMonitorPauseInBackground,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'monitor.policyInteropNote'.tr,
            style: TextStyle(
              fontSize: 11.5,
              color: t.mutedForeground,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Color _loadColor(AppTokens t, double pct, {required Color defaultColor}) {
    if (pct >= 85) return t.destructive;
    if (pct >= 65) return t.warning;
    return defaultColor;
  }
}

class _SystemRibbon extends StatelessWidget {
  const _SystemRibbon({required this.telemetry, required this.compact});

  final MonitorTelemetry telemetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isZh = Get.locale?.languageCode == 'zh';
    final uptime = formatDurationCompact(telemetry.uptimeSecs, isZh: isZh);
    final load = telemetry.loadAvg;
    final loadText =
        '${load[0].toStringAsFixed(2)} ${load[1].toStringAsFixed(2)} ${load[2].toStringAsFixed(2)}';
    final coreCount = telemetry.cpuPerCore.length;
    final loadColor = (coreCount > 0 && load[0] >= coreCount)
        ? t.warning
        : t.teal;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : AppSpacing.lg,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: t.recessed,
        border: Border(bottom: BorderSide(color: t.dividerHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${'monitor.uptimeLabel'.tr} $uptime',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: t.foreground,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${'monitor.loadLabel'.tr} ',
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11,
              color: t.mutedForeground,
            ),
          ),
          Text(
            loadText,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: loadColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({
    required this.message,
    required this.disconnected,
    required this.onReconnect,
    required this.onRetry,
  });

  final String message;
  final bool disconnected;
  final VoidCallback onReconnect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.destructiveContainer,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.destructive.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          AppIcon(
            AppIcons.triangleAlert,
            size: 15,
            color: t.onDestructiveContainer,
            preserveColor: true,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: t.onDestructiveContainer,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            label: (disconnected ? 'session.reconnect' : 'common.retry').tr,
            size: AppButtonSize.sm,
            variant: AppButtonVariant.danger,
            onPressed: disconnected ? onReconnect : onRetry,
          ),
        ],
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.valueColor,
  });

  final String icon;
  final Color iconColor;
  final String title;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        AppIcon(icon, size: 15, color: iconColor, preserveColor: true),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.foreground,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

class _BreakdownSwatch extends StatelessWidget {
  const _BreakdownSwatch({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 10.5,
            color: context.tokens.mutedForeground,
          ),
        ),
      ],
    );
  }
}

class _NetTile extends StatelessWidget {
  const _NetTile({
    required this.label,
    required this.rate,
    required this.color,
  });

  final String label;
  final String rate;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.recessed,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.dividerHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(fontSize: 10.5, color: t.mutedForeground),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            rate,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiskMountRow extends StatelessWidget {
  const _DiskMountRow({required this.mount});

  final DiskMount mount;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pct = mount.usedPercent;
    final barColor = pct >= 95
        ? t.destructive
        : (pct >= 85 ? t.warning : t.coral);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                mount.mountPoint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: t.foreground,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                mount.filesystem,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 10,
                  color: t.faintForeground,
                ),
              ),
            ),
            Text(
              '${pct.round()}%',
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: barColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        MonitorSegmentedBar(
          segments: [(fraction: pct / 100.0, color: barColor)],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                '${mount.usedGb.toStringAsFixed(1)} GB ${'monitor.used'.tr}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 10.5,
                  color: t.mutedForeground,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${mount.availGb.toStringAsFixed(1)} / ${mount.totalGb.toStringAsFixed(1)} GB',
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 10.5,
                color: t.mutedForeground,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({required this.process, required this.onTap});

  final ProcessItem process;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cpuColor = process.cpu >= 50
        ? t.destructive
        : (process.cpu >= 15
              ? t.warning
              : (process.cpu >= 5 ? t.sky : t.foreground));
    final (stateBg, stateFg) = switch (process.state) {
      'R' => (t.tealSoft, t.teal),
      'D' => (t.warningSoft, t.warning),
      'Z' || 'X' => (t.destructiveContainer, t.onDestructiveContainer),
      _ => (t.well, t.mutedForeground),
    };

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            process.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: t.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: stateBg,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            process.state,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: stateFg,
                              height: 1.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${process.pid}',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10.5,
                            color: t.faintForeground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2.5),
                    Text(
                      '${process.user} · ${process.command}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        color: t.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${process.cpu.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: cpuColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${process.mem.toStringAsFixed(1)}% · ${formatMemoryKb(process.rssKb)}',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10,
                      color: t.mutedForeground,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 7),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.tokens.mutedForeground,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _IntervalEditor extends StatelessWidget {
  const _IntervalEditor({
    required this.title,
    required this.hint,
    required this.value,
    required this.min,
    required this.max,
    required this.presets,
    required this.onChanged,
  });

  final String title;
  final String hint;
  final int value;
  final int min;
  final int max;
  final List<int> presets;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: t.foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: t.mutedForeground,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: t.recessed,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    icon: AppIcons.minus,
                    size: 28,
                    iconSize: 14,
                    onPressed: value > min ? () => onChanged(value - 1) : null,
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${value}s',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: t.foreground,
                      ),
                    ),
                  ),
                  AppIconButton(
                    icon: AppIcons.plus,
                    size: 28,
                    iconSize: 14,
                    onPressed: value < max ? () => onChanged(value + 1) : null,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in presets)
              AppFilterChip(
                label: '${p}s',
                compact: true,
                selected: value == p,
                onTap: () => onChanged(p),
              ),
          ],
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: t.foreground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  color: t.mutedForeground,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        AppSwitch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton({required this.hPad});

  final double hPad;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: t.well,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, AppSpacing.xxl),
      children: [
        for (var i = 0; i < 3; i++) ...[
          AppSurface(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    bar(96, 14),
                    const Spacer(),
                    bar(48, 16),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  height: i == 0 ? 72 : 46,
                  decoration: BoxDecoration(
                    color: t.well,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    bar(112, 11),
                    const Spacer(),
                    bar(64, 11),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'monitor.sampling'.tr,
              style: TextStyle(fontSize: 12, color: t.mutedForeground),
            ),
          ),
        ),
      ],
    );
  }
}

class _UnsupportedView extends StatelessWidget {
  const _UnsupportedView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: AppSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: t.warningSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    AppIcons.activity,
                    size: 22,
                    color: t.warning,
                    preserveColor: true,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'monitor.unsupportedTitle'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: t.foreground,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'monitor.unsupportedMessage'.tr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: t.mutedForeground,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                AppButton(
                  label: 'monitor.redetect'.tr,
                  icon: AppIcons.refresh,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  onPressed: onRetry,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorEmptyView extends StatelessWidget {
  const _ErrorEmptyView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              AppIcons.circleAlert,
              size: 32,
              color: t.destructive,
              preserveColor: true,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: t.mutedForeground),
            ),
            const SizedBox(height: 14),
            AppButton(
              label: 'common.retry'.tr,
              icon: AppIcons.refresh,
              size: AppButtonSize.sm,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _DisconnectedEmptyView extends StatelessWidget {
  const _DisconnectedEmptyView({this.reason, required this.onReconnect});

  final String? reason;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              AppIcons.wifiOff,
              size: 32,
              color: t.mutedForeground,
              preserveColor: true,
            ),
            const SizedBox(height: 12),
            Text(
              reason != null && reason!.isNotEmpty
                  ? reason!
                  : 'monitor.errDisconnected'.tr,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: t.mutedForeground),
            ),
            const SizedBox(height: 14),
            AppButton(
              label: 'session.reconnect'.tr,
              icon: AppIcons.refresh,
              size: AppButtonSize.sm,
              onPressed: onReconnect,
            ),
          ],
        ),
      ),
    );
  }
}
