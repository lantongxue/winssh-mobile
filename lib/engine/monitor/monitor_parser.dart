/// 采集输出解析器（纯函数，无 I/O，可逐段单测）。
///
/// 覆盖 Ubuntu / Debian / Alpine BusyBox / Rocky / WSL 等不同发行版的
/// `/proc/stat`、`/proc/meminfo`、`/proc/net/dev`、`df -kP`、`ps` 与 `/proc/<pid>` 输出差异。
library;

import 'monitor_models.dart';
import 'monitor_probe.dart';

/// 解析一次整机采集 stdout。
///
/// 缺少 `##end` 说明脚本中断；缺少 `/proc/meminfo`（`totalKb == 0`）说明对端非 Linux
/// 或 `ForceCommand` 拦截了 `exec`，抛出对应 [MonitorProbeException]。
MonitorProbeSample parseMonitorProbe(String stdout) {
  var clockTicks = 100.0;
  var uptimeSecs = 0.0;
  var windowSecs = 0.0;
  var loadAvg = const <double>[0.0, 0.0, 0.0];
  var cpu = const CpuTimes();
  CpuTimes? cpuAfter;
  var cpuCores = const <CpuTimes>[];
  List<CpuTimes>? cpuCoresAfter;
  var mem = const MemInfo();
  var net = const NetTotals();
  var disks = const <DiskMount>[];
  var osInfo = const HostOsInfo();
  var rawProcs = const <_RawProc>[];
  var psExtras = const <int, ({String user, String args})>{};
  int? processTotal;
  var finished = false;

  for (final (name, body) in splitMonitorSections(stdout)) {
    switch (name) {
      case 'hz':
        final parts = _words(body);
        if (parts.isNotEmpty) {
          final hz = double.tryParse(parts.first);
          if (hz != null && hz > 0) clockTicks = hz;
        }
      case 'window':
        final nums = _words(body)
            .map(double.tryParse)
            .whereType<double>()
            .toList(growable: false);
        if (nums.length >= 2) {
          final dt = nums[1] - nums[0];
          windowSecs = dt > 0 ? dt : 0.0;
        }
      case 'uptime':
        final parts = _words(body);
        if (parts.isNotEmpty) {
          uptimeSecs = double.tryParse(parts.first) ?? 0.0;
        }
      case 'load':
        loadAvg = _parseLoadAvg(body);
      case 'os':
        osInfo = _parseOsInfo(body);
      case 'cpu':
        final (before, after) = _splitWindow(body);
        cpu = _parseCpuTotal(before) ?? const CpuTimes();
        cpuCores = _parseCpuCores(before);
        cpuAfter = _parseCpuTotal(after);
        final coresAfter = _parseCpuCores(after);
        cpuCoresAfter = coresAfter.isNotEmpty ? coresAfter : null;
      case 'mem':
        mem = _parseMemInfo(body);
      case 'net':
        net = _parseNetDev(body);
      case 'disk':
        disks = _parseDisks(body);
      case 'proc':
        rawProcs = _parseProc(body);
      case 'ps':
        psExtras = _parsePs(body);
      case 'proccount':
        processTotal = int.tryParse(body.trim());
      case monitorSectionEnd:
        finished = true;
    }
  }

  if (!finished) {
    throw const MonitorProbeException(
      MonitorProbeErrorKind.incomplete,
      'monitor probe incomplete',
    );
  }
  if (mem.totalKb <= 0) {
    throw const MonitorProbeException(
      MonitorProbeErrorKind.unsupportedOs,
      'missing /proc/meminfo',
    );
  }

  final processes = _mergeProcesses(rawProcs, psExtras, mem.totalKb);
  return MonitorProbeSample(
    clockTicks: clockTicks,
    uptimeSecs: uptimeSecs,
    windowSecs: windowSecs,
    loadAvg: loadAvg,
    cpu: cpu,
    cpuAfter: cpuAfter,
    cpuCores: cpuCores,
    cpuCoresAfter: cpuCoresAfter,
    mem: mem,
    net: net,
    disks: disks,
    osInfo: osInfo,
    processes: processes,
    processTotal: processTotal,
  );
}

