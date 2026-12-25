import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/ui/icon.dart';
import 'package:winssh/ui/icon_tile.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/os_icon.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/tokens.dart';

void main() {
  Widget wrap(Widget child, {VisualStyle style = VisualStyle.miuix, Brightness brightness = Brightness.light}) {
    return MaterialApp(
      theme: buildAppTheme(brightness, style: style),
      home: Scaffold(body: Center(child: child)),
    );
  }

  testWidgets('protocol tiles use unified borderless tinted containers and semantic filled icons', (
    tester,
  ) async {
    final t = AppTokens.miuixLight;
    final cases = <(String kind, bool s3RootMode, String expectedIcon, Color expectedFg)>[
      ('s3', true, AppIcons.layersFill, t.warning),
      ('s3', false, AppIcons.hardDriveFill, t.warning),
      ('easytier', false, AppIcons.meshFill, t.sky),
      ('webdav', false, AppIcons.cloudFill, t.teal),
      ('ftp', false, AppIcons.folderFill, t.teal),
      ('ssh', false, AppIcons.terminalFill, t.primary),
      ('rdp', false, AppIcons.displayFill, t.hostTileNeutral.fg),
      ('vnc', false, AppIcons.remoteDesktopFill, t.hostTileNeutral.fg),
      ('telnet', false, AppIcons.terminalFill, t.hostTileNeutral.fg),
      ('serial', false, AppIcons.serialFill, t.hostTileNeutral.fg),
    ];

    for (final (kind, s3Root, expectedIconName, expectedFg) in cases) {
      await tester.pumpWidget(
        wrap(
          OsPlatformTile(
            kind: kind,
            platform: '',
            connectable: kind == 'ssh',
            live: false,
            s3RootMode: s3Root,
          ),
        ),
      );

      // 不应出现纯文本缩写铭牌（如 RDP / VNC / TEL / SER）。
      expect(find.byType(Text), findsNothing, reason: 'kind=$kind should use icon, not text');

      // 静态瓦片统一无描边，背景色为同源 10% 柔和浅底。
      final container = tester.widget<Container>(find.byType(Container).first);
      final deco = container.decoration! as BoxDecoration;
      expect(deco.border, isNull, reason: 'idle kind=$kind should be borderless');
      expect(
        deco.color,
        expectedFg.withValues(alpha: 0.10),
        reason: 'idle kind=$kind should use unified 10% tint',
      );

      // AppIcon 必须显式保留语义前景色，渲染真实 Icon 颜色而非退化为纯黑前景色。
      final appIcon = tester.widget<AppIcon>(find.byType(AppIcon));
      expect(appIcon.name, expectedIconName, reason: 'kind=$kind icon mismatch');
      expect(appIcon.preserveColor, isTrue, reason: 'kind=$kind must preserve semantic color');
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, expectedFg, reason: 'kind=$kind rendered icon color mismatch');
    }
  });

  testWidgets('OS SVG tiles and live state share identical container rules', (
    tester,
  ) async {
    final t = AppTokens.miuixLight;

    await tester.pumpWidget(
      wrap(
        const OsPlatformTile(
          kind: 'ssh',
          platform: 'ubuntu',
          connectable: true,
          live: false,
        ),
      ),
    );
    expect(find.byType(SvgPicture), findsOneWidget);
    final idleContainer = tester.widget<Container>(find.byType(Container).first);
    final idleDeco = idleContainer.decoration! as BoxDecoration;
    expect(idleDeco.border, isNull);
    expect(idleDeco.color, t.osStyle('ubuntu').bg);

    // 活跃态统一叠加 tealRing 描边与右下角在线圆点。
    await tester.pumpWidget(
      wrap(
        const OsPlatformTile(
          kind: 'easytier',
          platform: '',
          connectable: false,
          live: true,
        ),
      ),
    );
    final liveStack = find.byType(Stack);
    expect(liveStack, findsAtLeastNWidgets(1));
    final liveTile = tester.widget<Container>(
      find.descendant(of: find.byType(OsPlatformTile), matching: find.byType(Container)).first,
    );
    final liveDeco = liveTile.decoration! as BoxDecoration;
    expect(liveDeco.border, Border.all(color: t.tealRing, width: 1.4));
    final liveIcon = tester.widget<Icon>(find.byType(Icon));
    expect(liveIcon.color, t.teal);
  });

  testWidgets('OsPlatformMiniDot matches unified filled style and preserves color', (
    tester,
  ) async {
    final t = AppTokens.miuixDark;
    await tester.pumpWidget(
      wrap(
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OsPlatformMiniDot(kind: 's3', platform: '', connectable: false, s3RootMode: true),
            OsPlatformMiniDot(kind: 'easytier', platform: '', connectable: false),
            OsPlatformMiniDot(kind: 'rdp', platform: '', connectable: false),
            OsPlatformMiniDot(kind: 'ssh', platform: 'redhat', connectable: true),
          ],
        ),
        brightness: Brightness.dark,
      ),
    );

    final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
    expect(icons.length, 3);
    expect(icons[0].icon, CupertinoIcons.square_stack_3d_up_fill);
    expect(icons[0].color, t.warning);
    expect(icons[1].icon, CupertinoIcons.circle_grid_hex_fill);
    expect(icons[1].color, t.sky);
    expect(icons[2].icon, CupertinoIcons.tv_fill);
    expect(icons[2].color, t.hostTileNeutral.fg);
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('AppIconTile shares borderless tinted style and preserves semantic color across all visual styles', (
    tester,
  ) async {
    for (final style in VisualStyle.values) {
      for (final brightness in Brightness.values) {
        final t = AppTokens.forStyle(style, brightness);
        await tester.pumpWidget(
          wrap(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconTile(icon: AppIcons.moonFill, color: t.primary),
                const AppIconTile(icon: AppIcons.infoFill, neutral: true),
              ],
            ),
            style: style,
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();

        final containers = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(AppIconTile),
                matching: find.byType(Container),
              ),
            )
            .toList();
        expect(containers.length, 2);

        final accentDeco = containers[0].decoration! as BoxDecoration;
        expect(accentDeco.border, isNull);
        expect(accentDeco.color, t.hostTileTone(t.primary).bg);

        final neutralDeco = containers[1].decoration! as BoxDecoration;
        expect(neutralDeco.border, isNull);
        expect(neutralDeco.color, t.hostTileNeutral.bg);

        final appIcons = tester.widgetList<AppIcon>(find.byType(AppIcon)).toList();
        expect(appIcons.every((i) => i.preserveColor), isTrue);

        final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
        expect(icons[0].icon, CupertinoIcons.moon_stars_fill);
        expect(icons[0].color, t.primary);
        expect(icons[1].icon, CupertinoIcons.info_circle_fill);
        expect(icons[1].color, t.hostTileNeutral.fg);
      }
    }
  });
}
