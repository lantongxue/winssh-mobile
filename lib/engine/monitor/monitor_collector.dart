/// 遥测状态累加器（纯 Dart，对齐桌面端 `winssh-monitor/src/collector.rs`）。
///
/// 职责：
/// - 依据远端单调时钟 `/proc/uptime` 计算网络速率与两次轻量采样的 CPU 差值；
/// - 检测远端重启（`uptime` 回退）并清空过期的累计计数器与历史曲线；
/// - 维护 60 点环形历史（CPU / 内存 / 网络 In&Out / RTT）及按 PID 的后台进程趋势预热；
/// - [ProcessDetailCollector] 负责单进程详情的静态元数据缓存、PID 复用检测与实时 I/O 速率计算。
library;

import 'dart:collection';

import 'monitor_models.dart';

const int monitorHistoryLength = 60;
const double _maxGapSecs = 30.0;
const int _maxTrackedPids = 512;
const int _stalePidTicks = 10;

class _PreviousSnapshot {
  const _PreviousSnapshot({
    required this.uptimeSecs,
    required this.cpu,
    required this.cores,
    required this.net,
  });

  final double uptimeSecs;
  final CpuTimes cpu;
  final List<CpuTimes> cores;
  final NetTotals net;
}

class _ProcessHistorySlot {
  _ProcessHistorySlot(this.lastSeenTick);

  int lastSeenTick;
  final ListQueue<ProcessTrendPoint> points = ListQueue<ProcessTrendPoint>();
}

/// 单条 SSH 会话的整机遥测累加器。
class MonitorCollector {
  _PreviousSnapshot? _previous;
  final ListQueue<double> _cpuHistory = ListQueue<double>();
  final ListQueue<double> _memHistory = ListQueue<double>();
  final ListQueue<double> _netInHistory = ListQueue<double>();
  final ListQueue<double> _netOutHistory = ListQueue<double>();
  final ListQueue<int> _latencyHistory = ListQueue<int>();

  double _lastCpu = 0.0;
  double _lastCpuUser = 0.0;
  double _lastCpuSys = 0.0;
  double _lastCpuIowait = 0.0;
  List<double> _lastCores = const [];
  HostOsInfo _lastOsInfo = const HostOsInfo();

  final Map<int, _ProcessHistorySlot> _processHistory = {};
  int _processPollTick = 0;

  /// 清空全部状态（会话重连时调用）。
  void reset() {
    _previous = null;
    _cpuHistory.clear();
    _memHistory.clear();
    _netInHistory.clear();
    _netOutHistory.clear();
    _latencyHistory.clear();
    _lastCpu = 0.0;
    _lastCpuUser = 0.0;
    _lastCpuSys = 0.0;
    _lastCpuIowait = 0.0;
    _lastCores = const [];
    _lastOsInfo = const HostOsInfo();
    _processHistory.clear();
    _processPollTick = 0;
  }

  /// 获取某 PID 在整机轮询期间积累的预热趋势，供进程详情抽屉即刻渲染曲线。
  List<ProcessTrendPoint> processHistory(int pid) =>
      _processHistory[pid]?.points.toList(growable: false) ?? const [];

  /// 吸收一次原始采集样本，返回最新 [MonitorTelemetry]。
  MonitorTelemetry ingest(
    MonitorProbeSample sample, {
    required int latencyMs,
    DateTime? sampledAt,
  }) {
    // 远端重启检测：uptime 回退则作废所有旧累计值与历史曲线。
    final prev = _previous;
    if (prev != null && sample.uptimeSecs + 1.0 < prev.uptimeSecs) {
      reset();
    }

    if (!sample.osInfo.isEmpty) {
      _lastOsInfo = sample.osInfo;
    }

    if (sample.processes.isNotEmpty) {
      _recordProcessHistory(sample.processes);
    }

    final cpuStats = _computeCpu(sample);
    final perCore = _computePerCore(sample);
    final (netInKbps, netOutKbps) = _computeNetRates(sample);
    final memPct = sample.mem.usedPercent;

    _push(_memHistory, memPct);
    _push(_netInHistory, netInKbps);
    _push(_netOutHistory, netOutKbps);
    _push(_latencyHistory, latencyMs);

    _previous = _PreviousSnapshot(
      uptimeSecs: sample.uptimeSecs,
      cpu: sample.cpuAfter ?? sample.cpu,
      cores: sample.cpuCoresAfter ?? sample.cpuCores,
      net: sample.net,
    );

    return MonitorTelemetry(
      cpuPercent: cpuStats.busy,
      cpuUserPercent: cpuStats.user,
      cpuSysPercent: cpuStats.sys,
      cpuIowaitPercent: cpuStats.iowait,
      cpuPerCore: perCore,
      cpuHistory: _cpuHistory.toList(growable: false),
      memoryHistory: _memHistory.toList(growable: false),
      netInHistory: _netInHistory.toList(growable: false),
      netOutHistory: _netOutHistory.toList(growable: false),
      latencyHistory: _latencyHistory.toList(growable: false),
      mem: sample.mem,
      disks: sample.disks,
      netInKbps: netInKbps,
      netOutKbps: netOutKbps,
      netRxTotalBytes: sample.net.rxBytes,
      netTxTotalBytes: sample.net.txBytes,
      primaryInterface: sample.net.primaryInterface,
      uptimeSecs: sample.uptimeSecs,
      loadAvg: sample.loadAvg,
      latencyMs: latencyMs,
      osInfo: _lastOsInfo,
      processes: sample.processes,
      processTotal: sample.processTotal,
      sampledAt: sampledAt ?? DateTime.now(),
    );
  }

