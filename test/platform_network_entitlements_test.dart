/// 平台网络与文件访问权限回归：这些键是「远程连接 / 文件选择能不能用」的地基，
/// 一旦漏了，App 内 WebDAV / S3 / SSH / SFTP 全部连不上，但代码层面
/// 完全看不出问题（异常只在沙盒内核日志和 Dio 的 connectionError 里）。
///
/// - macOS：App Sandbox 打开时必须同时声明
///   `com.apple.security.network.client`，否则出站 socket 一律被拒
///   （日志：`deny(1) network-outbound remote:*:443`）。
///   Debug 与 Release 两份 entitlements 都要有。
///   `file_picker` 还需要 `com.apple.security.files.user-selected.read-only`。
/// - Android：`android.permission.INTERNET` 必须写在 main 清单里。写在
///   debug / profile 清单里在 release 构建中不生效。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 从 plist / XML 文本里判断某个布尔 key 是否为 true。
///
/// 只做朴素匹配——这些文件是我们自己维护的静态配置，不需要完整 plist
/// 解析；真正到签名阶段 Xcode 会把文件解析错直接报错。
bool _hasTrueBoolKey(String xml, String key) {
  final pattern = RegExp(
    '<key>${RegExp.escape(key)}</key>\\s*<true\\s*/>',
  );
  return pattern.hasMatch(xml);
}

bool _hasAndroidPermission(String xml, String permission) {
  final pattern = RegExp(
    '<uses-permission[^>]*android:name="${RegExp.escape(permission)}"',
  );
  return pattern.hasMatch(xml);
}