/// 解析一次单进程详情采集 stdout。
ProcessDetailSample parseProcessDetailProbe(String stdout) {
  var finished = false;
  var missing = false;
  var clockTicks = 100.0;
  var pageKb = 4;
  var uptimeSecs = 0.0;
  var windowSecs = 0.0;
  var memTotalKb = 0;
  ProcStatSnapshot? stat;
  ProcStatSnapshot? statAfter;
  String? name;
  String? user;
  String? group;
  String? parentName;
  var rssKb = 0;
  var vmSizeKb = 0;
  var vmSwapKb = 0;
  int? ioReadBytes;
  int? ioWriteBytes;
  int? openFds;
  var fdDenied = false;
  String? fdSoftLimit;
  var cwd = const PathReadResult.unavailable();
  var exe = const PathReadResult.unavailable();
  var exeDeleted = false;
  List<String>? args;
  ProcessContainerInfo? container;
  ProcessServiceInfo? service;
  List<ProcessPort>? listeningPorts;
  var hasMetadata = false;

  for (final (section, body) in splitMonitorSections(stdout)) {
    switch (section) {
      case 'missing':
        missing = true;
      case 'hz':
        final parts = _words(body);
        if (parts.isNotEmpty) {
          final hz = double.tryParse(parts[0]);
          if (hz != null && hz > 0) clockTicks = hz;
        }
        if (parts.length >= 2) {
          final pg = int.tryParse(parts[1]);
          if (pg != null && pg > 0) pageKb = pg;
        }
      case 'window':
        final nums = _words(body)
            .map(double.tryParse)
            .whereType<double>()
            .toList(growable: false);
        if (nums.length >= 2) {
          final dt = nums[1] - nums[0];
          windowSecs = dt > 0 ? dt : 0.0;
        }
      case 'uptime':
        final parts = _words(body);
        if (parts.isNotEmpty) {
          uptimeSecs = double.tryParse(parts.first) ?? 0.0;
        }
      case 'memtotal':
        memTotalKb = int.tryParse(body.trim()) ?? 0;
      case 'stat':
        final (before, after) = _splitWindow(body);
        stat = _parseProcStatLine(before);
        statAfter = _parseProcStatLine(after);
      case 'status':
        for (final line in _lines(body)) {
          final idx = line.indexOf(':');
          if (idx <= 0) continue;
          final key = line.substring(0, idx).trim();
          final val = line.substring(idx + 1).trim();
          switch (key) {
            case 'Name':
              if (val.isNotEmpty) name = val;
            case 'VmSize':
              vmSizeKb = _firstInt(val) ?? vmSizeKb;
            case 'VmRSS':
              rssKb = _firstInt(val) ?? rssKb;
            case 'VmSwap':
              vmSwapKb = _firstInt(val) ?? vmSwapKb;
          }
        }
      case 'io':
        for (final line in _lines(body)) {
          final idx = line.indexOf(':');
          if (idx <= 0) continue;
          final key = line.substring(0, idx).trim();
          final val = int.tryParse(line.substring(idx + 1).trim());
          if (val == null) continue;
          if (key == 'read_bytes') ioReadBytes = val;
          if (key == 'write_bytes') ioWriteBytes = val;
        }
      case 'fd':
        final trimmed = body.trim();
        if (trimmed == 'denied') {
          fdDenied = true;
        } else if (trimmed.isNotEmpty) {
          openFds = int.tryParse(trimmed);
        }
      case 'cwd':
        cwd = _parsePathRead(body);
      case 'meta':
        hasMetadata = body.trim() == '1';
      case 'exe':
        final raw = _parsePathRead(body);
        if (raw.isAvailable && raw.path!.endsWith(' (deleted)')) {
          exeDeleted = true;
          exe = PathReadResult.available(
            raw.path!.substring(0, raw.path!.length - ' (deleted)'.length),
          );
        } else {
          exe = raw;
        }
      case 'cmdline':
        final items = _lines(body)
            .where((l) => l.isNotEmpty)
            .toList(growable: false);
        if (items.isNotEmpty) args = items;
      case 'limits':
        final trimmed = body.trim();
        if (trimmed.isNotEmpty) fdSoftLimit = trimmed;
      case 'user':
        final parts = _words(body);
        if (parts.isNotEmpty) user = parts[0];
        if (parts.length >= 2) group = parts[1];
      case 'parent':
        final trimmed = body.trim();
        if (trimmed.isNotEmpty) parentName = trimmed;
      case 'cgroup':
        final parsed = _parseCgroup(body);
        container = parsed.container;
        service = parsed.service;
      case 'ports':
        listeningPorts = _parsePorts(body);
      case monitorSectionEnd:
        finished = true;
    }
  }

  if (!finished) {
    throw const MonitorProbeException(
      MonitorProbeErrorKind.incomplete,
      'process detail probe incomplete',
    );
  }
  if (missing || stat == null) {
    return const ProcessDetailSample.missing();
  }
  if (rssKb == 0 && stat.rssPages > 0) {
    rssKb = stat.rssPages * pageKb;
  }
  return ProcessDetailSample(
    exists: true,
    clockTicks: clockTicks,
    pageKb: pageKb,
    uptimeSecs: uptimeSecs,
    windowSecs: windowSecs,
    memTotalKb: memTotalKb,
    stat: stat,
    statAfter: statAfter,
    name: name,
    user: user,
    group: group,
    parentName: parentName,
    rssKb: rssKb,
    vmSizeKb: vmSizeKb,
    vmSwapKb: vmSwapKb,
    ioReadBytes: ioReadBytes,
    ioWriteBytes: ioWriteBytes,
    openFds: openFds,
    fdDenied: fdDenied,
    fdSoftLimit: fdSoftLimit,
    cwd: cwd,
    exe: exe,
    exeDeleted: exeDeleted,
    args: args,
    container: container,
    service: service,
    listeningPorts: listeningPorts,
    hasMetadata: hasMetadata,
  );
}