  ({double busy, double user, double sys, double iowait}) _computeCpu(
    MonitorProbeSample sample,
  ) {
    final res = sample.cpuAfter != null
        ? CpuTimes.breakdown(sample.cpu, sample.cpuAfter!)
        : (_previous != null
              ? CpuTimes.breakdown(_previous!.cpu, sample.cpu)
              : null);
    if (res == null) {
      return (
        busy: _lastCpu,
        user: _lastCpuUser,
        sys: _lastCpuSys,
        iowait: _lastCpuIowait,
      );
    }
    double r1(double v) => (v * 10.0).round() / 10.0;
    _lastCpu = r1(res.busy);
    _lastCpuUser = r1(res.user);
    _lastCpuSys = r1(res.sys);
    _lastCpuIowait = r1(res.iowait);
    _push(_cpuHistory, _lastCpu);
    return (
      busy: _lastCpu,
      user: _lastCpuUser,
      sys: _lastCpuSys,
      iowait: _lastCpuIowait,
    );
  }

  List<double> _computePerCore(MonitorProbeSample sample) {
    List<CpuTimes>? before;
    List<CpuTimes>? after;
    if (sample.cpuCoresAfter != null &&
        sample.cpuCoresAfter!.isNotEmpty &&
        sample.cpuCoresAfter!.length == sample.cpuCores.length) {
      before = sample.cpuCores;
      after = sample.cpuCoresAfter;
    } else if (_previous != null &&
        _previous!.cores.isNotEmpty &&
        _previous!.cores.length == sample.cpuCores.length) {
      before = _previous!.cores;
      after = sample.cpuCores;
    }
    if (before == null || after == null) return _lastCores;

    final out = <double>[];
    for (var i = 0; i < before.length; i++) {
      final pct = CpuTimes.busyPercent(before[i], after[i]);
      if (pct == null) return _lastCores;
      out.add((pct * 10.0).round() / 10.0);
    }
    _lastCores = out;
    return out;
  }

  (double, double) _computeNetRates(MonitorProbeSample sample) {
    final prev = _previous;
    if (prev == null) return (0.0, 0.0);
    final elapsed = sample.uptimeSecs - prev.uptimeSecs;
    if (elapsed <= 0.05 || elapsed > _maxGapSecs) return (0.0, 0.0);
    return (
      _rateKbps(prev.net.rxBytes, sample.net.rxBytes, elapsed),
      _rateKbps(prev.net.txBytes, sample.net.txBytes, elapsed),
    );
  }

  void _recordProcessHistory(List<ProcessItem> processes) {
    _processPollTick++;
    for (final p in processes) {
      final slot = _processHistory.putIfAbsent(
        p.pid,
        () => _ProcessHistorySlot(_processPollTick),
      );
      slot.lastSeenTick = _processPollTick;
      _push(
        slot.points,
        ProcessTrendPoint(
          cpuPercent: p.cpu,
          memPercent: p.mem,
          rssKb: p.rssKb,
        ),
      );
    }

    _processHistory.removeWhere(
      (_, slot) => _processPollTick - slot.lastSeenTick > _stalePidTicks,
    );

    if (_processHistory.length > _maxTrackedPids) {
      final entries = _processHistory.entries.toList()
        ..sort((a, b) => a.value.lastSeenTick.compareTo(b.value.lastSeenTick));
      final excess = _processHistory.length - _maxTrackedPids;
      for (var i = 0; i < excess; i++) {
        _processHistory.remove(entries[i].key);
      }
    }
  }
}

/// 单进程详情累加器（维护静态元数据缓存、PID 复用检测、CPU% / I/O 速率与趋势）。
class ProcessDetailCollector {
  ProcessDetailCollector({
    required this.fallbackUser,
    required this.fallbackCommand,
    required double initialCpu,
    List<ProcessTrendPoint> seededTrend = const [],
  }) : _lastCpu = initialCpu {
    final skip = seededTrend.length > monitorHistoryLength
        ? seededTrend.length - monitorHistoryLength
        : 0;
    for (var i = skip; i < seededTrend.length; i++) {
      _trend.addLast(seededTrend[i]);
    }
  }