void main() {
  const networkClient = 'com.apple.security.network.client';
  const sandbox = 'com.apple.security.app-sandbox';
  const userSelectedReadOnly =
      'com.apple.security.files.user-selected.read-only';

  group('macOS entitlements', () {
    for (final name in ['DebugProfile', 'Release']) {
      final path = 'macos/Runner/$name.entitlements';

      test('$name 开启沙盒时必须声明 network.client', () {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path 不存在');
        final xml = file.readAsStringSync();

        // 沙盒是否开启随项目而定；开了就必须给出站网络权限。
        if (_hasTrueBoolKey(xml, sandbox)) {
          expect(
            _hasTrueBoolKey(xml, networkClient),
            isTrue,
            reason:
                '$path 开启 App Sandbox 但缺少 $networkClient，'
                '所有出站连接会被沙盒拒绝（WebDAV/S3/SSH/SFTP 全连不上）。',
          );
        }
      });

      test('$name 允许读取用户选择的文件', () {
        final xml = File(path).readAsStringSync();
        expect(
          _hasTrueBoolKey(xml, userSelectedReadOnly),
          isTrue,
          reason: '$path 缺少 $userSelectedReadOnly，macOS 文件选择器无法打开。',
        );
      });
    }

    test('DebugProfile 保留 allow-jit（debug 构建必需）', () {
      final xml = File('macos/Runner/DebugProfile.entitlements')
          .readAsStringSync();
      expect(
        _hasTrueBoolKey(xml, 'com.apple.security.cs.allow-jit'),
        isTrue,
      );
    });
  });

  group('Android manifest', () {
    test('main 清单声明 INTERNET（release 只合并 main）', () {
      final path = 'android/app/src/main/AndroidManifest.xml';
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path 不存在');
      expect(
        _hasAndroidPermission(
          file.readAsStringSync(),
          'android.permission.INTERNET',
        ),
        isTrue,
        reason:
            '$path 缺少 android.permission.INTERNET：release 构建不会合并 '
            'debug/profile 清单里的这条权限，包内的远程连接全部失败。',
      );
    });

    test('main 清单声明 EasyTierVpnService 与前台服务权限', () {
      final xml = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        _hasAndroidPermission(xml, 'android.permission.FOREGROUND_SERVICE'),
        isTrue,
      );
      expect(
        _hasAndroidPermission(
          xml,
          'android.permission.FOREGROUND_SERVICE_SPECIAL_USE',
        ),
        isTrue,
      );
      expect(xml.contains('android:name=".EasyTierVpnService"'), isTrue);
      expect(xml.contains('android.permission.BIND_VPN_SERVICE'), isTrue);
    });

    test('main 清单声明 REQUEST_INSTALL_PACKAGES 与 UpdateFileProvider', () {
      final xml = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        _hasAndroidPermission(
          xml,
          'android.permission.REQUEST_INSTALL_PACKAGES',
        ),
        isTrue,
      );
      expect(xml.contains('android:name=".UpdateFileProvider"'), isTrue);
      expect(
        xml.contains('android:authorities="\${applicationId}.update_provider"'),
        isTrue,
      );
      expect(xml.contains('@xml/update_file_paths'), isTrue);

      final pathsXml = File(
        'android/app/src/main/res/xml/update_file_paths.xml',
      );
      expect(pathsXml.existsSync(), isTrue);
      expect(pathsXml.readAsStringSync().contains('updates/'), isTrue);
    });

    test('main 清单声明 USE_BIOMETRIC 权限且注册 BiometricAuthPlugin.kt', () {
      final xml = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        _hasAndroidPermission(xml, 'android.permission.USE_BIOMETRIC'),
        isTrue,
      );
      expect(
        File(
          'android/app/src/main/kotlin/net/winssh/app/BiometricAuthPlugin.kt',
        ).existsSync(),
        isTrue,
      );
      final mainActivity = File(
        'android/app/src/main/kotlin/net/winssh/app/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivity.contains('BiometricAuthPlugin'), isTrue);
    });
  });

  group('iOS Info.plist', () {
    final path = 'ios/Runner/Info.plist';

    test('声明 NSLocalNetworkUsageDescription（release 不会被工具注入）', () {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path 不存在');
      final xml = file.readAsStringSync();
      final pattern = RegExp(
        '<key>NSLocalNetworkUsageDescription</key>\\s*<string>([^<]*)</string>',
      );
      final match = pattern.firstMatch(xml);
      expect(
        match,
        isNotNull,
        reason:
            '$path 缺少 NSLocalNetworkUsageDescription。iOS 14+ 连接局域网内的 '
            'SSH/SFTP/WebDAV/S3 主机属本地网络操作，需要该键给出权限框文案；'
            'Flutter 工具只在 debug/profile 注入占位文案，release 不注入。',
      );
      expect(
        match!.group(1)!.trim(),
        isNotEmpty,
        reason: 'NSLocalNetworkUsageDescription 不能为空串。',
      );
    });

    test('不使用 NSAllowsArbitraryLoads 全局放开 ATS', () {
      // 引擎已放开 dart:io 的明文连接（FlutterDartProject 设
      // may_insecurely_connect_to_all_domains = true）；再全局关 ATS 是多余的
      // 安全降级，容易被审核质询。真需要域名级例外时走
      // NSExceptionDomains 白名单。
      final xml = File(path).readAsStringSync();
      if (!xml.contains('NSAppTransportSecurity')) return;
      expect(
        RegExp('<key>NSAllowsArbitraryLoads</key>\\s*<true\\s*/>').hasMatch(xml),
        isFalse,
        reason: '$path 全局放开 ATS 属于不必要的安全降级。',
      );
    });

    test('Runner 与 EasyTierTunnel entitlements 声明 packet-tunnel-provider 与共享 App Group', () {
      for (final p in [
        'ios/Runner/Runner.entitlements',
        'ios/EasyTierTunnel/EasyTierTunnel.entitlements',
      ]) {
        final f = File(p);
        expect(f.existsSync(), isTrue, reason: '$p 不存在');
        final xml = f.readAsStringSync();
        expect(xml.contains('packet-tunnel-provider'), isTrue, reason: p);
        expect(xml.contains('group.net.winssh.app'), isTrue, reason: p);
      }
    });

    test('iOS Runner 注册 AppUpdaterBridge.swift', () {
      expect(File('ios/Runner/AppUpdaterBridge.swift').existsSync(), isTrue);
      final appDelegate = File(
        'ios/Runner/AppDelegate.swift',
      ).readAsStringSync();
      expect(appDelegate.contains('AppUpdaterBridge'), isTrue);
      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(pbxproj.contains('AppUpdaterBridge.swift in Sources'), isTrue);
    });

    test('iOS 声明 NSFaceIDUsageDescription 并注册 BiometricAuthBridge.swift', () {
      final xml = File(path).readAsStringSync();
      final match = RegExp(
        '<key>NSFaceIDUsageDescription</key>\\s*<string>([^<]*)</string>',
      ).firstMatch(xml);
      expect(match, isNotNull);
      expect(match!.group(1)!.trim(), isNotEmpty);

      expect(File('ios/Runner/BiometricAuthBridge.swift').existsSync(), isTrue);
      final appDelegate = File(
        'ios/Runner/AppDelegate.swift',
      ).readAsStringSync();
      expect(appDelegate.contains('BiometricAuthBridge'), isTrue);
      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(pbxproj.contains('BiometricAuthBridge.swift in Sources'), isTrue);
    });
  });
}