/// 按 `##section` 切分采集输出。
List<(String, String)> splitMonitorSections(String stdout) {
  final result = <(String, String)>[];
  final lines = stdout.replaceAll('\r\n', '\n').split('\n');
  String? currentName;
  final currentBody = StringBuffer();

  for (final line in lines) {
    if (line.startsWith(monitorSectionPrefix)) {
      if (currentName != null) {
        final text = currentBody.toString();
        result.add((
          currentName,
          text.endsWith('\n') ? text.substring(0, text.length - 1) : text,
        ));
      }
      currentName = line.substring(monitorSectionPrefix.length).trim();
      currentBody.clear();
    } else if (currentName != null) {
      currentBody
        ..write(line)
        ..write('\n');
    }
  }
  if (currentName != null) {
    final text = currentBody.toString();
    result.add((
      currentName,
      text.endsWith('\n') ? text.substring(0, text.length - 1) : text,
    ));
  }
  return result;
}

(String, String) _splitWindow(String body) {
  final marker = '\n$monitorSectionSplit\n';
  final idx = body.indexOf(marker);
  if (idx >= 0) {
    return (body.substring(0, idx), body.substring(idx + marker.length));
  }
  final lines = _lines(body);
  final splitLine = lines.indexWhere((l) => l.trim() == monitorSectionSplit);
  if (splitLine >= 0) {
    return (
      lines.sublist(0, splitLine).join('\n'),
      lines.sublist(splitLine + 1).join('\n'),
    );
  }
  return (body, '');
}

List<String> _lines(String text) =>
    text.replaceAll('\r\n', '\n').split('\n');

List<String> _words(String text) => text
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList(growable: false);

int? _firstInt(String text) {
  final w = _words(text);
  return w.isEmpty ? null : int.tryParse(w.first);
}

List<double> _parseLoadAvg(String body) {
  final out = <double>[0.0, 0.0, 0.0];
  final words = _words(body);
  for (var i = 0; i < 3 && i < words.length; i++) {
    out[i] = double.tryParse(words[i]) ?? 0.0;
  }
  return out;
}

HostOsInfo _parseOsInfo(String body) {
  final lines = _lines(body)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList(growable: false);
  final kernel = lines.isNotEmpty ? lines[0] : '';
  final arch = lines.length >= 2 ? lines[1] : '';
  final pretty = lines.length >= 3 ? lines[2] : '';
  return HostOsInfo(prettyName: pretty, kernel: kernel, arch: arch);
}

