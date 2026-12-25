import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../engine/monitor/monitor_collector.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/badge.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';

/// 终端内嵌轻量实时性能状态条：
/// - 仅在 `settings.terminalMonitorStrip` 开启、会话就绪且远端支持 Linux `/proc` 时显示；
/// - 使用轻量采集档位（无 0.3s 窗口、无进程表），轻点直达完整性能监控（或平板展开分屏）。
class TerminalMonitorStrip extends StatefulWidget {
  const TerminalMonitorStrip({
    super.key,
    required this.entry,
    required this.surfaceBg,
    required this.surfaceFg,
    required this.onTap,
    this.topBorder = false,
  });

  final SessionEntry entry;
  final Color surfaceBg;
  final Color surfaceFg;
  final VoidCallback onTap;
  final bool topBorder;

  @override
  State<TerminalMonitorStrip> createState() => _TerminalMonitorStripState();
}

class _TerminalMonitorStripState extends State<TerminalMonitorStrip> {
  VoidCallback? _detach;
  Worker? _settingWorker;

  @override
  void initState() {
    super.initState();
    final settings = Get.find<SettingsController>();
    _syncAttach(settings.terminalMonitorStrip.value);
    _settingWorker = ever<bool>(settings.terminalMonitorStrip, _syncAttach);
  }

  @override
  void didUpdateWidget(covariant TerminalMonitorStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != widget.entry) {
      _detach?.call();
      _detach = null;
      _syncAttach(Get.find<SettingsController>().terminalMonitorStrip.value);
    }
  }

  void _syncAttach(bool enabled) {
    if (enabled) {
      _detach ??= widget.entry.monitor?.attachStrip();
    } else {
      _detach?.call();
      _detach = null;
    }
  }

  @override
  void dispose() {
    _settingWorker?.dispose();
    _detach?.call();
    _detach = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();
    final monitor = widget.entry.monitor;
    if (monitor == null) return const SizedBox.shrink();
    final t = context.tokens;

    return Obx(() {
      if (!settings.terminalMonitorStrip.value) return const SizedBox.shrink();
      if (widget.entry.state.value != SessionState.ready) {
        return const SizedBox.shrink();
      }
      if (monitor.unsupported.value) return const SizedBox.shrink();
      final data = monitor.telemetry.value;
      if (data == null) return const SizedBox.shrink();

      final bg = Color.alphaBlend(
        widget.surfaceFg.withValues(alpha: 0.045),
        widget.surfaceBg,
      );
      final borderColor = widget.surfaceFg.withValues(alpha: 0.10);
      final dimFg = widget.surfaceFg.withValues(alpha: 0.50);
      final cpuColor = data.cpuPercent >= 85
          ? t.destructive
          : (data.cpuPercent >= 65 ? t.warning : t.sky);
      final memColor = data.mem.usedPercent >= 85
          ? t.destructive
          : (data.mem.usedPercent >= 65 ? t.warning : t.teal);
      final rttColor = data.latencyMs >= 200
          ? t.destructive
          : (data.latencyMs >= 80 ? t.warning : t.teal);

      return Material(
        color: bg,
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(
                top: widget.topBorder
                    ? BorderSide(color: borderColor)
                    : BorderSide.none,
                bottom: widget.topBorder
                    ? BorderSide.none
                    : BorderSide(color: borderColor),
              ),
            ),
            child: Row(
              children: [
                AppStatusDot(
                  color: monitor.error.value != null ? t.warning : t.teal,
                  size: 5.5,
                  glow: monitor.error.value == null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    child: Row(
                      children: [
                        Text(
                          '${data.latencyMs}ms',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: rttColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _StripMetric(
                          label: 'CPU',
                          value: '${data.cpuPercent.round()}%',
                          labelColor: dimFg,
                          valueColor: cpuColor,
                        ),
                        const SizedBox(width: 10),
                        _StripMetric(
                          label: 'MEM',
                          value: '${data.mem.usedPercent.round()}%',
                          labelColor: dimFg,
                          valueColor: memColor,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '↓${formatRateKbps(data.netInKbps, compact: true)} ↑${formatRateKbps(data.netOutKbps, compact: true)}',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: t.magenta,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AppIcon(
                  AppIcons.chevronRight,
                  size: 12,
                  color: dimFg,
                  preserveColor: true,
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _StripMetric extends StatelessWidget {
  const _StripMetric({
    required this.label,
    required this.value,
    required this.labelColor,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color labelColor;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 10,
            color: labelColor,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}
