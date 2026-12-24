import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/dialog.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/header.dart';
import 'package:winssh/ui/icon_button.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/page.dart';
import 'package:winssh/ui/sheet.dart';
import 'package:winssh/ui/slider.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/surface.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/tokens.dart';

/// 液态玻璃光学配置、覆盖范围、性能隔离与真机视觉回归（visual-v2 / design §7.1）。
void main() {
  test('buildGlassTheme 保留 iOS 27 校准光学与高光色，不清空 settings', () {
    final theme = buildGlassTheme();
    expect(theme.style, GlassStyle.ios27);
    expect(theme.light.settings, GlassThemeSettings.ios27Light);
    expect(theme.dark.settings, GlassThemeSettings.ios27Dark);
    expect(theme.light.glowColors, GlassGlowColors.fallback);
    expect(theme.dark.glowColors, GlassGlowColors.fallback);
    // quality 留空交组件按角色分档（Dock/Sheet/Dialog/Menu/Switch/Slider 走 native premium）。
    expect(theme.light.quality, isNull);
    expect(theme.dark.quality, isNull);
  });

  test('AppTokens 玻璃衍生色在暗色模式下与 card 保持反差', () {
    const gd = AppTokens.dark;
    const gl = AppTokens.light;
    expect(gd.isGlass, isTrue);
    expect(gl.isGlass, isTrue);
    expect(AppTokens.classicDark.isGlass, isFalse);
    expect(gd.recessed, isNot(gd.card));
    expect(gd.cardBorder, isNot(gd.border));
    expect(gl.cardBorder, isNot(gl.border));
  });

  testWidgets('AppPage(glass)：关闭冗余背景拷屏采样并铺设静态环境光晕', (tester) async {
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: const AppPage(
            title: '主机',
            large: true,
            body: SizedBox.shrink(),
          ),
        ),
      ),
    );

    final scaffold = tester.widget<GlassScaffold>(find.byType(GlassScaffold));
    expect(scaffold.enableBackgroundSampling, isFalse);
    expect(scaffold.transitionCornerRadius, 0.0);
    expect(scaffold.background, isA<RepaintBoundary>());
    // 回归：环境光晕背景必须先铺不透明 ColoredBox(t.background) 再叠径向渐变，
    // 不可只放 BoxDecoration(color: ..., gradient: ...)（Paint.shader 会忽略 color 导致页面全透明残影）。
    final bgBoundary = scaffold.background! as RepaintBoundary;
    expect(bgBoundary.child, isA<ColoredBox>());
    final bgFill = bgBoundary.child! as ColoredBox;
    expect(bgFill.color, AppTokens.dark.background);
    expect(bgFill.color.a, 1.0);
    expect(bgFill.child, isA<DecoratedBox>());
    final gradientBox = (bgFill.child! as DecoratedBox).decoration as BoxDecoration;
    expect(gradientBox.gradient, isA<RadialGradient>());
    expect(
      find.ancestor(
        of: find.byType(GlassScaffold),
        matching: find.byType(RepaintBoundary),
      ),
      findsAtLeastNWidgets(1),
    );
  });

  testWidgets('AppCupertinoTransition 直接传递原始线性动画，不做二次套曲线', (tester) async {
    final primary = AnimationController(vsync: const TestVSync(), value: 0.4);
    final secondary = AnimationController(vsync: const TestVSync(), value: 0.0);
    addTearDown(() {
      primary.dispose();
      secondary.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => AppCupertinoTransition.instance.buildTransition(
            ctx,
            null,
            null,
            primary,
            secondary,
            const SizedBox.shrink(),
          ),
        ),
      ),
    );

    final transition = tester.widget<CupertinoPageTransition>(
      find.byType(CupertinoPageTransition),
    );
    expect(identical(transition.primaryRouteAnimation, primary), isTrue);
    expect(identical(transition.secondaryRouteAnimation, secondary), isTrue);
  });

  testWidgets('AppHeader(glass)：页头走 standard 轻量玻璃并归零 blur/frost，避免推页首帧阻塞', (
    tester,
  ) async {
    GlassQuality? barThemeQuality;
    LiquidGlassSettings? barDefaultSettings;
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light, style: VisualStyle.glass),
          home: AppPage(
            title: '新建主机',
            showBack: true,
            centerTitle: true,
            bordered: true,
            actions: [
              Builder(
                builder: (ctx) {
                  barThemeQuality = GlassThemeData.of(ctx).qualityFor(ctx);
                  barDefaultSettings = DefaultButtonSettings.of(ctx);
                  return AppButton(
                    label: '保存',
                    size: AppButtonSize.sm,
                    onPressed: () {},
                  );
                },
              ),
            ],
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );

    final bar = tester.widget<GlassAppBar>(find.byType(GlassAppBar));
    expect(bar.groupBackdrop, isFalse);
    expect(bar.buttonSettings, isNotNull);
    expect(bar.buttonSettings!.blur, 0);
    expect(bar.buttonSettings!.frost, 0);
    expect(barThemeQuality, GlassQuality.standard);
    expect(barDefaultSettings?.blur, 0);
    expect(barDefaultSettings?.frost, 0);
  });

  testWidgets('AppHeader(glass)：浅色主题下深色终端页头自动覆写玻璃明暗，且返回钮不挤占居中标题', (
    tester,
  ) async {
    Brightness? observedHeaderBrightness;
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light, style: VisualStyle.glass),
          home: Scaffold(
            appBar: AppHeader(
              title: 'prod-web-01',
              showBack: true,
              centerTitle: true,
              bordered: true,
              backgroundColor: AppTokens.light.terminalChrome,
              foregroundColor: AppTokens.light.terminalFg,
              actions: [
                Builder(
                  builder: (ctx) {
                    observedHeaderBrightness = GlassTheme.brightnessOf(ctx);
                    return AppIconButton(
                      icon: AppIcons.keyboard,
                      size: 38,
                      iconSize: 18,
                      color: AppTokens.light.terminalFg,
                      onPressed: () {},
                    );
                  },
                ),
              ],
            ),
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );

    expect(observedHeaderBrightness, Brightness.dark);
    // 回归：AppIconButton 不得用无界 Center 撑满整条 GlassAppBar 导致居中标题宽度归零。
    final titleSize = tester.getSize(find.text('prod-web-01'));
    expect(titleSize.width, greaterThan(40));
    final backBtn = tester.getRect(find.byType(GlassIconButton).first);
    expect(backBtn.left, lessThan(40));
    expect(backBtn.width, lessThan(60));
  });

  testWidgets('AppSolidScope 在玻璃体系发布 solid 作用域，阻止列表卡片内按钮挂实时着色器', (
    tester,
  ) async {
    GlassSurfaceStyle? glassAmbient;
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: Scaffold(
            body: AppSolidScope(
              child: Builder(
                builder: (ctx) {
                  glassAmbient = InheritedGlassSurfaceStyle.maybeOf(ctx);
                  return AppButton(
                    label: '重连',
                    size: AppButtonSize.sm,
                    onPressed: () {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    expect(glassAmbient, GlassSurfaceStyle.solid);
  });

  testWidgets('AppTextField(glass)：borderless 内嵌行输入与 dense 38pt 紧凑搜索框生效', (
    tester,
  ) async {
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: const Scaffold(
            body: Column(
              children: [
                AppTextField(label: '端口', borderless: true, monospace: true),
                AppTextField(hint: '搜索', dense: true),
              ],
            ),
          ),
        ),
      ),
    );

    // borderless 在玻璃体系同样走无框 TextField，不产生双层 GlassTextField。
    expect(find.byType(TextField), findsOneWidget);
    final glassField = tester.widget<GlassTextField>(
      find.byType(GlassTextField),
    );
    expect(glassField.height, 38);
    expect(glassField.settings?.blur, 0);
    expect(glassField.settings?.frost, 0);
  });

  testWidgets('静态页底按钮/搜索栏归零 blur/frost，实色卡内不传多余 glass settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: Scaffold(
            body: Column(
              children: [
                AppButton(
                  key: const ValueKey('page-btn'),
                  label: '删除主机',
                  variant: AppButtonVariant.danger,
                  onPressed: () {},
                ),
                AppIconButton(
                  key: const ValueKey('page-icon'),
                  icon: AppIcons.plus,
                  onPressed: () {},
                ),
                AppSolidScope(
                  child: Column(
                    children: [
                      AppButton(
                        key: const ValueKey('solid-btn'),
                        label: '导入密钥',
                        variant: AppButtonVariant.secondary,
                        onPressed: () {},
                      ),
                      AppIconButton(
                        key: const ValueKey('solid-icon'),
                        icon: AppIcons.eye,
                        onPressed: () {},
                      ),
                      const AppTextField(
                        key: ValueKey('solid-search'),
                        hint: '筛选',
                        dense: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final pageBtn = tester.widget<GlassButton>(
      find.descendant(
        of: find.byKey(const ValueKey('page-btn')),
        matching: find.byType(GlassButton),
      ),
    );
    expect(pageBtn.settings?.blur, 0);
    expect(pageBtn.settings?.frost, 0);

    final pageIcon = tester.widget<GlassIconButton>(
      find.descendant(
        of: find.byKey(const ValueKey('page-icon')),
        matching: find.byType(GlassIconButton),
      ),
    );
    expect(pageIcon.settings?.blur, 0);
    expect(pageIcon.settings?.frost, 0);

    final solidBtn = tester.widget<GlassButton>(
      find.descendant(
        of: find.byKey(const ValueKey('solid-btn')),
        matching: find.byType(GlassButton),
      ),
    );
    expect(solidBtn.settings, isNull);

    final solidIcon = tester.widget<GlassIconButton>(
      find.descendant(
        of: find.byKey(const ValueKey('solid-icon')),
        matching: find.byType(GlassIconButton),
      ),
    );
    expect(solidIcon.settings, isNull);

    final solidSearch = tester.widget<GlassTextField>(
      find.descendant(
        of: find.byKey(const ValueKey('solid-search')),
        matching: find.byType(GlassTextField),
      ),
    );
    expect(solidSearch.settings, isNull);
  });

  testWidgets('FloatingDock(glass)：隐藏时用 Offstage + TickerMode 保持 GlassTabBar 挂载', (
    tester,
  ) async {
    Widget buildDock(bool visible) => LiquidGlassWidgets.wrap(
      theme: buildGlassTheme(),
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
        home: FloatingDock(
          visible: visible,
          index: 0,
          onTap: (_) {},
          items: const [
            FloatingDockItem(icon: AppIcons.server, label: '主机'),
            FloatingDockItem(icon: AppIcons.terminal, label: '会话'),
            FloatingDockItem(icon: AppIcons.settings, label: '设置'),
          ],
          body: const SizedBox.shrink(),
        ),
      ),
    );

    await tester.pumpWidget(buildDock(true));
    final visibleElement = tester.element(find.byType(GlassTabBar));
    final darkBar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
    expect(darkBar.settings, isNotNull);
    expect(darkBar.settings!.blur, greaterThanOrEqualTo(16));
    expect(darkBar.settings!.frost, 0);
    expect(darkBar.settings!.glassColor.a, greaterThanOrEqualTo(0.72));

    await tester.pumpWidget(buildDock(false));
    expect(find.byType(GlassTabBar), findsNothing);
    final offstageElement = tester.element(
      find.byType(GlassTabBar, skipOffstage: false),
    );
    expect(identical(offstageElement, visibleElement), isTrue);
    final tickerMode = tester.widget<TickerMode>(
      find.ancestor(
        of: find.byType(GlassTabBar, skipOffstage: false),
        matching: find.byType(TickerMode),
      ).first,
    );
    expect(tickerMode.enabled, isFalse);

    await tester.pumpWidget(buildDock(true));
    final restoredElement = tester.element(find.byType(GlassTabBar));
    expect(identical(restoredElement, visibleElement), isTrue);
  });

  testWidgets('FloatingDock(glass) 浅色模式下提供足量磨砂、不透明度与悬浮投影', (tester) async {
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light, style: VisualStyle.glass),
          home: FloatingDock(
            visible: true,
            index: 0,
            onTap: (_) {},
            items: const [
              FloatingDockItem(icon: AppIcons.server, label: '主机'),
              FloatingDockItem(icon: AppIcons.terminal, label: '会话'),
              FloatingDockItem(icon: AppIcons.settings, label: '设置'),
            ],
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );

    final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
    expect(bar.settings, isNotNull);
    expect(bar.settings!.blur, greaterThanOrEqualTo(16));
    expect(bar.settings!.frost, 0);
    expect(bar.settings!.glassColor.a, greaterThanOrEqualTo(0.72));
    expect(bar.settings!.glassColor.computeLuminance(), greaterThan(0.85));
    expect(bar.settings!.shadow, isNotEmpty);
  });

  testWidgets('AppSlider：经典走 Slider，玻璃走 GlassSlider', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.classic),
        home: Scaffold(
          body: AppSlider(value: 14, min: 10, max: 20, onChanged: (_) {}),
        ),
      ),
    );
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byType(GlassSlider), findsNothing);

    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: Scaffold(
            body: AppSlider(value: 14, min: 10, max: 20, onChanged: (_) {}),
          ),
        ),
      ),
    );
    expect(find.byType(GlassSlider), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('showAppSheet / showAppDialog(glass)：手机底抽屉与平板居中浮层均走真磨砂液态玻璃托盘', (
    tester,
  ) async {
    // 1. 手机紧凑壳（393×852）：showAppSheet 走高磨砂 GlassModalSheet 底部抽屉。
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late BuildContext rootCtx;
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark, style: VisualStyle.glass),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                rootCtx = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    showAppSheet<void>(
      rootCtx,
      title: '文件详情',
      child: const Text('meta'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final sheet = tester.widget<GlassModalSheet>(find.byType(GlassModalSheet));
    expect(sheet.surfaceStyle, GlassSurfaceStyle.glass);
    expect(sheet.settings, isNotNull);
    expect(sheet.settings!.blur, greaterThanOrEqualTo(20));
    expect(sheet.settings!.frost, 0);
    expect(sheet.settings!.glassColor.a, greaterThanOrEqualTo(0.80));
    Navigator.of(rootCtx, rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));

    // 1b. 平板宽屏（1024×768）：showAppSheet 走居中限宽满磨砂 GlassContainer 浮层。
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pump();
    showAppSheet<void>(
      rootCtx,
      title: '文件详情',
      child: const Text('tablet-meta'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(GlassModalSheet), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    final tabletGlass = tester.widget<GlassContainer>(
      find.byType(GlassContainer),
    );
    expect(tabletGlass.useOwnLayer, isTrue);
    expect(tabletGlass.quality, GlassQuality.premium);
    expect(tabletGlass.settings?.blur, greaterThanOrEqualTo(20));
    expect(tabletGlass.settings?.frost, 0);
    expect(tabletGlass.settings!.glassColor.a, greaterThanOrEqualTo(0.80));
    final tabletRect = tester.getRect(find.byType(GlassContainer));
    expect(tabletRect.width, lessThanOrEqualTo(520.5));
    expect(tabletRect.left, greaterThan(200));
    Navigator.of(rootCtx, rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 2. showAppDialog 在玻璃体系挂载独立磨砂 GlassContainer + 保留 Dialog 锚点与 titleColor。
    showAppDialog<void>(
      rootCtx,
      title: '密钥变更警告',
      titleColor: AppTokens.dark.destructive,
      borderColor: AppTokens.dark.destructive,
      content: const Text('SHA256:abc'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Dialog), findsOneWidget);
    final container = tester.widget<GlassContainer>(
      find.byType(GlassContainer),
    );
    expect(container.useOwnLayer, isTrue);
    expect(container.quality, GlassQuality.premium);
    expect(container.settings?.blur, greaterThanOrEqualTo(20));
    expect(container.settings?.frost, 0);
    expect(container.settings!.glassColor.a, greaterThanOrEqualTo(0.80));
    final titleText = tester.widget<Text>(find.text('密钥变更警告'));
    expect(titleText.style?.color, AppTokens.dark.destructive);
    Navigator.of(rootCtx, rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 3. showAppConfirm (GlassDialog) 同样走满磨砂浮层光学，不透叠背景文字。
    showAppConfirm(
      rootCtx,
      title: '删除主机',
      message: '确认删除该主机？',
      confirmLabel: '删除',
      destructive: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final dialog = tester.widget<GlassDialog>(find.byType(GlassDialog));
    expect(dialog.settings, isNotNull);
    expect(dialog.settings!.blur, greaterThanOrEqualTo(20));
    expect(dialog.settings!.frost, 0);
    expect(dialog.settings!.glassColor.a, greaterThanOrEqualTo(0.80));
    Navigator.of(rootCtx, rootNavigator: true).pop(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('glassOverlaySettings 在浅色模式下同样输出高磨砂高遮蔽亮白玻璃', (tester) async {
    late LiquidGlassSettings lightOverlay;
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light, style: VisualStyle.glass),
          home: Builder(
            builder: (ctx) {
              lightOverlay = glassOverlaySettings(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(lightOverlay.blur, greaterThanOrEqualTo(20));
    expect(lightOverlay.frost, 0);
    expect(lightOverlay.glassColor.a, greaterThanOrEqualTo(0.80));
    expect(lightOverlay.glassColor.computeLuminance(), greaterThan(0.85));
  });

  testWidgets('showAppSheet(glass)：弹层内从液态玻璃切回经典体系时 ListTile 不因缺 Material 崩溃', (
    tester,
  ) async {
    final style = ValueNotifier<VisualStyle>(VisualStyle.glass);
    addTearDown(style.dispose);
    late BuildContext rootCtx;

    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: ValueListenableBuilder<VisualStyle>(
          valueListenable: style,
          builder: (_, vs, _) => MaterialApp(
            theme: buildAppTheme(Brightness.light, style: vs),
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  rootCtx = ctx;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );

    showAppSheet<void>(
      rootCtx,
      title: '视觉风格',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppListItem(
            title: '现代极简',
            selected: true,
            onTap: () => style.value = VisualStyle.classic,
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(GlassListTile), findsOneWidget);

    // 1. 弹层打开时切回经典体系：等待 AnimatedTheme 过渡完成，AppListItem 转为
    // Material ListTile（含 selected 态）且不抛 "No Material widget found"。
    style.value = VisualStyle.classic;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    expect(find.byType(ListTile), findsOneWidget);
    Navigator.of(rootCtx, rootNavigator: true).pop();
    await tester.pumpAndSettle();

    // 2. 复现设置页「视觉风格」真实路径：玻璃弹层内点击切回经典并立即 pop，
    // 退场动画途中主题翻转为 classic 时无异常。
    style.value = VisualStyle.glass;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    showAppSheet<void>(
      rootCtx,
      title: '视觉风格',
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListItem(
              title: '现代极简',
              onTap: () {
                style.value = VisualStyle.classic;
                Navigator.of(sheetCtx).pop();
              },
            ),
            const AppListItem(title: '液态玻璃', selected: true),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('现代极简'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