CpuTimes? _cpuTimesFromValues(List<int> values) {
  if (values.length < 4) return null;
  var total = 0;
  for (final v in values) {
    total += v;
  }
  final user = values[0] + values[1]; // user + nice
  final system = values[2] +
      (values.length > 5 ? values[5] : 0) +
      (values.length > 6 ? values[6] : 0); // system + irq + softirq
  final iowait = values.length > 4 ? values[4] : 0;
  final idle = values[3] + iowait;
  return CpuTimes(
    total: total,
    idle: idle,
    user: user,
    system: system,
    iowait: iowait,
  );
}

CpuTimes? _parseCpuTotal(String body) {
  for (final raw in _lines(body)) {
    final line = raw.trim();
    if (!line.startsWith('cpu ')) continue;
    final values = _words(line)
        .skip(1)
        .map(int.tryParse)
        .whereType<int>()
        .toList(growable: false);
    return _cpuTimesFromValues(values);
  }
  return null;
}

List<CpuTimes> _parseCpuCores(String body) {
  final cores = <CpuTimes>[];
  for (final raw in _lines(body)) {
    final line = raw.trim();
    if (!line.startsWith('cpu') || line.length < 4) continue;
    final ch = line.codeUnitAt(3);
    if (ch < 48 || ch > 57) continue; // cpu0..cpuN
    final values = _words(line)
        .skip(1)
        .map(int.tryParse)
        .whereType<int>()
        .toList(growable: false);
    final parsed = _cpuTimesFromValues(values);
    if (parsed != null) cores.add(parsed);
  }
  return cores;
}

MemInfo _parseMemInfo(String body) {
  var totalKb = 0;
  var freeKb = 0;
  var availableKb = 0;
  var buffersKb = 0;
  var cachedKb = 0;
  var swapTotalKb = 0;
  var swapFreeKb = 0;

  for (final line in _lines(body)) {
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim();
    final value = _firstInt(line.substring(idx + 1));
    if (value == null) continue;
    switch (key) {
      case 'MemTotal':
        totalKb = value;
      case 'MemFree':
        freeKb = value;
      case 'MemAvailable':
        availableKb = value;
      case 'Buffers':
        buffersKb = value;
      case 'Cached':
        cachedKb = value;
      case 'SwapTotal':
        swapTotalKb = value;
      case 'SwapFree':
        swapFreeKb = value;
    }
  }

  return MemInfo(
    totalKb: totalKb,
    freeKb: freeKb,
    availableKb: availableKb,
    buffersKb: buffersKb,
    cachedKb: cachedKb,
    swapTotalKb: swapTotalKb,
    swapFreeKb: swapFreeKb,
  );
}

const List<String> _skipNetPrefixes = [
  'lo',
  'veth',
  'br-',
  'docker',
  'virbr',
  'dummy',
  'bond',
];

NetTotals _parseNetDev(String body) {
  var rxTotal = 0;
  var txTotal = 0;
  var primaryIface = '';
  var maxTraffic = -1;

  for (final line in _lines(body)) {
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final name = line.substring(0, idx).trim();
    if (name.isEmpty || _skipNetPrefixes.any(name.startsWith)) continue;
    final values = _words(line.substring(idx + 1))
        .map(int.tryParse)
        .whereType<int>()
        .toList(growable: false);
    if (values.length < 9) continue;
    final rx = values[0];
    final tx = values[8];
    rxTotal += rx;
    txTotal += tx;
    final sum = rx + tx;
    if (sum > maxTraffic) {
      maxTraffic = sum;
      primaryIface = name;
    }
  }

  return NetTotals(
    rxBytes: rxTotal,
    txBytes: txTotal,
    primaryInterface: primaryIface,
  );
}

const Set<String> _pseudoFsTypes = {
  'tmpfs',
  'devtmpfs',
  'udev',
  'overlay',
  'squashfs',
  'none',
  'efivarfs',
  'proc',
  'sysfs',
  'cgroup',
  'cgroup2',
  'shm',
};

