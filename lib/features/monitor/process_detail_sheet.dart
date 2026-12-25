import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../engine/monitor/monitor_collector.dart';
import '../../engine/monitor/monitor_models.dart';
import '../../engine/monitor/monitor_probe.dart';
import '../../shell/shell_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import 'monitor_charts.dart';
import 'session_monitor.dart';

/// 弹出进程详情抽屉（手机底部弹层 / 平板居中浮层，同 ui/Sheet 约定）。
///
/// 特性：
/// - 打开瞬间以 [SessionMonitor.processHistory] 预填充曲线，随后每 2s 增量续采；
/// - 展示 2×2 KPI、CPU/MEM 趋势图、容器/systemd/监听端口/父进程（支持点击钻取 PPID）；
/// - 工作目录支持一键「SFTP 打开目录」或在终端发送 `cd`；
/// - 底部 `SIGTERM` / `SIGKILL` 均经二次确认弹窗保护。
Future<void> showProcessDetailSheet(
  BuildContext context, {
  required SessionMonitor monitor,
  required ProcessItem initialProcess,
  VoidCallback? onRunInTerminal,
}) {
  return showAppSheet<void>(
    context,
    maxHeightFraction: 0.90,
    contentPadding: EdgeInsets.zero,
    child: _ProcessDetailBody(
      monitor: monitor,
      initialProcess: initialProcess,
      onRunInTerminal: onRunInTerminal,
    ),
  );
}

class _ProcessSeed {
  const _ProcessSeed({
    required this.pid,
    required this.name,
    required this.user,
    required this.command,
    required this.cpu,
    required this.state,
  });

  factory _ProcessSeed.fromItem(ProcessItem item) => _ProcessSeed(
    pid: item.pid,
    name: item.name,
    user: item.user,
    command: item.command,
    cpu: item.cpu,
    state: item.state,
  );

  final int pid;
  final String name;
  final String user;
  final String command;
  final double cpu;
  final String state;
}

class _ProcessDetailBody extends StatefulWidget {
  const _ProcessDetailBody({
    required this.monitor,
    required this.initialProcess,
    this.onRunInTerminal,
  });

  final SessionMonitor monitor;
  final ProcessItem initialProcess;
  final VoidCallback? onRunInTerminal;

  @override
  State<_ProcessDetailBody> createState() => _ProcessDetailBodyState();
}

class _ProcessDetailBodyState extends State<_ProcessDetailBody> {
  static const Duration _pollInterval = Duration(seconds: 2);
  static const Duration _retryInterval = Duration(seconds: 5);

  late _ProcessSeed _seed;
  late ProcessDetailCollector _collector;
  final List<_ProcessSeed> _navStack = [];

