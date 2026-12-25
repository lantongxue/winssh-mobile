/// 服务器性能监控领域模型（纯 Dart，与桌面端 `winssh-monitor` 同口径）。
///
/// 全部数据均来自远端 Linux `/proc` 内核 ABI 的单次 POSIX sh 采集，
/// 速率与百分比由前后两次采样差值在 [MonitorCollector] 中计算。
library;

/// 一次整机监控采集的范围。
class MonitorProbeOptions {
  const MonitorProbeOptions({required this.topProcesses});

  /// 不采进程列表与 0.3s 窗口（终端迷你性能条轻量模式，每次仅几百字节）。
  const MonitorProbeOptions.light() : topProcesses = 0;

  /// 监控概览页默认档位：采 0.3s 窗口 + 每核 + 前 40 条进程。
  const MonitorProbeOptions.full() : topProcesses = defaultTopProcesses;

  /// 进程管理页：按 CPU 排序回传全量进程，不截断。
  const MonitorProbeOptions.allProcesses() : topProcesses = allProcessesSentinel;

  static const int defaultTopProcesses = 40;
  static const int allProcessesSentinel = -1;

  /// `0` = 不采进程；`> 0` = 截断至前 N 条；`-1` = 全量进程。
  final int topProcesses;

  bool get includeProcesses => topProcesses != 0;
  bool get includeAllProcesses => topProcesses == allProcessesSentinel;
}

/// `/proc/stat` 单行累计 CPU 时间（时钟节拍）。
class CpuTimes {
  const CpuTimes({
    this.total = 0,
    this.idle = 0,
    this.user = 0,
    this.system = 0,
    this.iowait = 0,
  });

  final int total;
  final int idle;
  final int user;
  final int system;
  final int iowait;

  /// 两次采样间的忙碌百分比，分母为 0 或计数器回绕返回 null（不伪造 0）。
  static double? busyPercent(CpuTimes before, CpuTimes after) {
    final dt = after.total - before.total;
    if (dt <= 0) return null;
    final di = (after.idle - before.idle).clamp(0, dt);
    return ((dt - di) / dt * 100.0).clamp(0.0, 100.0);
  }

  /// 两次采样间的 (totalBusy, user, system, iowait) 百分比细分。
  static ({double busy, double user, double sys, double iowait})? breakdown(
    CpuTimes before,
    CpuTimes after,
  ) {
    final dt = after.total - before.total;
    if (dt <= 0) return null;
    final di = (after.idle - before.idle).clamp(0, dt);
    final du = (after.user - before.user).clamp(0, dt);
    final ds = (after.system - before.system).clamp(0, dt);
    final dw = (after.iowait - before.iowait).clamp(0, dt);
    return (
      busy: ((dt - di) / dt * 100.0).clamp(0.0, 100.0),
      user: (du / dt * 100.0).clamp(0.0, 100.0),
      sys: (ds / dt * 100.0).clamp(0.0, 100.0),
      iowait: (dw / dt * 100.0).clamp(0.0, 100.0),
    );
  }
}

/// `/proc/meminfo` 读数（单位 KiB）。
class MemInfo {
  const MemInfo({
    this.totalKb = 0,
    this.freeKb = 0,
    this.availableKb = 0,
    this.buffersKb = 0,
    this.cachedKb = 0,
    this.swapTotalKb = 0,
    this.swapFreeKb = 0,
  });

  final int totalKb;
  final int freeKb;
  final int availableKb;
  final int buffersKb;
  final int cachedKb;
  final int swapTotalKb;
  final int swapFreeKb;

  /// 按 `free` 口径的已用内存（优先使用内核 `MemAvailable`）。
  int get usedKb {
    if (totalKb <= 0) return 0;
    if (availableKb > 0) {
      return (totalKb - availableKb).clamp(0, totalKb);
    }
    return (totalKb - freeKb - buffersKb - cachedKb).clamp(0, totalKb);
  }

  /// 缓冲与页缓存总量（KiB）。
  int get cacheAndBuffersKb => (buffersKb + cachedKb).clamp(0, totalKb);

  double get usedPercent =>
      totalKb <= 0 ? 0.0 : (usedKb / totalKb * 100.0).clamp(0.0, 100.0);

  double get cachePercent => totalKb <= 0
      ? 0.0
      : (cacheAndBuffersKb / totalKb * 100.0).clamp(0.0, 100.0);

  int get swapUsedKb => swapTotalKb <= 0
      ? 0
      : (swapTotalKb - swapFreeKb).clamp(0, swapTotalKb);

