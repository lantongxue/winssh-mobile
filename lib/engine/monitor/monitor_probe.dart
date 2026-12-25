/// 远端 Linux `/proc` 采集脚本构造器（纯 POSIX sh，对齐桌面端 `winssh-monitor`）。
///
/// 设计要点：
/// - 全部核心指标来自 Linux `/proc` 内核 ABI，不依赖 `top` 的多变排版；
/// - `LC_ALL=C` 固定小数点与英文输出；补齐 `/usr/sbin:/sbin` 防止非交互 sh 丢命令；
/// - 轻量档位省略 0.3s 采样窗口与进程表，每次往返仅数百字节；
/// - 全量/进程档位在远端完成 0.3s 两次采样与排序，避免回传冗余数据。
library;

import 'monitor_models.dart';

const String monitorSectionPrefix = '##';
const String monitorSectionSplit = '@@';
const String monitorSectionEnd = 'end';
const String _windowSecs = '0.3';

/// 构造整机监控采集脚本。
String buildMonitorScript(MonitorProbeOptions options) {
  final sb = StringBuffer()..write(_prelude);
  if (options.includeProcesses) {
    sb
      ..write(_windowOpen)
      ..write('sleep $_windowSecs')
      ..write(_windowClose);
  }
  sb.write(_body);

  if (options.includeProcesses) {
    sb
      ..write(_procHead)
      ..write(_procAwk)
      ..write(' | sort -k2,2nr)\n')
      ..write(_procCountOpen);
    if (!options.includeAllProcesses) {
      sb.write(
        'top=\$(printf \'%s\\n\' "\$top" | head -n ${options.topProcesses})\n',
      );
    }
    sb
      ..write(_procTail)
      ..write(_procCountEmit);
  }

  sb.write("echo '$monitorSectionPrefix$monitorSectionEnd'\n");
  return sb.toString();
}

/// 构造单进程详情采集脚本。
///
/// - [withMetadata]：首次打开或手动刷新时为 true，采 cmdline/exe/cgroup/systemd/docker/ss；
/// - [withWindow]：缺少初始 CPU% 时为 true，在远端睡 0.25s 算即时 CPU%。
String buildProcessDetailScript(
  int pid, {
  bool withMetadata = true,
  bool withWindow = false,
}) {
  final sb = StringBuffer()
    ..write(_detailPrelude)
    ..write('pid=$pid\n')
    ..write(_detailCheckExists);
  if (withWindow) {
    sb.write(_detailWindow);
  }
  sb.write(_detailCore);
  if (withMetadata) {
    sb.write(_detailMetadata);
  }
  sb.write("echo '$monitorSectionPrefix$monitorSectionEnd'\n");
  return sb.toString();
}

/// 安全构造结束进程命令（严格整型 PID，杜绝注入）。
String buildKillProcessCommand(int pid, {bool force = false}) {
  if (pid <= 0) {
    throw ArgumentError.value(pid, 'pid', 'PID must be positive');
  }
  final sig = force ? 9 : 15;
  return 'kill -$sig $pid';
}

/// POSIX 单引号安全转义（用于终端 `cd '<path>'` 等快捷命令）。
String shellQuote(String input) => "'${input.replaceAll("'", "'\\''")}'";

const String _prelude = r'''
LC_ALL=C
export LC_ALL
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH
hz=$(getconf CLK_TCK 2>/dev/null)
case "$hz" in ''|*[!0-9]*) hz=100 ;; esac
pg=$(getconf PAGESIZE 2>/dev/null)
case "$pg" in ''|*[!0-9]*) pg=4096 ;; esac
pgkb=$((pg / 1024))
u1=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
c1=$(grep '^cpu' /proc/stat 2>/dev/null)
''';

const String _windowOpen = r'''
p1=$(cat /proc/[0-9]*/stat 2>/dev/null)
''';

const String _windowClose = r''' 2>/dev/null || sleep 1
p2=$(cat /proc/[0-9]*/stat 2>/dev/null)
u2=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
c2=$(grep '^cpu' /proc/stat 2>/dev/null)
''';

const String _body = r'''
echo '##hz'
echo "$hz $pgkb"
echo '##window'
echo "$u1 ${u2:-$u1}"
echo '##uptime'
cat /proc/uptime 2>/dev/null
echo '##load'
cat /proc/loadavg 2>/dev/null
echo '##os'
uname -sr 2>/dev/null
uname -m 2>/dev/null
sed -n 's/^PRETTY_NAME="\?\([^"]*\)"\?$/\1/p' /etc/os-release 2>/dev/null | head -n 1
echo '##cpu'
echo "$c1"
echo '@@'
echo "$c2"
echo '##mem'
grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapTotal|SwapFree):' /proc/meminfo 2>/dev/null
echo '##net'
cat /proc/net/dev 2>/dev/null
echo '##disk'
df -kP 2>/dev/null
''';

const String _procHead = r'''
echo '##proc'
top=$(printf '%s\n@@\n%s\n' "$p1" "$p2" | ''';

