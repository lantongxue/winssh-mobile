import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/monitor/monitor_collector.dart';
import 'package:winssh/engine/monitor/monitor_models.dart';
import 'package:winssh/engine/monitor/monitor_parser.dart';
import 'package:winssh/engine/monitor/monitor_probe.dart';

void main() {
  group('monitor_probe scripts', () {
    test('light script omits process window and proc sections', () {
      final script = buildMonitorScript(const MonitorProbeOptions.light());
      expect(script, contains('##mem'));
      expect(script, contains('##cpu'));
      expect(script, contains('##end'));
      expect(script, isNot(contains('##proc')));
      expect(script, isNot(contains('sleep 0.3')));
    });

    test('full script truncates to topProcesses while allProcesses does not', () {
      final full = buildMonitorScript(const MonitorProbeOptions.full());
      final all = buildMonitorScript(const MonitorProbeOptions.allProcesses());
      expect(full, contains('head -n ${MonitorProbeOptions.defaultTopProcesses}'));
      expect(full, contains('##proccount'));
      expect(all, contains('##proc'));
      expect(all.split('##proc').last, isNot(contains('head -n')));
    });

    test('buildKillProcessCommand validates pid and quotes shell paths', () {
      expect(buildKillProcessCommand(2841), 'kill -15 2841');
      expect(buildKillProcessCommand(2841, force: true), 'kill -9 2841');
      expect(() => buildKillProcessCommand(0), throwsArgumentError);
      expect(() => buildKillProcessCommand(-5), throwsArgumentError);
      expect(shellQuote("/var/www/it's here"), "'/var/www/it'\\''s here'");
    });
  });

  group('monitor_parser', () {
    const sampleStdout = '''
##hz
100 4
##window
1000.00 1000.30
##uptime
1000.30 5000.00
##load
0.82 0.94 1.15 2/142 5102
##os
Linux 6.8.0-49-generic
x86_64
Ubuntu 24.04.1 LTS
##cpu
cpu  1000 100 300 2600 100 0 20 0 0 0
cpu0 500 50 150 1300 50 0 10 0 0 0
cpu1 500 50 150 1300 50 0 10 0 0 0
@@
cpu  1060 100 320 2700 110 0 20 0 0 0
cpu0 540 50 160 1340 55 0 10 0 0 0
cpu1 520 50 160 1360 55 0 10 0 0 0
##mem
MemTotal:       33554432 kB
MemFree:         7864320 kB
MemAvailable:   12687769 kB
Buffers:          942080 kB
Cached:          3981312 kB
SwapTotal:       4194304 kB
SwapFree:        3774874 kB
##net
Inter-|   Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
    lo: 999999 100 0 0 0 0 0 0 999999 100 0 0 0 0 0 0
docker0: 888888 50 0 0 0 0 0 0 888888 50 0 0 0 0 0 0
  veth12: 777777 50 0 0 0 0 0 0 777777 50 0 0 0 0 0 0
  eth0: 104857600 1000 0 0 0 0 0 0 52428800 500 0 0 0 0 0 0
##disk
Filesystem 1024-blocks Used Available Capacity Mounted on
tmpfs 1000000 1000 999000 1% /run
/dev/nvme1n1 1073741824 944892805 128849019 88% /data
/dev/nvme0n1p2 209715200 143025766 66689434 68% /
##proc
2841\t18.4\tR\t421888\tnginx
1912\t9.6\tS\t4928307\tpostgres
##ps
2841 www-data /usr/sbin/nginx -g daemon off;
1912 postgres postgres: writer process
##proccount
142
##end
''';

    test('parses complete sample accurately and filters virtual interfaces/fs', () {
      final s = parseMonitorProbe(sampleStdout);
      expect(s.clockTicks, 100.0);
      expect(s.windowSecs, closeTo(0.3, 0.001));
      expect(s.uptimeSecs, closeTo(1000.3, 0.001));
      expect(s.loadAvg, [0.82, 0.94, 1.15]);
      expect(s.osInfo.prettyName, 'Ubuntu 24.04.1 LTS');
      expect(s.cpuCores.length, 2);
      expect(s.cpuCoresAfter?.length, 2);
      expect(s.mem.totalKb, 33554432);
      expect(s.mem.usedKb, 33554432 - 12687769);
      expect(s.mem.swapUsedKb, 4194304 - 3774874);
      // lo / docker0 / veth12 skipped -> only eth0 counted
      expect(s.net.rxBytes, 104857600);
      expect(s.net.txBytes, 52428800);
      expect(s.net.primaryInterface, 'eth0');
      // tmpfs skipped, '/' sorted first
      expect(s.disks.length, 2);
      expect(s.disks.first.mountPoint, '/');
      expect(s.disks[1].mountPoint, '/data');
      expect(s.processTotal, 142);
      expect(s.processes.length, 2);
      expect(s.processes.first.user, 'www-data');
      expect(s.processes.first.command, '/usr/sbin/nginx -g daemon off;');
    });

    test('throws typed exceptions for incomplete and non-Linux output', () {
      expect(
        () => parseMonitorProbe('##uptime\n100.0\n'),
        throwsA(
          isA<MonitorProbeException>().having(
            (e) => e.kind,
            'kind',
            MonitorProbeErrorKind.incomplete,
          ),
        ),
      );
      expect(
        () => parseMonitorProbe('##uptime\n100.0\n##end\n'),
        throwsA(
          isA<MonitorProbeException>().having(
            (e) => e.kind,
            'kind',
            MonitorProbeErrorKind.unsupportedOs,
          ),
        ),
      );
    });
  });

  group('MonitorCollector', () {
    test('computes CPU, per-core, net rates, pre-seeded PID trend, and handles reboot', () {
      final collector = MonitorCollector();
      final s1 = MonitorProbeSample(
        uptimeSecs: 100.0,
        loadAvg: const [0.5, 0.4, 0.3],
        cpu: const CpuTimes(total: 1000, idle: 700, user: 200, system: 80, iowait: 20),
        cpuAfter: const CpuTimes(total: 1100, idle: 750, user: 235, system: 95, iowait: 25),
        cpuCores: const [CpuTimes(total: 500, idle: 350)],
        cpuCoresAfter: const [CpuTimes(total: 550, idle: 375)],
        mem: const MemInfo(totalKb: 1000000, availableKb: 400000),
        net: const NetTotals(rxBytes: 102400, txBytes: 51200, primaryInterface: 'eth0'),
        processes: const [
          ProcessItem(
            pid: 42,
            user: 'root',
            cpu: 22.5,
            mem: 3.0,
            rssKb: 30000,
            command: '/usr/bin/app',
            name: 'app',
            state: 'R',
          ),
        ],
        processTotal: 80,
      );

      final t1 = collector.ingest(s1, latencyMs: 18);
      expect(t1.cpuPercent, 50.0);
      expect(t1.cpuPerCore, [50.0]);
      expect(t1.netInKbps, 0.0); // first sample has no prior net snapshot
      expect(collector.processHistory(42).length, 1);

      final s2 = MonitorProbeSample(
        uptimeSecs: 104.0,
        loadAvg: const [0.6, 0.5, 0.4],
        cpu: const CpuTimes(total: 1300, idle: 900, user: 280, system: 100, iowait: 20),
        mem: const MemInfo(totalKb: 1000000, availableKb: 350000),
        net: const NetTotals(
          rxBytes: 102400 + 409600, // 100 KB/s over 4s
          txBytes: 51200 + 204800, // 50 KB/s over 4s
          primaryInterface: 'eth0',
        ),
      );
      final t2 = collector.ingest(s2, latencyMs: 26);
      expect(t2.netInKbps, closeTo(100.0, 0.1));
      expect(t2.netOutKbps, closeTo(50.0, 0.1));
      expect(t2.latencySummary, (min: 18, avg: 22, max: 26));

      // Simulated remote reboot (uptime drops from 104s to 12s) clears history
      final sReboot = MonitorProbeSample(
        uptimeSecs: 12.0,
        cpu: const CpuTimes(total: 200, idle: 150),
        cpuAfter: const CpuTimes(total: 300, idle: 230),
        mem: const MemInfo(totalKb: 1000000, availableKb: 800000),
        net: const NetTotals(rxBytes: 1000, txBytes: 500, primaryInterface: 'eth0'),
      );
      final t3 = collector.ingest(sReboot, latencyMs: 12);
      expect(t3.cpuHistory.length, 1);
      expect(t3.latencyHistory, [12]);
      expect(collector.processHistory(42), isEmpty);
    });
  });

  group('ProcessDetail parser & collector', () {
    test('parses process with spaces/parens in comm, cgroup, ports, and detects exit', () {
      const detailOut = '''
##hz
100 4
##window
2000.00 2000.00
##uptime
2000.00 1000.00
##memtotal
1048576
##stat
2841 (my (worker) 1) R 2801 2801 2801 0 -1 0 0 0 0 0 500 100 0 0 20 0 12 0 10000 1000000 25600 0
@@
##status
Name:\tmy (worker) 1
VmSize:\t512000 kB
VmRSS:\t102400 kB
VmSwap:\t2048 kB
##io
read_bytes: 204800
write_bytes: 102400
##fd
denied
##cwd
ok:/srv/app
##meta
1
##exe
ok:/usr/bin/app (deleted)
##cmdline
/usr/bin/app
--port=8080
##limits
65535
##user
deploy deploy
##parent
systemd
##cgroup
0::/system.slice/docker-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef.scope
0::/system.slice/app.service
##ports
tcp\t0.0.0.0:8080
##end
''';
      final sample = parseProcessDetailProbe(detailOut);
      expect(sample.exists, isTrue);
      expect(sample.stat?.comm, 'my (worker) 1');
      expect(sample.fdDenied, isTrue);
      expect(sample.exeDeleted, isTrue);
      expect(sample.exe.path, '/usr/bin/app');
      expect(sample.container?.runtime, 'Docker');
      expect(sample.service?.unit, 'app.service');
      expect(sample.listeningPorts?.single.localAddress, '0.0.0.0:8080');

      final collector = ProcessDetailCollector(
        fallbackUser: 'root',
        fallbackCommand: 'app',
        initialCpu: 12.0,
      );
      final d1 = collector.ingest(sample)!;
      expect(d1.user, 'deploy');
      expect(d1.commandLine, '/usr/bin/app --port=8080');
      expect(d1.memPercent, closeTo(9.76, 0.1));
      expect(collector.needsMetadata, isFalse);

      final missing = parseProcessDetailProbe('##missing\n##end\n');
      expect(collector.ingest(missing), isNull);
    });
  });

  group('SQLite monitor intervals persistence', () {
    test('HostRow round-trips monitorIntervalSecs and statusIntervalSecs', () async {
      final dir = await Directory.systemTemp.createTemp('monitor_db_test_');
      try {
        final engine = DartEngineApi.forTest(dbPath: '${dir.path}/test.db');
        final created = await engine.hosts.create(
          const HostRow(
            id: '',
            name: 'db-node',
            user: 'root',
            hostname: '10.0.0.9',
            monitorIntervalSecs: 5,
            statusIntervalSecs: 15,
          ),
        );
        expect(created.monitorIntervalSecs, 5);
        expect(created.statusIntervalSecs, 15);

        await engine.hosts.update(
          created.copyWith(monitorIntervalSecs: 2, statusIntervalSecs: 30),
        );
        final loaded = (await engine.hosts.list()).single;
        expect(loaded.monitorIntervalSecs, 2);
        expect(loaded.statusIntervalSecs, 30);
        expect(
          loaded.monitorIntervals.monitorSecs,
          const MonitorIntervals(monitorSecs: 2, statusSecs: 30).monitorSecs,
        );
      } finally {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows SQLite handle may linger until process exit.
        }
      }
    });
  });
}