/// 解析 `df -kP` 多挂载点，优先 `/` 并保留真实存储挂载点（按设备去重，最多 6 个）。
List<DiskMount> _parseDisks(String body) {
  final mounts = <DiskMount>[];
  final seenDevices = <String>{};
  final seenMounts = <String>{};

  for (final raw in _lines(body)) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('Filesystem')) continue;
    final fields = _words(line);
    if (fields.length < 6) continue;
    final fs = fields[0];
    final totalKb = int.tryParse(fields[1]);
    final usedKb = int.tryParse(fields[2]);
    final availKb = int.tryParse(fields[3]);
    final mountPoint = fields.sublist(5).join(' ');
    if (totalKb == null || usedKb == null || availKb == null || totalKb <= 0) {
      continue;
    }
    if (mountPoint != '/') {
      if (_pseudoFsTypes.contains(fs.toLowerCase())) continue;
      if (fs.startsWith('/dev/loop')) continue;
      if (mountPoint.startsWith('/snap/') ||
          mountPoint.startsWith('/run/') ||
          mountPoint.startsWith('/sys/') ||
          mountPoint.startsWith('/proc/') ||
          mountPoint.startsWith('/dev/') ||
          mountPoint == '/boot/efi') {
        continue;
      }
      if (!fs.startsWith('/') && !fs.contains(':')) continue;
    }
    if (seenMounts.contains(mountPoint)) continue;
    if (mountPoint != '/' && seenDevices.contains(fs)) continue;
    seenMounts.add(mountPoint);
    seenDevices.add(fs);
    mounts.add(
      DiskMount(
        filesystem: fs,
        mountPoint: mountPoint,
        usedKb: usedKb,
        totalKb: totalKb,
        availKb: availKb,
      ),
    );
  }

  mounts.sort((a, b) {
    if (a.mountPoint == '/') return -1;
    if (b.mountPoint == '/') return 1;
    return b.totalKb.compareTo(a.totalKb);
  });
  return mounts.length > 6 ? mounts.sublist(0, 6) : mounts;
}

class _RawProc {
  const _RawProc({
    required this.pid,
    required this.cpu,
    required this.state,
    required this.rssKb,
    required this.comm,
  });

  final int pid;
  final double cpu;
  final String state;
  final int rssKb;
  final String comm;
}

List<_RawProc> _parseProc(String body) {
  final out = <_RawProc>[];
  for (final line in _lines(body)) {
    if (line.trim().isEmpty) continue;
    final fields = line.split('\t');
    if (fields.length < 2) continue;
    final pid = int.tryParse(fields[0].trim());
    if (pid == null) continue;
    final cpu = double.tryParse(fields[1].trim()) ?? 0.0;
    final state = fields.length > 2 && fields[2].trim().isNotEmpty
        ? fields[2].trim()
        : '?';
    final rssKb = fields.length > 3 ? (int.tryParse(fields[3].trim()) ?? 0) : 0;
    final comm = fields.length > 4 ? fields.sublist(4).join('\t').trim() : '';
    out.add(
      _RawProc(pid: pid, cpu: cpu, state: state, rssKb: rssKb, comm: comm),
    );
  }
  return out;
}

Map<int, ({String user, String args})> _parsePs(String body) {
  final map = <int, ({String user, String args})>{};
  for (final raw in _lines(body)) {
    final line = raw.trimLeft();
    if (line.isEmpty) continue;
    final sp1 = line.indexOf(' ');
    if (sp1 <= 0) continue;
    final pid = int.tryParse(line.substring(0, sp1));
    if (pid == null) continue;
    final rest = line.substring(sp1 + 1).trimLeft();
    final sp2 = rest.indexOf(' ');
    if (sp2 <= 0) {
      map[pid] = (user: rest.trim(), args: '');
    } else {
      map[pid] = (
        user: rest.substring(0, sp2).trim(),
        args: rest.substring(sp2 + 1).trim(),
      );
    }
  }
  return map;
}

List<ProcessItem> _mergeProcesses(
  List<_RawProc> raw,
  Map<int, ({String user, String args})> extras,
  int memTotalKb,
) {
  return raw.map((p) {
    final extra = extras[p.pid];
    final mem = memTotalKb > 0
        ? (p.rssKb / memTotalKb * 100.0).clamp(0.0, 100.0)
        : 0.0;
    final command = (extra != null && extra.args.isNotEmpty)
        ? extra.args
        : p.comm;
    final name = p.comm.isNotEmpty ? p.comm : _shortCommandName(command);
    return ProcessItem(
      pid: p.pid,
      user: (extra != null && extra.user.isNotEmpty) ? extra.user : '-',
      cpu: p.cpu,
      mem: mem,
      rssKb: p.rssKb,
      command: command,
      name: name,
      state: p.state,
    );
  }).toList(growable: false);
}