  final String fallbackUser;
  final String fallbackCommand;
  double _lastCpu;
  int? _startTicks;
  (int cpuTicks, double uptimeSecs)? _previousCpu;
  (int readBytes, int writeBytes, double uptimeSecs)? _previousIo;
  _CachedDetailMeta? _meta;
  final ListQueue<ProcessTrendPoint> _trend = ListQueue<ProcessTrendPoint>();

  bool get needsMetadata => _meta == null;

  /// 返回最新进程详情；若进程已退出返回 null。
  ProcessDetail? ingest(ProcessDetailSample sample) {
    if (!sample.exists || sample.stat == null) return null;
    final stat = sample.stat!;

    if (_startTicks != null && _startTicks != stat.startTicks) {
      _previousCpu = null;
      _previousIo = null;
      _meta = null;
      _trend.clear();
    }
    _startTicks = stat.startTicks;

    if (sample.hasMetadata) {
      _meta = _CachedDetailMeta(
        user: sample.user,
        group: sample.group,
        parentName: sample.parentName,
        exe: sample.exe,
        exeDeleted: sample.exeDeleted,
        args: sample.args ?? const [],
        fdSoftLimit: sample.fdSoftLimit,
        container: sample.container,
        service: sample.service,
        listeningPorts: sample.listeningPorts ?? const [],
      );
    }

    final latest = sample.statAfter ?? stat;
    final cpuPercent = _computeCpu(sample, latest);
    final (ioReadKbps, ioWriteKbps) = _computeIoRates(sample);
    final memPercent = sample.memTotalKb > 0
        ? (sample.rssKb / sample.memTotalKb * 100.0).clamp(0.0, 100.0)
        : 0.0;

    _push(
      _trend,
      ProcessTrendPoint(
        cpuPercent: cpuPercent,
        memPercent: memPercent,
        rssKb: sample.rssKb,
        ioReadKbps: ioReadKbps,
        ioWriteKbps: ioWriteKbps,
      ),
    );

    final hz = sample.clockTicks > 0 ? sample.clockTicks : 100.0;
    final startAfterBoot = latest.startTicks / hz;
    final elapsedSecs = sample.uptimeSecs > 0
        ? (sample.uptimeSecs - startAfterBoot).clamp(0.0, double.infinity)
        : null;
    final totalCpuSecs = latest.cpuTicks / hz;

    final meta = _meta;
    final name = (sample.name != null && sample.name!.isNotEmpty)
        ? sample.name!
        : (latest.comm.isNotEmpty ? latest.comm : '-');
    final user = (sample.user != null && sample.user!.isNotEmpty)
        ? sample.user!
        : ((meta?.user != null && meta!.user!.isNotEmpty)
              ? meta.user!
              : fallbackUser);
    final args = sample.args ?? meta?.args ?? const <String>[];
    final commandLine = args.isNotEmpty
        ? args.join(' ')
        : (fallbackCommand.isNotEmpty ? fallbackCommand : name);

    return ProcessDetail(
      pid: latest.pid,
      ppid: latest.ppid,
      parentName: sample.parentName ?? meta?.parentName,
      name: name,
      state: latest.state,
      user: user,
      group: sample.group ?? meta?.group,
      commandLine: commandLine,
      threads: latest.threads,
      nice: latest.nice,
      priority: latest.priority,
      cpuPercent: cpuPercent,
      memPercent: memPercent,
      rssKb: sample.rssKb,
      vmSizeKb: sample.vmSizeKb,
      vmSwapKb: sample.vmSwapKb,
      totalCpuSecs: totalCpuSecs,
      elapsedSecs: elapsedSecs,
      openFds: sample.openFds,
      fdDenied: sample.fdDenied,
      fdSoftLimit: sample.fdSoftLimit ?? meta?.fdSoftLimit,
      ioReadKbps: ioReadKbps,
      ioWriteKbps: ioWriteKbps,
      ioReadBytes: sample.ioReadBytes,
      ioWriteBytes: sample.ioWriteBytes,
      cwd: sample.cwd,
      exe: sample.hasMetadata
          ? sample.exe
          : (meta?.exe ?? const PathReadResult.unavailable()),
      exeDeleted: sample.hasMetadata
          ? sample.exeDeleted
          : (meta?.exeDeleted ?? false),
      container: sample.container ?? meta?.container,
      service: sample.service ?? meta?.service,
      listeningPorts:
          sample.listeningPorts ?? meta?.listeningPorts ?? const [],
      trend: _trend.toList(growable: false),
    );
  }