  double get swapPercent => swapTotalKb <= 0
      ? 0.0
      : (swapUsedKb / swapTotalKb * 100.0).clamp(0.0, 100.0);

  double get usedGb => usedKb / (1024.0 * 1024.0);
  double get totalGb => totalKb / (1024.0 * 1024.0);
  double get cacheGb => cacheAndBuffersKb / (1024.0 * 1024.0);
  double get swapUsedGb => swapUsedKb / (1024.0 * 1024.0);
  double get swapTotalGb => swapTotalKb / (1024.0 * 1024.0);
}

/// 网卡累计收发字节数（已过滤回环/虚拟桥接网卡）。
class NetTotals {
  const NetTotals({
    this.rxBytes = 0,
    this.txBytes = 0,
    this.primaryInterface = '',
  });

  final int rxBytes;
  final int txBytes;
  final String primaryInterface;
}

/// 单个磁盘挂载点用量（单位 KiB）。
class DiskMount {
  const DiskMount({
    required this.filesystem,
    required this.mountPoint,
    required this.usedKb,
    required this.totalKb,
    required this.availKb,
  });

  final String filesystem;
  final String mountPoint;
  final int usedKb;
  final int totalKb;
  final int availKb;

  double get usedPercent =>
      totalKb <= 0 ? 0.0 : (usedKb / totalKb * 100.0).clamp(0.0, 100.0);

  double get usedGb => usedKb / (1024.0 * 1024.0);
  double get totalGb => totalKb / (1024.0 * 1024.0);
  double get availGb => availKb / (1024.0 * 1024.0);
}

/// 主机系统摘要（发行版 / 内核 / 架构）。
class HostOsInfo {
  const HostOsInfo({this.prettyName = '', this.kernel = '', this.arch = ''});

  final String prettyName;
  final String kernel;
  final String arch;

  bool get isEmpty => prettyName.isEmpty && kernel.isEmpty && arch.isEmpty;

  String get compactLabel {
    final parts = <String>[];
    if (prettyName.isNotEmpty) {
      parts.add(prettyName);
    } else if (kernel.isNotEmpty) {
      parts.add(kernel);
    }
    if (arch.isNotEmpty && parts.isEmpty) {
      parts.add(arch);
    }
    return parts.join(' · ');
  }
}

/// 单条进程摘要。
class ProcessItem {
  const ProcessItem({
    required this.pid,
    required this.user,
    required this.cpu,
    required this.mem,
    required this.rssKb,
    required this.command,
    required this.name,
    required this.state,
  });

  final int pid;
  final String user;
  final double cpu;
  final double mem;
  final int rssKb;
  final String command;
  final String name;
  final String state;
}

/// 进程趋势历史采样点（用于进程详情预热与实时刷新）。
class ProcessTrendPoint {
  const ProcessTrendPoint({
    required this.cpuPercent,
    required this.memPercent,
    required this.rssKb,
    this.ioReadKbps,
    this.ioWriteKbps,
  });

  final double cpuPercent;
  final double memPercent;
  final int rssKb;
  final double? ioReadKbps;
  final double? ioWriteKbps;
}

/// 一次整机采集解析出的原始样本。
class MonitorProbeSample {
  const MonitorProbeSample({
    this.clockTicks = 100.0,
    this.uptimeSecs = 0.0,
    this.windowSecs = 0.0,
    this.loadAvg = const [0.0, 0.0, 0.0],
    this.cpu = const CpuTimes(),
    this.cpuAfter,
    this.cpuCores = const [],
    this.cpuCoresAfter,
    this.mem = const MemInfo(),
    this.net = const NetTotals(),
    this.disks = const [],
    this.osInfo = const HostOsInfo(),
    this.processes = const [],
    this.processTotal,
  });

  final double clockTicks;
  final double uptimeSecs;
  final double windowSecs;
  final List<double> loadAvg;
  final CpuTimes cpu;
  final CpuTimes? cpuAfter;
  final List<CpuTimes> cpuCores;
  final List<CpuTimes>? cpuCoresAfter;
  final MemInfo mem;
  final NetTotals net;
  final List<DiskMount> disks;
  final HostOsInfo osInfo;
  final List<ProcessItem> processes;
  final int? processTotal;
}

