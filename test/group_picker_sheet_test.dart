import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/hosts/group_picker_sheet.dart';
import 'package:winssh/features/hosts/host_edit_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/icon_tile.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi engine;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('group_picker_test_');
    engine = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(engine);
    Get.testMode = true;
    final hosts = Get.put(HostsController());
    await hosts.load();
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort 清理
    }
  });

  void setPhoneViewport(
    WidgetTester tester, {
    Size size = const Size(393, 852),
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget buildHarness({
    required VisualStyle style,
    required ValueSetter<BuildContext> onContext,
    Size size = const Size(393, 852),
    EdgeInsets padding = const EdgeInsets.only(top: 59, bottom: 34),
    EdgeInsets viewInsets = EdgeInsets.zero,
  }) {
    return MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: padding,
          viewPadding: padding,
          viewInsets: viewInsets,
        ),
        child: GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('zh'),
          fallbackLocale: const Locale('en'),
          theme: buildAppTheme(Brightness.light, style: style),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                onContext(ctx);
                return const SizedBox.shrink();
              },
            ),
          ),
      ),
    );
  }

  testWidgets('默认弹层在灵动岛顶部安全区下无多余大段留白，且展示主机数量与选中态', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await engine.hosts.create(
      const HostRow(
        id: '',
        groupId: 1,
        name: 'web-01',
        user: 'root',
        hostname: '10.0.0.1',
      ),
    );
    await engine.hosts.create(
      const HostRow(
        id: '',
        groupId: 1,
        name: 'web-02',
        user: 'root',
        hostname: '10.0.0.2',
      ),
    );
    final prod = await engine.hosts.createGroup('生产环境');
    await Get.find<HostsController>().load();

    late BuildContext rootCtx;
    await tester.pumpWidget(
      buildHarness(style: VisualStyle.classic, onContext: (c) => rootCtx = c),
    );

    int? picked;
    showGroupPickerSheet(rootCtx, selectedGroupId: 1).then((v) => picked = v);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 标题与首个分组项之间不再继承 59pt 灵动岛顶距。
    final titleBottom = tester.getBottomLeft(find.text('选择分组')).dy;
    final firstItemTop = tester.getTopLeft(find.text('Default')).dy;
    expect(firstItemTop - titleBottom, lessThan(42));

    // 默认 UI 使用实色分组卡、列表行与按钮。
    expect(find.byType(AppListItem), findsNWidgets(2));
    expect(find.widgetWithText(AppButton, '新建分组'), findsOneWidget);

    // 显示各组主机数；少于 6 个分组时不显示搜索框。
    expect(find.text('2 台主机'), findsOneWidget);
    expect(find.text('暂无主机'), findsOneWidget);
    expect(find.byType(AppTextField), findsNothing);

    // 点选「生产环境」直接返回对应 groupId。
    await tester.tap(find.text('生产环境'));
    await tester.pumpAndSettle();
    expect(picked, prod.id);
  });

  testWidgets('内置「新建分组」原地展开表单：支持重名校验并一步创建选中', (tester) async {
    setPhoneViewport(tester);
    late BuildContext rootCtx;
    await tester.pumpWidget(
      buildHarness(style: VisualStyle.classic, onContext: (c) => rootCtx = c),
    );

    int? picked;
    showGroupPickerSheet(rootCtx, selectedGroupId: 1).then((v) => picked = v);
    await tester.pump();
    await tester.pumpAndSettle();

    // 展开内联新建卡片。
    await tester.tap(find.text('新建分组'));
    await tester.pumpAndSettle();

    // 空名称拦截。
    await tester.tap(find.text('创建并选择'));
    await tester.pump();
    expect(find.text('分组名称不能为空'), findsOneWidget);

    // 重名拦截（忽略大小写）。
    await tester.enterText(find.byType(EditableText), 'default');
    await tester.tap(find.text('创建并选择'));
    await tester.pump();
    expect(find.text('已存在同名分组'), findsOneWidget);

    // 输入合法名称后创建并关闭弹层返回新 id。
    await tester.enterText(find.byType(EditableText), '香港节点');
    await tester.tap(find.text('创建并选择'));
    await tester.pumpAndSettle();

    final groups = Get.find<HostsController>().groups;
    final created = groups.firstWhere((g) => g.name == '香港节点');
    expect(picked, created.id);
  });

  testWidgets('分组数 ≥ 6 自动出现搜索栏，无匹配时可一键创建分组并选中', (tester) async {
    setPhoneViewport(tester);
    for (final name in ['Alpha', 'Beta', 'Gamma', 'Delta', 'Epsilon']) {
      await engine.hosts.createGroup(name);
    }
    await Get.find<HostsController>().load();

    late BuildContext rootCtx;
    await tester.pumpWidget(
      buildHarness(style: VisualStyle.classic, onContext: (c) => rootCtx = c),
    );

    int? picked;
    showGroupPickerSheet(rootCtx, selectedGroupId: 1).then((v) => picked = v);
    await tester.pumpAndSettle();

    expect(find.byType(AppTextField), findsOneWidget);
    expect(find.byType(ListTile), findsAtLeastNWidgets(4));

    // 筛选已有分组。
    await tester.enterText(find.byType(EditableText), 'gam');
    await tester.pump();
    expect(find.text('Gamma'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);

    // 输入不存在的分组名 → 出现空态与一键创建按钮。
    await tester.enterText(find.byType(EditableText), 'Staging');
    await tester.pump();
    expect(find.text('没有匹配的分组'), findsOneWidget);
    expect(find.text('创建分组「Staging」'), findsOneWidget);

    await tester.tap(find.text('创建分组「Staging」'));
    await tester.pumpAndSettle();

    final created = Get.find<HostsController>().groups.firstWhere(
      (g) => g.name == 'Staging',
    );
    expect(picked, created.id);
  });

  testWidgets('软键盘弹起叠加内联新建表单在紧凑屏无溢出（默认 UI）', (
    tester,
  ) async {
    setPhoneViewport(tester, size: const Size(375, 667));
    for (final name in ['Prod', 'Stage', 'Dev']) {
      await engine.hosts.createGroup(name);
    }
    await Get.find<HostsController>().load();

    for (final style in [VisualStyle.classic, VisualStyle.classic]) {
      late BuildContext rootCtx;
      await tester.pumpWidget(
        buildHarness(
          style: style,
          size: const Size(375, 667),
          onContext: (c) => rootCtx = c,
          padding: const EdgeInsets.only(top: 44, bottom: 20),
          viewInsets: const EdgeInsets.only(bottom: 300),
        ),
      );

      showGroupPickerSheet(rootCtx, selectedGroupId: 1);
      await tester.pump();
      await tester.pumpAndSettle();

      await tester.tap(find.text('新建分组'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      Navigator.of(rootCtx, rootNavigator: true).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Miuix 分组选择项统一按 12dp 超椭圆裁剪悬停/按压态', (tester) async {
    setPhoneViewport(tester);
    await engine.hosts.createGroup('生产环境');
    await engine.hosts.createGroup('OSS');
    await Get.find<HostsController>().load();

    late BuildContext rootCtx;
    await tester.pumpWidget(
      buildHarness(style: VisualStyle.miuix, onContext: (c) => rootCtx = c),
    );

    showGroupPickerSheet(rootCtx, selectedGroupId: 1);
    await tester.pumpAndSettle();

    final items = find.byType(AppListItem);
    expect(items, findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      final clipFinder = find.descendant(
        of: items.at(i),
        matching: find.byType(ClipPath),
      );
      expect(clipFinder, findsOneWidget);
      final clip = tester.widget<ClipPath>(clipFinder);
      final clipper = clip.clipper! as ShapeBorderClipper;
      expect(clipper.shape, const MiuixSquircleBorder(cornerRadius: 12));
    }
  });

  testWidgets('新建主机页使用协议下拉选择，并展示新版分组行（图标瓦片 + 主机数）', (
    tester,
  ) async {
    setPhoneViewport(tester);
    final prod = await engine.hosts.createGroup('生产环境');
    await engine.hosts.create(
      HostRow(
        id: '',
        groupId: prod.id,
        name: 'api-01',
        user: 'root',
        hostname: '10.0.0.10',
      ),
    );
    await Get.find<HostsController>().load();
    Get.put(HostEditController());

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(393, 852)),
        child: GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('zh'),
          fallbackLocale: const Locale('en'),
          theme: buildAppTheme(Brightness.light, style: VisualStyle.miuix),
          home: const HostEditPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认以单行下拉触发器呈现协议选择，不平铺 5 个按钮。
    expect(find.text('连接类型'), findsOneWidget);
    expect(find.text('SSH 主机'), findsOneWidget);
    expect(find.text('WebDAV'), findsNothing);
    expect(find.byType(AppIconTile), findsNWidgets(2));

    // 打开协议下拉弹层并切换至 S3 存储。
    await tester.tap(find.text('SSH 主机'));
    await tester.pumpAndSettle();
    expect(find.text('WebDAV'), findsOneWidget);
    await tester.tap(find.text('S3 存储'));
    await tester.pumpAndSettle();
    expect(find.text('S3 存储'), findsOneWidget);
    expect(find.text('SSH 主机'), findsNothing);

    // 点按分组行打开「选择分组」，切换至「生产环境」后展示对应名称与主机数。
    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('生产环境'));
    await tester.pumpAndSettle();
    expect(find.text('生产环境'), findsOneWidget);
    expect(find.text('1 台主机'), findsOneWidget);
  });
}