const String _procAwk =
    r'''awk -v hz="$hz" -v pgkb="$pgkb" -v u1="$u1" -v u2="${u2:-$u1}" 'BEGIN { dt = u2 - u1; if (dt <= 0.02) dt = 0.3 }
$0 == "@@" { pass = 2; next }
NF < 20 { next }
{
  pid = $1
  o = index($0, "(")
  p = 0
  while ((k = index(substr($0, p + 1), ")")) > 0) p += k
  if (o < 1 || p <= o) next
  name = substr($0, o + 1, p - o - 1)
  n = split(substr($0, p + 2), f, " ")
  if (n < 22) next
  t = f[12] + f[13]
  if (pass == 2) { t2[pid] = t; st[pid] = f[1]; rs[pid] = f[22]; nm[pid] = name }
  else t1[pid] = t
}
END {
  for (pid in t2) {
    base = (pid in t1) ? t1[pid] : t2[pid]
    d = t2[pid] - base
    if (d < 0) d = 0
    printf "%s\t%.1f\t%s\t%d\t%s\n", pid, d * 100 / (hz * dt), st[pid], rs[pid] * pgkb, nm[pid]
  }
}' ''';

const String _procCountOpen =
    r'''total=$(printf '%s\n' "$top" | grep -c .)
''';

const String _procTail = r'''
printf '%s\n' "$top"
echo '##ps'
pids=$(printf '%s\n' "$top" | cut -f1 | tr '\n' ' ')
ps -eo pid=,user=,args= 2>/dev/null | awk -v list="$pids" 'BEGIN { n = split(list, a, " "); for (i = 1; i <= n; i++) keep[a[i]] = 1 } keep[$1]'
''';

const String _procCountEmit = r'''
echo '##proccount'
echo "$total"
''';

const String _detailPrelude = r'''
LC_ALL=C
export LC_ALL
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH
''';

const String _detailCheckExists = r'''
if [ ! -d "/proc/$pid" ]; then
  echo '##missing'
  echo '##end'
  exit 0
fi
hz=$(getconf CLK_TCK 2>/dev/null)
case "$hz" in ''|*[!0-9]*) hz=100 ;; esac
pg=$(getconf PAGESIZE 2>/dev/null)
case "$pg" in ''|*[!0-9]*) pg=4096 ;; esac
pgkb=$((pg / 1024))
u1=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
s1=$(cat "/proc/$pid/stat" 2>/dev/null)
if [ -z "$s1" ]; then
  echo '##missing'
  echo '##end'
  exit 0
fi
''';

const String _detailWindow = r'''
sleep 0.25 2>/dev/null || sleep 1
u2=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
s2=$(cat "/proc/$pid/stat" 2>/dev/null)
''';

const String _detailCore = r'''
echo '##hz'
echo "$hz $pgkb"
echo '##window'
echo "$u1 ${u2:-$u1}"
echo '##uptime'
cat /proc/uptime 2>/dev/null
echo '##memtotal'
awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null
echo '##stat'
printf '%s\n' "$s1"
echo '@@'
printf '%s\n' "$s2"
echo '##status'
grep -E '^(Name|State|PPid|Uid|Gid|Threads|VmSize|VmRSS|VmSwap):' "/proc/$pid/status" 2>/dev/null
echo '##io'
cat "/proc/$pid/io" 2>/dev/null
echo '##fd'
if [ -r "/proc/$pid/fd" ]; then
  ls -1 "/proc/$pid/fd" 2>/dev/null | wc -l
elif [ -d "/proc/$pid/fd" ]; then
  echo 'denied'
fi
echo '##cwd'
if cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null) && [ -n "$cwd" ]; then
  printf 'ok:%s\n' "$cwd"
elif [ -L "/proc/$pid/cwd" ]; then
  echo 'denied'
fi
''';

const String _detailMetadata = r'''
echo '##meta'
echo '1'
echo '##exe'
if exe=$(readlink "/proc/$pid/exe" 2>/dev/null) && [ -n "$exe" ]; then
  printf 'ok:%s\n' "$exe"
elif [ -L "/proc/$pid/exe" ]; then
  echo 'denied'
fi
echo '##cmdline'
if [ -r "/proc/$pid/cmdline" ]; then
  tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null
fi
echo '##limits'
awk '/^Max open files/ { print $4 }' "/proc/$pid/limits" 2>/dev/null
echo '##user'
ps -p "$pid" -o user=,group= 2>/dev/null | head -n 1
echo '##parent'
ppid=$(awk '/^PPid:/ { print $2; exit }' "/proc/$pid/status" 2>/dev/null)
if [ -n "$ppid" ] && [ -r "/proc/$ppid/comm" ]; then
  cat "/proc/$ppid/comm" 2>/dev/null
fi
echo '##cgroup'
cat "/proc/$pid/cgroup" 2>/dev/null
echo '##ports'
if command -v ss >/dev/null 2>&1; then
  ss -H -tlunp 2>/dev/null | grep "pid=$pid," | awk '{print $1 "\t" $5}'
fi
''';