/// 面向 UI 展示的整机实时遥测快照。
class MonitorTelemetry {
  const MonitorTelemetry({
    required this.cpuPercent,
    required this.cpuUserPercent,
    required this.cpuSysPercent,
    required this.cpuIowaitPercent,
    required this.cpuPerCore,
    required this.cpuHistory,
    required this.memoryHistory,
    required this.netInHistory,
    required this.netOutHistory,
    required this.latencyHistory,
    required this.mem,
    required this.disks,
    required this.netInKbps,
    required this.netOutKbps,
    required this.netRxTotalBytes,
    required this.netTxTotalBytes,
    required this.primaryInterface,
    required this.uptimeSecs,
    required this.loadAvg,
    required this.latencyMs,
    required this.osInfo,
    required this.processes,
    required this.processTotal,
    required this.sampledAt,
  });

  final double cpuPercent;
  final double cpuUserPercent;
  final double cpuSysPercent;
  final double cpuIowaitPercent;
  final List<double> cpuPerCore;
  final List<double> cpuHistory;
  final List<double> memoryHistory;
  final List<double> netInHistory;
  final List<double> netOutHistory;
  final List<int> latencyHistory;
  final MemInfo mem;
  final List<DiskMount> disks;
  final double netInKbps;
  final double netOutKbps;
  final int netRxTotalBytes;
  final int netTxTotalBytes;
  final String primaryInterface;
  final double uptimeSecs;
  final List<double> loadAvg;
  final int latencyMs;
  final HostOsInfo osInfo;
  final List<ProcessItem> processes;
  final int? processTotal;
  final DateTime sampledAt;

  DiskMount? get rootDisk {
    if (disks.isEmpty) return null;
    for (final d in disks) {
      if (d.mountPoint == '/') return d;
    }
    return disks.first;
  }

  /// RTT 历史窗口统计 (min, avg, max)。
  ({int min, int avg, int max}) get latencySummary {
    if (latencyHistory.isEmpty) {
      return (min: latencyMs, avg: latencyMs, max: latencyMs);
    }
    var minV = latencyHistory.first;
    var maxV = latencyHistory.first;
    var sum = 0;
    for (final v in latencyHistory) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
      sum += v;
    }
    return (min: minV, avg: (sum / latencyHistory.length).round(), max: maxV);
  }
}

/// 进程详情读取符号链接的状态。
enum PathAccessStatus { available, permissionDenied, unavailable }

class PathReadResult {
  const PathReadResult.available(this.path)
    : status = PathAccessStatus.available;
  const PathReadResult.permissionDenied()
    : status = PathAccessStatus.permissionDenied,
      path = null;
  const PathReadResult.unavailable()
    : status = PathAccessStatus.unavailable,
      path = null;

  final PathAccessStatus status;
  final String? path;

  bool get isAvailable =>
      status == PathAccessStatus.available && path != null && path!.isNotEmpty;
}

/// 进程监听端口。
class ProcessPort {
  const ProcessPort({required this.protocol, required this.localAddress});

  final String protocol;
  final String localAddress;
}

/// 进程容器归属信息。
class ProcessContainerInfo {
  const ProcessContainerInfo({
    required this.runtime,
    required this.id,
    required this.shortId,
    this.name,
    this.image,
  });

  final String runtime;
  final String id;
  final String shortId;
  final String? name;
  final String? image;

  String get displayLabel {
    if (name != null && name!.isNotEmpty) return '$runtime · $name';
    return '$runtime · $shortId';
  }
}

/// 进程 systemd 服务信息。
class ProcessServiceInfo {
  const ProcessServiceInfo({
    required this.unit,
    this.activeState,
    this.subState,
    this.fragmentPath,
  });

  final String unit;
  final String? activeState;
  final String? subState;
  final String? fragmentPath;

  String get displayLabel =>
      activeState != null && activeState!.isNotEmpty
          ? '$unit · $activeState'
          : unit;
}

/// 单次 `/proc/<pid>/stat` 解析快照。
class ProcStatSnapshot {
  const ProcStatSnapshot({
    required this.pid,
    required this.comm,
    required this.state,
    required this.ppid,
    required this.utime,
    required this.stime,
    required this.priority,
    required this.nice,
    required this.threads,
    required this.startTicks,
    required this.rssPages,
  });

  final int pid;
  final String comm;
  final String state;
  final int ppid;
  final int utime;
  final int stime;
  final int priority;
  final int nice;
  final int threads;
  final int startTicks;
  final int rssPages;

  int get cpuTicks => utime + stime;
}

