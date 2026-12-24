import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/ui/menu.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';

/// 回归：经典菜单弹层溢出（bug 截图 2026-11-28，SFTP [⋯] 8 项菜单）。
/// showModalBottomSheet 默认 9/16 高度上限（681 高窗口 ≈ 383），不可滚动的
/// Column 超高即 RenderFlex overflow；修复 = isScrollControlled +
/// SingleChildScrollView（同 ui/Sheet 约定）：随内容增高，超出可用高度内部滚动。
void main() {
  int? tapped;

  setUp(() => tapped = null);

  Widget app({
    VisualStyle style = VisualStyle.classic,
    Brightness brightness = Brightness.dark,
  }) => MaterialApp(
    theme: buildAppTheme(brightness, style: style),
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showAppMenu(context, [
              for (var i = 0; i < 8; i++)
                AppMenuEntry(id: '$i', label: '项目 $i', onTap: () => tapped = i),
            ]),
            child: const Text('菜单'),
          ),
        ),
      ),
    ),
  );

  void useWindow(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('8 项菜单在矮窗口（681 高）完整可见不溢出，点选收起并触发', (tester) async {
    useWindow(tester, const Size(800, 681));
    await tester.pumpWidget(app());

    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (var i = 0; i < 8; i++) {
      expect(find.text('项目 $i'), findsOneWidget);
    }
    // 末项在屏内（旧 9/16 上限 ≈ 383 会截断底部项）。
    expect(tester.getBottomLeft(find.text('项目 7')).dy, lessThanOrEqualTo(681));

    await tester.tap(find.text('项目 7'));
    await tester.pumpAndSettle();
    expect(tapped, 7);
    expect(find.text('项目 0'), findsNothing);
  });

  testWidgets('极矮窗口（360 高）菜单内部滚动可达末项，不溢出', (tester) async {
    useWindow(tester, const Size(800, 360));
    await tester.pumpWidget(app());

    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('项目 7'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('项目 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Miuix 菜单在有足够空间时按内容完整展开', (tester) async {
    useWindow(tester, const Size(800, 681));
    await tester.pumpWidget(
      app(style: VisualStyle.miuix, brightness: Brightness.light),
    );

    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('项目 7'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('项目 7')).dy, lessThanOrEqualTo(681));
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).last,
    );
    expect(scrollable.position.maxScrollExtent, 0);
  });

  testWidgets('Forui 菜单在宽裕与极矮窗口均无溢出并可点选', (tester) async {
    useWindow(tester, const Size(800, 681));
    await tester.pumpWidget(
      app(style: VisualStyle.forui, brightness: Brightness.light),
    );

    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('项目 7'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('项目 7')).dy, lessThanOrEqualTo(681));

    await tester.tap(find.text('项目 7'));
    await tester.pumpAndSettle();
    expect(tapped, 7);

    // 极矮窗口下可内部滚动且不溢出。
    tapped = null;
    useWindow(tester, const Size(800, 360));
    await tester.pumpWidget(
      app(style: VisualStyle.forui, brightness: Brightness.dark),
    );
    await tester.tap(find.text('菜单'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('项目 7'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('项目 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