  double _computeCpu(ProcessDetailSample sample, ProcStatSnapshot latest) {
    final hz = sample.clockTicks > 0 ? sample.clockTicks : 100.0;
    double? computed;
    if (sample.statAfter != null && sample.windowSecs > 0.02) {
      final dticks = (sample.statAfter!.cpuTicks - sample.stat!.cpuTicks)
          .clamp(0, 1 << 62);
      computed = dticks * 100.0 / (hz * sample.windowSecs);
    } else if (_previousCpu != null) {
      final (prevTicks, prevUptime) = _previousCpu!;
      final elapsed = sample.uptimeSecs - prevUptime;
      if (elapsed > 0.05 && elapsed <= _maxGapSecs) {
        final dticks = (latest.cpuTicks - prevTicks).clamp(0, 1 << 62);
        computed = dticks * 100.0 / (hz * elapsed);
      }
    }
    _previousCpu = (latest.cpuTicks, sample.uptimeSecs);
    if (computed != null) {
      _lastCpu = (computed.clamp(0.0, 10000.0) * 10.0).round() / 10.0;
    }
    return _lastCpu;
  }

  (double?, double?) _computeIoRates(ProcessDetailSample sample) {
    final r = sample.ioReadBytes;
    final w = sample.ioWriteBytes;
    if (r == null || w == null) {
      _previousIo = null;
      return (null, null);
    }
    (double?, double?) rates = (null, null);
    final prev = _previousIo;
    if (prev != null) {
      final (prevR, prevW, prevUptime) = prev;
      final elapsed = sample.uptimeSecs - prevUptime;
      if (elapsed > 0.05 && elapsed <= _maxGapSecs) {
        rates = (
          _rateKbps(prevR, r, elapsed),
          _rateKbps(prevW, w, elapsed),
        );
      }
    }
    _previousIo = (r, w, sample.uptimeSecs);
    return rates;
  }
}

class _CachedDetailMeta {
  const _CachedDetailMeta({
    this.user,
    this.group,
    this.parentName,
    required this.exe,
    required this.exeDeleted,
    required this.args,
    this.fdSoftLimit,
    this.container,
    this.service,
    required this.listeningPorts,
  });

  final String? user;
  final String? group;
  final String? parentName;
  final PathReadResult exe;
  final bool exeDeleted;
  final List<String> args;
  final String? fdSoftLimit;
  final ProcessContainerInfo? container;
  final ProcessServiceInfo? service;
  final List<ProcessPort> listeningPorts;
}

void _push<T>(ListQueue<T> queue, T value) {
  if (queue.length >= monitorHistoryLength) {
    queue.removeFirst();
  }
  queue.addLast(value);
}

double _rateKbps(int before, int after, double elapsedSecs) {
  final delta = after - before;
  if (delta <= 0) return 0.0;
  return delta / 1024.0 / elapsedSecs;
}

/// 速率自适应格式化（KB/s → MB/s → GB/s）。
String formatRateKbps(double kbps, {bool compact = false}) {
  if (kbps < 0 || kbps.isNaN) return compact ? '0K' : '0 KB/s';
  if (kbps < 1024.0) {
    final v = kbps >= 100 ? kbps.toStringAsFixed(0) : kbps.toStringAsFixed(1);
    return compact ? '${v}K' : '$v KB/s';
  }
  final mbps = kbps / 1024.0;
  if (mbps < 1024.0) {
    final v = mbps >= 100 ? mbps.toStringAsFixed(0) : mbps.toStringAsFixed(1);
    return compact ? '${v}M' : '$v MB/s';
  }
  final gbps = mbps / 1024.0;
  final v = gbps.toStringAsFixed(2);
  return compact ? '${v}G' : '$v GB/s';
}

/// 内存/进程 RSS（KiB）自适应格式化。
String formatMemoryKb(int kb) {
  if (kb < 1024) return '$kb K';
  final mb = kb / 1024.0;
  if (mb < 1024.0) return '${mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1)} M';
  final gb = mb / 1024.0;
  return '${gb.toStringAsFixed(1)} G';
}

/// 运行时长格式化（中文 / 英文友好）。
String formatDurationCompact(double secs, {required bool isZh}) {
  final total = secs.isFinite && secs > 0 ? secs.floor() : 0;
  final days = total ~/ 86400;
  final hours = (total % 86400) ~/ 3600;
  final mins = (total % 3600) ~/ 60;
  if (isZh) {
    if (days > 0) return '$days天 $hours时 $mins分';
    if (hours > 0) return '$hours时 $mins分';
    return '$mins分';
  }
  if (days > 0) return '${days}d ${hours}h ${mins}m';
  if (hours > 0) return '${hours}h ${mins}m';
  return '${mins}m';
}
