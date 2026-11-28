import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/tokens.dart';

/// 回归：AppButton 必须是药丸形，不是椭圆。
/// GlassButton.custom 默认 LiquidOval 在宽文本钮上渲染成椭圆（bug 截图 2026-11-28）；
/// ui 层显式传库胶囊控件同款 LiquidRoundedSuperellipse 大半径，经 RRect 钳制到 height/2。
void main() {
  testWidgets('AppButton 用库胶囊形状而非 LiquidOval', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppButton(label: '测试连接', onPressed: () {}),
        ),
      ),
    );

    final button = tester.widget<GlassButton>(find.byType(GlassButton));
    expect(button.shape, isA<LiquidRoundedSuperellipse>());
    expect(button.shape, isNot(isA<LiquidOval>()));
  });

  // 回归：玻璃 prominent 无 tint 时库固定白前景，浅色模式白字白底不可见
  //（bug 截图 2026-11-28「立即备份」）；主/危险钮须注入系统 accent tint。
  testWidgets('AppButton primary/danger 注入 accent tint，次级不注入', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            AppButton(label: '主操作', onPressed: () {}),
            AppButton(
              label: '危险操作',
              variant: AppButtonVariant.danger,
              onPressed: () {},
            ),
            AppButton(
              label: '次要操作',
              variant: AppButtonVariant.secondary,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );

    final buttons = tester
        .widgetList<GlassButton>(find.byType(GlassButton))
        .toList();
    expect(buttons, hasLength(3));
    expect(buttons[0].tintColor, AppTokens.light.primary);
    expect(buttons[1].tintColor, AppTokens.light.destructive);
    expect(buttons[2].tintColor, isNull);
  });

  test('大半径超椭圆在宽钮上钳制为药丸路径（椭圆会切掉近角点）', () {
    const shape = LiquidRoundedSuperellipse(borderRadius: 100);
    const rect = Rect.fromLTWH(0, 0, 300, 44);
    final path = shape.getOuterPath(rect);

    // 药丸左端帽：x=10 处上边界 y≈3.6，(10,5) 在内部；
    // 若为椭圆，x=10 处上边界 y≈14，(10,5) 会被排除。
    expect(path.contains(const Offset(10, 5)), isTrue);
    expect(path.contains(const Offset(290, 39)), isTrue);
    // 顶边中段平直（椭圆此处同样包含，作对照基准）。
    expect(path.contains(const Offset(150, 0.5)), isTrue);
    // 四角外侧仍被裁剪。
    expect(path.contains(const Offset(1, 1)), isFalse);
    expect(path.contains(const Offset(299, 43)), isFalse);

    // 对照：LiquidOval 的确排除近角点 —— 即 bug 形态。
    final oval = const LiquidOval().getOuterPath(rect);
    expect(oval.contains(const Offset(10, 5)), isFalse);
  });
}