String _shortCommandName(String command) {
  final first = _words(command).firstOrNull ?? '-';
  final slash = first.lastIndexOf('/');
  return slash >= 0 && slash < first.length - 1
      ? first.substring(slash + 1)
      : first;
}

ProcStatSnapshot? _parseProcStatLine(String body) {
  final line = body.trim();
  if (line.isEmpty) return null;
  final open = line.indexOf('(');
  final close = line.lastIndexOf(')');
  if (open <= 0 || close <= open) return null;
  final pid = int.tryParse(line.substring(0, open).trim());
  if (pid == null) return null;
  final comm = line.substring(open + 1, close);
  final fields = _words(line.substring(close + 1));
  if (fields.length < 22) return null;
  return ProcStatSnapshot(
    pid: pid,
    comm: comm,
    state: fields[0].isEmpty ? '?' : fields[0][0],
    ppid: int.tryParse(fields[1]) ?? 0,
    utime: int.tryParse(fields[11]) ?? 0,
    stime: int.tryParse(fields[12]) ?? 0,
    priority: int.tryParse(fields[15]) ?? 0,
    nice: int.tryParse(fields[16]) ?? 0,
    threads: int.tryParse(fields[17]) ?? 1,
    startTicks: int.tryParse(fields[19]) ?? 0,
    rssPages: int.tryParse(fields[21]) ?? 0,
  );
}

PathReadResult _parsePathRead(String body) {
  final line = body.trim();
  if (line.isEmpty) return const PathReadResult.unavailable();
  if (line == 'denied') return const PathReadResult.permissionDenied();
  if (line.startsWith('ok:')) {
    final p = line.substring(3).trim();
    return p.isEmpty
        ? const PathReadResult.unavailable()
        : PathReadResult.available(p);
  }
  return const PathReadResult.unavailable();
}

final RegExp _hex64 = RegExp(r'[0-9a-f]{64}', caseSensitive: false);
final RegExp _systemdUnitRe = RegExp(r'([A-Za-z0-9@_.:-]+\.(?:service|scope))');

({ProcessContainerInfo? container, ProcessServiceInfo? service}) _parseCgroup(
  String body,
) {
  ProcessContainerInfo? container;
  ProcessServiceInfo? service;

  for (final line in _lines(body)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final parts = trimmed.split(':');
    final path = parts.length >= 3 ? parts.sublist(2).join(':') : trimmed;

    if (container == null) {
      final lower = path.toLowerCase();
      final hexMatch = _hex64.firstMatch(path);
      if (lower.contains('docker') && hexMatch != null) {
        final id = hexMatch.group(0)!;
        container = ProcessContainerInfo(
          runtime: 'Docker',
          id: id,
          shortId: id.substring(0, 12),
        );
      } else if (lower.contains('kubepods') && hexMatch != null) {
        final id = hexMatch.group(0)!;
        container = ProcessContainerInfo(
          runtime: 'Kubernetes',
          id: id,
          shortId: id.substring(0, 12),
        );
      } else if (lower.contains('containerd') && hexMatch != null) {
        final id = hexMatch.group(0)!;
        container = ProcessContainerInfo(
          runtime: 'containerd',
          id: id,
          shortId: id.substring(0, 12),
        );
      } else if (lower.contains('libpod') && hexMatch != null) {
        final id = hexMatch.group(0)!;
        container = ProcessContainerInfo(
          runtime: 'Podman',
          id: id,
          shortId: id.substring(0, 12),
        );
      }
    }

    if (service == null) {
      final matches = _systemdUnitRe.allMatches(path).toList();
      if (matches.isNotEmpty) {
        final unit = matches.last.group(1)!;
        if (!unit.startsWith('docker-') && !unit.startsWith('cri-containerd-')) {
          service = ProcessServiceInfo(unit: unit);
        }
      }
    }
  }

  return (container: container, service: service);
}

List<ProcessPort> _parsePorts(String body) {
  final out = <ProcessPort>[];
  final seen = <String>{};
  for (final raw in _lines(body)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final fields = line.split('\t');
    if (fields.length < 2) continue;
    final proto = fields[0].trim().toUpperCase();
    final addr = fields[1].trim();
    final key = '$proto|$addr';
    if (addr.isEmpty || !seen.add(key)) continue;
    out.add(ProcessPort(protocol: proto, localAddress: addr));
  }
  return out;
}
