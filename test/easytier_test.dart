import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/easytier/easytier_ffi.dart';
import 'package:winssh/engine/easytier/easytier_toml.dart';
import 'package:winssh/engine/ssh/socks5_ssh_socket.dart';
import 'package:winssh/state/easytier_controller.dart';
import 'package:winssh/state/hosts_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Domain & DB 兼容契约', () {
    test('ProxyMode.easyTier 落库与解析为小写 easytier', () {
      expect(ProxyMode.easyTier.asStr, 'easytier');
      expect(ProxyMode.fromStrOrDefault('easytier'), ProxyMode.easyTier);
      expect(ProxyMode.fromStrOrDefault('EASYTIER'), ProxyMode.easyTier);

      final proxy = const HostProxy(
        mode: ProxyMode.easyTier,
        network: 'et-net-1',
      );
      final encoded = encodeHostProxy(proxy);
      expect(encoded, contains('"mode":"easytier"'));
      final decoded = decodeHostProxy(encoded);
      expect(decoded.mode, ProxyMode.easyTier);
      expect(decoded.network, 'et-net-1');
    });

    test('HostRow 通过 SQLite 往返保留 easytierSettings 与 proxy', () async {
      final dir = await Directory.systemTemp.createTemp('et_db_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final engine = DartEngineApi.forTest(dbPath: '${dir.path}/test.db');

      final etCreated = await engine.hosts.create(
        const HostRow(
          id: '',
          name: '公司内网',
          user: '',
          hostname: 'corp-mesh',
          port: 0,
          kind: 'easytier',
          password: 'secret',
          easytierSettings: EasyTierSettings(
            peers: ['tcp://public.easytier.top:11010'],
            ipv4: '10.144.144.9/24',
            nodeName: 'pixel-ops',
            proxyNetworks: ['192.168.10.0/24'],
            access: EasyTierAccess.tun,
            socks5Port: 11088,
            listen: true,
            listenPort: 11019,
            latencyFirst: true,
            encryption: true,
          ),
        ),
      );

      final sshCreated = await engine.hosts.create(
        HostRow(
          id: '',
          name: '内网堡垒机',
          user: 'ops',
          hostname: '10.144.144.1',
          port: 22,
          kind: 'ssh',
          proxy: HostProxy(mode: ProxyMode.easyTier, network: etCreated.id),
        ),
      );

      final all = await engine.hosts.list();
      final etLoaded = all.firstWhere((h) => h.id == etCreated.id);
      expect(etLoaded.isEasyTier, isTrue);
      expect(etLoaded.isSupported, isTrue);
      expect(etLoaded.hostname, 'corp-mesh');
      expect(etLoaded.easytierSettings.access, EasyTierAccess.tun);
      expect(etLoaded.easytierSettings.ipv4, '10.144.144.9/24');
      expect(etLoaded.easytierSettings.peers, [
        'tcp://public.easytier.top:11010',
      ]);
      expect(etLoaded.easytierSettings.proxyNetworks, ['192.168.10.0/24']);
      expect(etLoaded.easytierSettings.listen, isTrue);
      expect(etLoaded.easytierSettings.listenPort, 11019);

      final sshLoaded = all.firstWhere((h) => h.id == sshCreated.id);
      expect(sshLoaded.proxy.mode, ProxyMode.easyTier);
      expect(sshLoaded.proxy.network, etCreated.id);
    });

    test('纯 Dart TOML 回退生成器输出合法 SOCKS5 与 TUN 配置', () {
      const socksHost = HostRow(
        id: 'et-1',
        name: 'Office',
        user: '',
        hostname: 'office-net',
        port: 0,
        kind: 'easytier',
        password: 'pw',
        easytierSettings: EasyTierSettings(
          peers: ['tcp://public.easytier.top:11010'],
          access: EasyTierAccess.socks5,
          socks5Port: 11080,
          latencyFirst: true,
        ),
      );
      final toml = buildEasyTierTomlFallback(socksHost);
      expect(toml, contains('instance_name = "et-1"'));
      expect(toml, contains('network_name = "office-net"'));
      expect(toml, contains('dhcp = true'));
      expect(toml, contains('no_tun = true'));
      expect(toml, contains('socks5_proxy = "socks5://127.0.0.1:11080"'));
      expect(toml, contains('latency_first = true'));
    });
  });

  group('SOCKS5 SSH 隧道（RFC 1928 / RFC 1929）', () {
    test('无认证握手并无损保留同包尾随 SSH banner 字节', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      const banner = 'SSH-2.0-OpenSSH_9.6\r\n';
      server.listen((client) {
        final buf = <int>[];
        var stage = 0;
        client.listen((chunk) {
          buf.addAll(chunk);
          if (stage == 0 && buf.length >= 3) {
            // 期望 [0x05, 0x01, 0x00]
            expect(buf[0], 0x05);
            expect(buf[2], 0x00);
            buf.clear();
            stage = 1;
            client.add(Uint8List.fromList([0x05, 0x00]));
          } else if (stage == 1 && buf.length >= 10) {
            // CONNECT 请求（IPv4 10.144.144.1:22）
            expect(buf[0], 0x05);
            expect(buf[1], 0x01);
            expect(buf[3], 0x01);
            stage = 2;
            // 同包返回 SOCKS5 成功响应 + SSH banner 尾随数据，验证不丢字节
            client.add(
              Uint8List.fromList([
                0x05, 0x00, 0x00, 0x01,
                127, 0, 0, 1,
                0x00, 0x16,
                ...utf8.encode(banner),
              ]),
            );
          }
        });
      });

      final sshSocket = await Socks5SshSocket.connect(
        proxyHost: '127.0.0.1',
        proxyPort: server.port,
        targetHost: '10.144.144.1',
        targetPort: 22,
        timeout: const Duration(seconds: 3),
      );
      addTearDown(sshSocket.destroy);

      final firstChunk = await sshSocket.stream.first.timeout(
        const Duration(seconds: 3),
      );
      expect(utf8.decode(firstChunk), banner);
    });

    test('用户名/密码认证握手成功', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      server.listen((client) {
        final buf = <int>[];
        var stage = 0;
        client.listen((chunk) {
          buf.addAll(chunk);
          if (stage == 0 && buf.length >= 4) {
            expect(buf[0], 0x05);
            expect(buf[1], 0x02);
            buf.clear();
            stage = 1;
            client.add(Uint8List.fromList([0x05, 0x02])); // 要求密码认证
          } else if (stage == 1 && buf.length >= 2) {
            final ulen = buf[1];
            if (buf.length >= 3 + ulen) {
              final plen = buf[2 + ulen];
              if (buf.length >= 3 + ulen + plen) {
                final user = utf8.decode(buf.sublist(2, 2 + ulen));
                final pass = utf8.decode(
                  buf.sublist(3 + ulen, 3 + ulen + plen),
                );
                expect(user, 'alice');
                expect(pass, 's3cr3t');
                buf.clear();
                stage = 2;
                client.add(Uint8List.fromList([0x01, 0x00]));
              }
            }
          } else if (stage == 2 && buf.length >= 7) {
            stage = 3;
            client.add(
              Uint8List.fromList([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]),
            );
          }
        });
      });

      final sshSocket = await Socks5SshSocket.connect(
        proxyHost: '127.0.0.1',
        proxyPort: server.port,
        targetHost: 'mesh.internal',
        targetPort: 2222,
        username: 'alice',
        password: 's3cr3t',
        timeout: const Duration(seconds: 3),
      );
      sshSocket.destroy();
    });
  });

  group('Rust libeasytier_ffi 真库端到端联调', () {
    test('加载本地 libeasytier_ffi 并完成启动/采集/停止闭环', () async {
      final dylib = File('build/easytier/libeasytier_ffi.dylib');
      if (!dylib.existsSync()) {
        // CI Linux 跑 flutter test 时若未编译 macOS dylib，则跳过真库测试。
        return;
      }

      final ffi = EasyTierFfi.tryLoad(overridePath: dylib.absolute.path);
      expect(ffi, isNotNull);
      final ver = ffi!.version();
      expect(ver, isNotEmpty);

      final cfgJson = jsonEncode({
        'instance_id': 'dart-ffi-smoke',
        'network_name': 'dart-smoke-mesh',
        'network_secret': 'test123',
        'access': 'socks5',
        'socks5_port': 19881,
      });
      final toml = ffi.buildConfigToml(cfgJson);
      expect(toml, contains('no_tun = true'));
      expect(toml, contains('socks5://127.0.0.1:19881'));

      ffi.startInstance('dart-ffi-smoke', toml);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final infos = ffi.collectNetworkInfosRaw(instanceId: 'dart-ffi-smoke');
      final instances = infos['instances'] as Map<String, dynamic>;
      expect(instances.containsKey('dart-ffi-smoke'), isTrue);

      ffi.stopInstance('dart-ffi-smoke');
      ffi.retainInstances(const []);
    });
  });

  group('EasyTierController 与控制台 UI 端到端', () {
    late DartEngineApi engine;
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('easytier_ui_test_');
      engine = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
      Engine.register(engine);
      Get.testMode = true;
    });

    tearDown(() async {
      Get.reset();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('resolveSshProxy 自动启动 EasyTier 并返回 SOCKS5 入口（TUN 返回直连 null）', () async {
      final etSocks = await engine.hosts.create(
        const HostRow(
          id: '',
          name: 'Office Mesh',
          user: '',
          hostname: 'office-mesh',
          port: 0,
          kind: 'easytier',
          easytierSettings: EasyTierSettings(
            access: EasyTierAccess.socks5,
            socks5Port: 11223,
          ),
        ),
      );
      final etTun = await engine.hosts.create(
        const HostRow(
          id: '',
          name: 'Home VPN',
          user: '',
          hostname: 'home-vpn',
          port: 0,
          kind: 'easytier',
          easytierSettings: EasyTierSettings(access: EasyTierAccess.tun),
        ),
      );

      final ctrl = Get.put(EasyTierController());
      final all = await engine.hosts.list();

      final sshOverSocks = HostRow(
        id: 'ssh-1',
        user: 'root',
        hostname: '10.144.144.1',
        proxy: HostProxy(mode: ProxyMode.easyTier, network: etSocks.id),
      );
      final resolvedSocks = await ctrl.resolveSshProxy(sshOverSocks, all);
      expect(resolvedSocks, isNotNull);
      expect(resolvedSocks!.host, '127.0.0.1');
      expect(resolvedSocks.port, 11223);
      expect(ctrl.isRunning(etSocks.id), isTrue);

      final sshOverTun = HostRow(
        id: 'ssh-2',
        user: 'root',
        hostname: '10.144.144.1',
        proxy: HostProxy(mode: ProxyMode.easyTier, network: etTun.id),
      );
      final resolvedTun = await ctrl.resolveSshProxy(sshOverTun, all);
      expect(resolvedTun, isNull);
      expect(ctrl.isRunning(etTun.id), isTrue);

      await ctrl.stop(etSocks.id);
      await ctrl.stop(etTun.id);
    });

    testWidgets('主机列表展示 EasyTier 条目，点击进入控制台并可启停展示 Peer', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await engine.hosts.create(
        const HostRow(
          id: '',
          name: 'Office Mesh',
          user: '',
          hostname: 'corp-mesh',
          port: 0,
          kind: 'easytier',
          easytierSettings: EasyTierSettings(
            peers: ['tcp://public.easytier.top:11010'],
            access: EasyTierAccess.socks5,
            socks5Port: 11080,
          ),
        ),
      );

      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 350));

      // 主机列表中 EasyTier 不再标记为 Desktop only，直接展示 SOCKS5 徽标
      expect(find.text('Office Mesh'), findsOneWidget);
      expect(find.text('Desktop only'), findsNothing);
      expect(find.text('SOCKS5 :11080'), findsOneWidget);

      // 点按进入 EasyTier 控制台
      await tester.tap(find.text('Office Mesh'));
      await tester.pumpAndSettle();

      expect(find.text('Start Network'), findsOneWidget);
      expect(find.text('Stopped'), findsOneWidget);

      // 启动组网 → 展示运行状态、虚拟 IP 与 stub Peer
      await tester.tap(find.text('Start Network'));
      await tester.pumpAndSettle();

      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Stop Network'), findsOneWidget);
      expect(find.text('office-gateway'), findsOneWidget);
      expect(find.text('P2P Direct'), findsOneWidget);

      // 停止组网 → 恢复 Stopped
      await tester.tap(find.text('Stop Network'));
      await tester.pumpAndSettle();
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.text('Start Network'), findsOneWidget);
    });

    testWidgets('主机编辑器可新建 EasyTier 组网条目并持久化入库', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 350));

      // 点顶栏 + 新建主机
      await tester.tap(find.byTooltip('Add host'));
      await tester.pumpAndSettle();

      // 打开协议下拉并切换到 EasyTier Mesh
      await tester.tap(find.text('SSH Host'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('EasyTier Mesh'));
      await tester.pumpAndSettle();

      // 填写网络名并点「Add public peer」
      await tester.enterText(
        find.widgetWithText(TextField, 'my-mesh-net'),
        'lab-mesh',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final hosts = Get.find<HostsController>().easyTierHosts;
      expect(hosts.length, 1);
      expect(hosts.first.hostname, 'lab-mesh');
      expect(hosts.first.isEasyTier, isTrue);
    });
  });
}
