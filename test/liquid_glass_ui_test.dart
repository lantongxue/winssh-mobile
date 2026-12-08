import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/dialog.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/header.dart';
import 'package:winssh/ui/icon_button.dart';
import 'package:winssh/ui/icons.dart';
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
    expect(scaffold.background, isNotNull);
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

  testWidgets('showAppSheet / showAppDialog(glass)：浮层走真磨砂液态玻璃托盘', (
    tester,
  ) async {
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

    // 1. GlassModalSheet 必须是磨砂玻璃而非 solid。
    showAppSheet<void>(
      rootCtx,
      title: '文件详情',
      child: const Text('meta'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final sheet = tester.widget<GlassModalSheet>(find.byType(GlassModalSheet));
    expect(sheet.surfaceStyle, GlassSurfaceStyle.glass);
    Navigator.of(rootCtx, rootNavigator: true).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));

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
    final titleText = tester.widget<Text>(find.text('密钥变更警告'));
    expect(titleText.style?.color, AppTokens.dark.destructive);
  });
}