/// 单进程原始采样结果。
class ProcessDetailSample {
  const ProcessDetailSample({
    required this.exists,
    this.clockTicks = 100.0,
    this.pageKb = 4,
    this.uptimeSecs = 0.0,
    this.windowSecs = 0.0,
    this.memTotalKb = 0,
    this.stat,
    this.statAfter,
    this.name,
    this.user,
    this.group,
    this.parentName,
    this.rssKb = 0,
    this.vmSizeKb = 0,
    this.vmSwapKb = 0,
    this.ioReadBytes,
    this.ioWriteBytes,
    this.openFds,
    this.fdDenied = false,
    this.fdSoftLimit,
    this.cwd = const PathReadResult.unavailable(),
    this.exe = const PathReadResult.unavailable(),
    this.exeDeleted = false,
    this.args,
    this.container,
    this.service,
    this.listeningPorts,
    this.hasMetadata = false,
  });

  const ProcessDetailSample.missing()
    : exists = false,
      clockTicks = 100.0,
      pageKb = 4,
      uptimeSecs = 0.0,
      windowSecs = 0.0,
      memTotalKb = 0,
      stat = null,
      statAfter = null,
      name = null,
      user = null,
      group = null,
      parentName = null,
      rssKb = 0,
      vmSizeKb = 0,
      vmSwapKb = 0,
      ioReadBytes = null,
      ioWriteBytes = null,
      openFds = null,
      fdDenied = false,
      fdSoftLimit = null,
      cwd = const PathReadResult.unavailable(),
      exe = const PathReadResult.unavailable(),
      exeDeleted = false,
      args = null,
      container = null,
      service = null,
      listeningPorts = null,
      hasMetadata = false;

  final bool exists;
  final double clockTicks;
  final int pageKb;
  final double uptimeSecs;
  final double windowSecs;
  final int memTotalKb;
  final ProcStatSnapshot? stat;
  final ProcStatSnapshot? statAfter;
  final String? name;
  final String? user;
  final String? group;
  final String? parentName;
  final int rssKb;
  final int vmSizeKb;
  final int vmSwapKb;
  final int? ioReadBytes;
  final int? ioWriteBytes;
  final int? openFds;
  final bool fdDenied;
  final String? fdSoftLimit;
  final PathReadResult cwd;
  final PathReadResult exe;
  final bool exeDeleted;
  final List<String>? args;
  final ProcessContainerInfo? container;
  final ProcessServiceInfo? service;
  final List<ProcessPort>? listeningPorts;
  final bool hasMetadata;
}

/// 面向进程详情抽屉的实时快照。
class ProcessDetail {
  const ProcessDetail({
    required this.pid,
    required this.ppid,
    required this.name,
    required this.state,
    required this.user,
    required this.commandLine,
    required this.threads,
    required this.nice,
    required this.priority,
    required this.cpuPercent,
    required this.memPercent,
    required this.rssKb,
    required this.vmSizeKb,
    required this.vmSwapKb,
    required this.totalCpuSecs,
    required this.cwd,
    required this.exe,
    required this.exeDeleted,
    required this.listeningPorts,
    required this.trend,
    this.parentName,
    this.group,
    this.elapsedSecs,
    this.openFds,
    this.fdDenied = false,
    this.fdSoftLimit,
    this.ioReadKbps,
    this.ioWriteKbps,
    this.ioReadBytes,
    this.ioWriteBytes,
    this.container,
    this.service,
  });

  final int pid;
  final int ppid;
  final String? parentName;
  final String name;
  final String state;
  final String user;
  final String? group;
  final String commandLine;
  final int threads;
  final int nice;
  final int priority;
  final double cpuPercent;
  final double memPercent;
  final int rssKb;
  final int vmSizeKb;
  final int vmSwapKb;
  final double totalCpuSecs;
  final double? elapsedSecs;
  final int? openFds;
  final bool fdDenied;
  final String? fdSoftLimit;
  final double? ioReadKbps;
  final double? ioWriteKbps;
  final int? ioReadBytes;
  final int? ioWriteBytes;
  final PathReadResult cwd;
  final PathReadResult exe;
  final bool exeDeleted;
  final ProcessContainerInfo? container;
  final ProcessServiceInfo? service;
  final List<ProcessPort> listeningPorts;
  final List<ProcessTrendPoint> trend;
}

/// 采集解析错误分类。
enum MonitorProbeErrorKind { incomplete, unsupportedOs }

class MonitorProbeException implements Exception {
  const MonitorProbeException(this.kind, this.message);

  final MonitorProbeErrorKind kind;
  final String message;

  @override
  String toString() => 'MonitorProbeException($kind: $message)';
}
