import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/hosts/host_browser.dart';
import 'package:winssh/state/hosts_controller.dart';

/// V2 长按上下文菜单回归（visual-v2 §2.2）：原地抬升预览 + scrim + 锚定浮层；
/// 点按 scrim 收起、glide 滑选只触发一次动作、收起后原行恢复。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('host_ctx_menu_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'prod-web-01',
        user: 'root',
        hostname: '10.0.0.8',
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort 清理
    }
  });

  void useCompact(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.longPress(find.text('prod-web-01'));
    await tester.pumpAndSettle();
  }

  testWidgets('长按抬升预览 + 五条目分组浮层，点按 scrim 收起且原行恢复', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await openMenu(tester);

    // 抬升预览与菜单条目同在 scrim 之上（含 V3 新增「移动至其他分组」）。
    expect(find.byType(HostCardPreview), findsOneWidget);
    expect(find.text('Open SSH Terminal'), findsOneWidget);
    expect(find.text('Open SFTP Files Only'), findsOneWidget);
    expect(find.text('Move to group…'), findsOneWidget);
    expect(find.text('Edit Host Config'), findsOneWidget);
    expect(find.text('Duplicate Config'), findsOneWidget);
    expect(find.text('Delete Host'), findsOneWidget);

    // 点按浮层 / 预览之外的 scrim 收起。
    await tester.tapAt(const Offset(200, 800));
    await tester.pumpAndSettle();
    expect(find.text('Open SSH Terminal'), findsNothing);
    expect(find.byType(HostCardPreview), findsNothing);
    // 原行恢复可见（抬升态复位）。
    expect(find.text('prod-web-01'), findsOneWidget);
  });

  testWidgets('菜单上起拖 glide 滑到「复制配置」释放：动作只触发一次', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await openMenu(tester);

    // Navigator.push 会取消按住的原指针（SDK 行为，与菜单实现同源）；
    // glide 语义覆盖「从菜单条目起拖」的新指针：滑过条目高亮、释放选中。
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Open SSH Terminal')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(tester.getCenter(find.text('Duplicate Config')));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(Get.find<HostsController>().hosts.length, 2);
    expect(find.text('Duplicate Config'), findsNothing);
    expect(find.byType(HostCardPreview), findsNothing);
  });

  testWidgets('多主机分组下长按非末行（手机端 + 平板侧栏 dense）无底部 1px 溢出', (
    tester,
  ) async {
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'prod-web-02',
        user: 'root',
        hostname: '10.0.0.9',
      ),
    );

    // 1. 手机端紧凑壳（dense: false），长按首行（isLast == false）
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('prod-web-01').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(HostCardPreview), findsOneWidget);

    await tester.tapAt(const Offset(200, 800));
    await tester.pumpAndSettle();

    // 2. 平板端常规壳侧栏（dense: true），长按非末行（isLast == false）
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.reset();
    Engine.register(native);

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('prod-web-01').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(HostCardPreview), findsOneWidget);

    await tester.tapAt(const Offset(800, 700));
    await tester.pumpAndSettle();
    expect(find.byType(HostCardPreview), findsNothing);
  });
}