  ProcessDetail? _detail;
  bool _loading = true;
  bool _paused = false;
  bool _exited = false;
  bool _killing = false;
  String? _error;
  Timer? _timer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _initForSeed(_ProcessSeed.fromItem(widget.initialProcess), withWindow: false);
  }

  void _initForSeed(_ProcessSeed seed, {required bool withWindow}) {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _seed = seed;
    _collector = ProcessDetailCollector(
      fallbackUser: seed.user,
      fallbackCommand: seed.command,
      initialCpu: seed.cpu,
      seededTrend: widget.monitor.processHistory(seed.pid),
    );
    _detail = null;
    _loading = true;
    _exited = false;
    _error = null;
    unawaited(_poll(withMetadata: true, withWindow: withWindow));
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll({
    bool withMetadata = false,
    bool withWindow = false,
  }) async {
    final gen = _generation;
    try {
      final sample = await widget.monitor.pollProcessDetail(
        _seed.pid,
        withMetadata: withMetadata || _collector.needsMetadata,
        withWindow: withWindow,
      );
      if (!mounted || gen != _generation) return;
      final next = _collector.ingest(sample);
      setState(() {
        _loading = false;
        _error = null;
        if (next == null) {
          _exited = true;
        } else {
          _exited = false;
          _detail = next;
        }
      });
      if (!_exited && !_paused) {
        _scheduleNext(_pollInterval);
      }
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error = e is EngineException ? e.message : '$e';
      });
      if (!_paused) {
        _scheduleNext(_retryInterval);
      }
    }
  }

  void _scheduleNext(Duration delay) {
    _timer?.cancel();
    final gen = _generation;
    _timer = Timer(delay, () {
      if (!mounted || gen != _generation || _paused || _exited) return;
      unawaited(_poll());
    });
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    if (_paused) {
      _timer?.cancel();
    } else if (!_exited) {
      unawaited(_poll());
    }
  }

  void _navigateToParent(int ppid, String? parentName) {
    if (ppid <= 0) return;
    _navStack.add(_seed);
    setState(() {
      _initForSeed(
        _ProcessSeed(
          pid: ppid,
          name: (parentName != null && parentName.isNotEmpty)
              ? parentName
              : 'PID $ppid',
          user: '-',
          command: parentName ?? '',
          cpu: 0,
          state: '?',
        ),
        withWindow: true,
      );
    });
  }

  void _navigateBack() {
    if (_navStack.isEmpty) return;
    final prev = _navStack.removeLast();
    setState(() {
      _initForSeed(prev, withWindow: false);
    });
  }

  Future<void> _confirmKill({required bool force}) async {
    final pid = _seed.pid;
    final name = _detail?.name ?? _seed.name;
    final ok = await showAppConfirm(
      context,
      title: force
          ? 'monitor.killForceTitle'.tr
          : 'monitor.killTermTitle'.tr,
      message: (force
              ? 'monitor.killForceMessage'
              : 'monitor.killTermMessage')
          .trParams({'name': name, 'pid': '$pid'}),
      confirmLabel: force ? 'monitor.sigkill'.tr : 'monitor.sigterm'.tr,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _killing = true);
    try {
      await widget.monitor.killProcess(pid, force: force);
      if (!mounted) return;
      AppToast.success('monitor.killSent'.trParams({'pid': '$pid'}));
      unawaited(_poll());
    } on EngineException catch (e) {
      if (mounted) AppToast.error(e.message);
    } catch (e) {
      if (mounted) AppToast.error('$e');
    } finally {
      if (mounted) setState(() => _killing = false);
    }
  }

  void _openDirectoryInSftp(String path) {
    Navigator.of(context).pop();
    Get.find<ShellController>().openSftp(widget.monitor.entry.id, path: path);
  }

  void _cdInTerminal(String path) {
    final entry = widget.monitor.entry;
    if (entry.state.value != SessionState.ready) {
      AppToast.error('monitor.errDisconnected'.tr);
      return;
    }
    entry.session.write('cd ${shellQuote(path)}\n');
    AppToast.success('monitor.cdSent'.trParams({'path': path}));
    Navigator.of(context).pop();
    widget.onRunInTerminal?.call();
  }

  void _copy(String text) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    AppToast.success('common.copied'.tr);
  }

  AppBadgeTone _stateTone(String code) => switch (code) {
    'R' => AppBadgeTone.teal,
    'D' => AppBadgeTone.warning,
    'Z' || 'X' => AppBadgeTone.destructive,
    _ => AppBadgeTone.muted,
  };

  String _stateLabel(String code) => switch (code) {
    'R' => 'monitor.procStateR'.tr,
    'S' => 'monitor.procStateS'.tr,
    'D' => 'monitor.procStateD'.tr,
    'Z' => 'monitor.procStateZ'.tr,
    'T' => 'monitor.procStateT'.tr,
    _ => code,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final detail = _detail;
    final isZh = Get.locale?.languageCode == 'zh';
    final name = detail?.name ?? _seed.name;
    final stateCode = detail?.state ?? _seed.state;
    final user = detail?.user ?? _seed.user;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 头部：进程名 + 状态徽标 + PID + 暂停 / 关闭
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Row(
            children: [
              if (_navStack.isNotEmpty) ...[
                AppIconButton(
                  icon: AppIcons.chevronLeft,
                  size: 32,
                  iconSize: 16,
                  onPressed: _navigateBack,
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          name,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        AppBadge(
                          label: _exited
                              ? 'monitor.procExited'.tr
                              : _stateLabel(stateCode),
                          tone: _exited
                              ? AppBadgeTone.warning
                              : _stateTone(stateCode),
                          monospace: true,
                        ),
                        AppBadge(
                          label: 'PID ${_seed.pid}',
                          tone: AppBadgeTone.muted,
                          monospace: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail?.elapsedSecs != null
                          ? '$user · ${'monitor.runningFor'.trParams({'dur': formatDurationCompact(detail!.elapsedSecs!, isZh: isZh)})}'
                          : user,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        color: t.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              AppIconButton(
                icon: _paused ? AppIcons.play : AppIcons.pause,
                size: 34,
                iconSize: 15,
                tinted: _paused,
                tooltip: (_paused ? 'monitor.resume' : 'monitor.pause').tr,
                onPressed: _exited ? null : _togglePause,
              ),
              const SizedBox(width: 2),
              AppIconButton(
                icon: AppIcons.x,
                size: 34,
                iconSize: 15,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: t.dividerHairline),

        // 主体可滚区域
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: t.destructiveContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: t.onDestructiveContainer,
                      ),
                    ),
                  ),
                ],
                if (_loading && detail == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: AppSpinner(color: t.primary)),
                  )
                else if (detail != null) ...[
                  // 2×2 KPI 卡片
                  Row(
                    children: [
                      Expanded(
                        child: _KpiTile(
                          label: 'monitor.cpu'.tr,
                          value: '${detail.cpuPercent.toStringAsFixed(1)}%',
                          valueColor: t.sky,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _KpiTile(
                          label: 'monitor.rssMem'.tr,
                          value:
                              '${formatMemoryKb(detail.rssKb)} (${detail.memPercent.toStringAsFixed(1)}%)',
                          valueColor: t.teal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _KpiTile(
                          label: 'monitor.threadsFd'.tr,
                          value: detail.fdDenied
                              ? '${detail.threads} / ${'monitor.denied'.tr}'
                              : '${detail.threads} / ${detail.openFds?.toString() ?? '—'}',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _KpiTile(
                          label: 'monitor.diskIo'.tr,
                          value:
                              (detail.ioReadKbps != null &&
                                  detail.ioWriteKbps != null)
                              ? '↓${formatRateKbps(detail.ioReadKbps!, compact: true)} ↑${formatRateKbps(detail.ioWriteKbps!, compact: true)}'
                              : '—',
                        ),
                      ),
                    ],
                  ),

                  // 趋势折线图
                  if (detail.trend.length >= 2) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: t.recessed,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.dividerHairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'monitor.procTrend'.tr,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: t.mutedForeground,
                                  ),
                                ),
                              ),
                              _LegendDot(color: t.sky, label: 'CPU'),
                              const SizedBox(width: 8),
                              _LegendDot(color: t.teal, label: 'MEM'),
                            ],
                          ),
                          const SizedBox(height: 6),
                          MonitorAreaChart(
                            values: detail.trend
                                .map((p) => p.cpuPercent)
                                .toList(growable: false),
                            color: t.sky,
                            secondaryValues: detail.trend
                                .map((p) => p.memPercent)
                                .toList(growable: false),
                            secondaryColor: t.teal,
                            height: 58,
                            formatTooltip: (cpu, mem) =>
                                'CPU ${cpu.toStringAsFixed(1)}% · MEM ${(mem ?? 0).toStringAsFixed(1)}%',
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 上下文（容器 / systemd / 监听端口 / 父进程 / 优先级）
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: t.recessed,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.dividerHairline),
                    ),
                    child: Column(
                      children: [
                        if (detail.container != null)
                          _KvRow(
                            label: 'monitor.container'.tr,
                            trailing: _EllipsisPill(
                              label: detail.container!.displayLabel,
                              bg: t.skySoft,
                              fg: t.sky,
                            ),
                          ),
                        if (detail.service != null)
                          _KvRow(
                            label: 'Systemd',
                            trailing: _EllipsisPill(
                              label: detail.service!.displayLabel,
                              bg: t.tealSoft,
                              fg: t.teal,
                            ),
                          ),
                        if (detail.listeningPorts.isNotEmpty)
                          _KvRow(
                            label: 'monitor.listeningPorts'.tr,
                            value: detail.listeningPorts
                                .take(4)
                                .map((p) => '${p.protocol} ${p.localAddress}')
                                .join(', '),
                          ),
                        if (detail.ppid > 0)
                          _KvRow(
                            label: 'monitor.parentProc'.tr,
                            value: detail.parentName != null
                                ? 'PPID ${detail.ppid} (${detail.parentName})'
                                : 'PPID ${detail.ppid}',
                            valueColor: t.primary,
                            onTap: () => _navigateToParent(
                              detail.ppid,
                              detail.parentName,
                            ),
                          ),
                        _KvRow(
                          label: 'monitor.priorityNice'.tr,
                          value:
                              'PR ${detail.priority} · NI ${detail.nice} · Vm ${formatMemoryKb(detail.vmSizeKb)}',
                        ),
                      ],
                    ),
                  ),

                  // 工作目录 + 快捷打开 SFTP / 终端 cd
                  if (detail.cwd.isAvailable || detail.exe.isAvailable) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: t.recessed,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.dividerHairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (detail.cwd.isAvailable)
                            _KvRow(
                              label: 'monitor.workingDir'.tr,
                              value: detail.cwd.path!,
                              onTap: () => _copy(detail.cwd.path!),
                            ),
                          if (detail.exe.isAvailable)
                            _KvRow(
                              label: 'monitor.executable'.tr,
                              value:
                                  '${detail.exe.path!}${detail.exeDeleted ? ' (deleted)' : ''}',
                              onTap: () => _copy(detail.exe.path!),
                            ),
                          if (detail.cwd.isAvailable) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: AppButton(
                                    label: 'monitor.openInSftp'.tr,
                                    icon: AppIcons.folder,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    expanded: true,
                                    onPressed: () =>
                                        _openDirectoryInSftp(detail.cwd.path!),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: AppButton(
                                    label: 'monitor.cdInTerminal'.tr,
                                    icon: AppIcons.terminal,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    expanded: true,
                                    onPressed: () =>
                                        _cdInTerminal(detail.cwd.path!),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // 完整启动命令
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'monitor.commandLine'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: t.mutedForeground,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _copy(detail.commandLine),
                        child: Text(
                          'common.copy'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: t.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: t.recessed,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.dividerHairline),
                    ),
                    child: SelectableText(
                      detail.commandLine,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        height: 1.45,
                        color: t.foreground,
                      ),
                    ),
                  ),
                ] else if (_exited)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'monitor.procExitedHint'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          color: t.mutedForeground,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 底部固定动作栏：SIGTERM / SIGKILL
        Divider(height: 1, color: t.dividerHairline),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'monitor.sendSigterm'.tr,
                    variant: AppButtonVariant.outline,
                    size: AppButtonSize.sm,
                    expanded: true,
                    disabled: _exited || _killing,
                    onPressed: () => _confirmKill(force: false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton(
                    label: 'monitor.sendSigkill'.tr,
                    variant: AppButtonVariant.danger,
                    size: AppButtonSize.sm,
                    expanded: true,
                    loading: _killing,
                    disabled: _exited,
                    onPressed: () => _confirmKill(force: true),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.recessed,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.dividerHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: t.mutedForeground),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor ?? t.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 10,
            color: context.tokens.mutedForeground,
          ),
        ),
      ],
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({
    required this.label,
    this.value,
    this.trailing,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String? value;
  final Widget? trailing;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: t.mutedForeground),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child:
                  trailing ??
                  Text(
                    value ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: valueColor ?? t.foreground,
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}

/// 可截断胶囊标签（用于容器名、systemd 单元名等可能很长的动态值，避免徽标溢出）。
class _EllipsisPill extends StatelessWidget {
  const _EllipsisPill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.1,
        ),
      ),
    );
  }
}
