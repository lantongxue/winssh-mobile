import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

class FloatingDockItem {
  const FloatingDockItem({
    required this.icon,
    required this.label,
    this.badge = 0,
  });

  final String icon;
  final String label;
  final int badge;
}

// FlClash dock 几何常量（上游 prism_ui `NavigationDock` 移植，§7.5）。
// 上游为事实来源：数值改动先对照 FlClash / prism_ui，不自行改绘。
const double kDockBarHeight = 62;
const double _barPadding = 4;
const double _edgeMargin = 21;
const double _shadowRoom = 8;
const double _maxItemExtent = 86;
const double _fullWidthCount = 5;
const double _widestPhone = 440;
const double _iconSize = 22;
const double _labelSize = 10;
const double _labelGap = 2;
const double _labelInset = 2;
const double _contentLift = 1;
const double _minLabelSize = 9;
const double _minCell = 54;
const double _titleRoom = 12;
const double _crowdedOverlap = 8.25;
const double _minFourLens = 94;
// jelly：行进拉伸 + 落地挤压（上游 _jelly* 常量）。
const double _jellySpeed = 3;
const double _jellyStretch = 0.2;
const double _jellyBrake = 25;
const double _jellySquash = 0.15;
const double _jellyAspect = 1.4;
const double _jellyRest = 3e-3;
final _travelSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 400),
  bounce: 0.15,
);
final _jellySpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 100,
  ratio: 0.4,
);

double _saturate(double value) => 1 - 2 / (math.exp(2 * value) + 1);

/// dock 底缘留白：至少 [_edgeMargin]，安全区更高时跟安全区
/// （FlClash `NavigationDock._bottomMarginOf`）。
double dockBottomMargin(BuildContext context) =>
    math.max(_edgeMargin, MediaQuery.paddingOf(context).bottom);

/// 内容滚到 dock 下方时 resting 应留的净空
/// （FlClash `NavigationDock.insetOf` = barHeight + bottomMargin）。
double dockInsetOf(BuildContext context) =>
    kDockBarHeight + dockBottomMargin(context);

/// FlClash `BottomInsetScope` 同语义：壳层注入净空，tab 根页的滚动 padding
/// 读取它，使内容既能滚到 dock 下方、resting 时又不被 dock 遮住。
/// 无 dock 的页面（push 二级页 / 常规壳）读到 0，padding 不变。
class DockInsetScope extends InheritedWidget {
  const DockInsetScope({super.key, required this.inset, required super.child});

  final double inset;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockInsetScope>()?.inset ?? 0;

  @override
  bool updateShouldNotify(DockInsetScope oldWidget) => oldWidget.inset != inset;
}

/// ui/FloatingDock：FlClash 悬浮 dock（prism_ui `NavigationDock` 几何 +
/// FlClash home shell 叠放方式移植）。
///
/// §7.5 / §7.0：Flutter/Impeller 双端同一渲染，无平台分叉；两体系同几何。
/// - 壳层 = FlClash home shell：body 满铺 Stack 底层，dock 叠放在底缘，
///   **周边与底部安全区透明**——不预留实色色带，内容可滚到 dock 下方；
///   resting 净空经 [DockInsetScope] 交给页面滚动 padding。
/// - 几何：bar 高 62、左右内缩 21、底缘 max(21, 安全区)、顶部阴影余量 8；
///   <5 项时居中且限宽（项数×86+16），≥5 项限宽 440-42（最宽 iPhone 行）。
/// - 两套视觉体系都使用 [AppDockBar] 自绘——实色面 + **满格 lens**（覆盖图标与标签，
///   弹簧位移 + jelly 拉伸），与 FlClash 默认模式同观感。
/// - Miuix 复用同一套 dock 几何和交互，仅通过 token 适配颜色，避免两套 dock
///   在尺寸、标签和选中态上的视觉跳变。
/// - dock 显隐由 [visible] 控制（false 时无 dock，body 占满、净空 0）。
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.body,
    this.visible = true,
  });

  final List<FloatingDockItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final Widget body;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FScaffold + FBottomNavigationBar（1px 顶描边停靠底栏 +
    // 滑动切换项 + 原生图标/标签高亮），内容位于底栏之上无需浮动净空。
    if (AppStyle.isForui(context)) {
      final navBar = FBottomNavigationBar(
        index: index,
        onChange: (i) {
          if (i != index) HapticFeedback.selectionClick();
          onTap(i);
        },
        children: [
          for (final item in items)
            FBottomNavigationBarItem(
              icon: _ForuiDockIconWithBadge(
                icon: item.icon,
                size: _iconSize,
                badge: item.badge,
              ),
              label: Text(item.label),
            ),
        ],
      );
      final content = DockInsetScope(inset: 0, child: this.body);
      return ForuiThemeBridge(
        child: FScaffold(
          childPad: false,
          footer: visible ? navBar : null,
          child: visible
              ? MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: content,
                )
              : content,
        ),
      );
    }
    final t = context.tokens;
    // Tab 根页的底部滚动净空仅取决于屏幕安全区与 dock 高度，不随二级页/弹层/键盘
    // 切换 dock 显隐而反复 96↔0 抖动，避免触发全部三个根页滚动视图同步重排。
    final inset = dockInsetOf(context);
    // FlClash _BodyPadding：mobile body 跑满系统 bar 之下（左/右/底 padding
    // 移除），安全区留白改由 dock 几何与页面滚动净空承担。
    final body = MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: DockInsetScope(inset: inset, child: this.body),
    );
    final scaffold = Scaffold(
      backgroundColor: AppStyle.isMiuix(context)
          ? MiuixTheme.of(context).colors.surface
          : t.background,
      body: Stack(
        children: [
          Positioned.fill(child: RepaintBoundary(child: body)),
          // 保持 dock 挂载（Offstage + TickerMode），避免每次推入/返回二级页或
          // 键盘弹起收起时保持 dock 挂载，避免键盘切换触发完整重建。
          // 消除首帧/返回帧的同步 toImageSync 几何烘焙卡顿；隐藏时零绘制、零命中、零 ticker。
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: TickerMode(
              enabled: visible,
              child: Offstage(
                offstage: !visible,
                child: RepaintBoundary(child: _dock(context, t)),
              ),
            ),
          ),
        ],
      ),
    );
    return AppStyle.isMiuix(context)
        ? MiuixThemeBridge(child: scaffold)
        : scaffold;
  }

  /// FlClash `NavigationDock.build` 的外框：边距 + 居中限宽。
  Widget _dock(BuildContext context, AppTokens t) {
    final maxWidth = items.length >= _fullWidthCount
        ? _widestPhone - _edgeMargin * 2
        : items.length * _maxItemExtent + _barPadding * 4;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _edgeMargin,
        _shadowRoom,
        _edgeMargin,
        dockBottomMargin(context),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: AppDockBar(items: items, index: index, onTap: onTap),
            ),
          ),
        ],
      ),
    );
  }
}

class _ForuiDockIconWithBadge extends StatelessWidget {
  const _ForuiDockIconWithBadge({
    required this.icon,
    required this.size,
    required this.badge,
  });

  final String icon;
  final double size;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final baseIcon = AppIcon(icon, size: size);
    if (badge <= 0) return baseIcon;
    final fc = context.theme.colors;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        baseIcon,
        Positioned(
          right: -7,
          top: -4,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fc.primary,
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
            child: Text(
              badge > 99 ? '99+' : '$badge',
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: fc.primaryForeground,
                height: 1.05,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 统一 dock bar（FlClash prism_ui `FloatingNavigationBar` 移植）：
/// 实色悬浮 platter + **满格 lens**——lens 高为 bar 内高（62−8）、宽为单元格加
/// 重叠量，覆盖图标与标签；选中项前景在 lens 扫过处逐段着 primary
/// （上游 `_LensTint` 同效果，用 ClipRect 双份内容实现）。
/// lens 位移走弹簧（400ms bounce 0.15）+ jelly 行进拉伸 / 落地挤压。
/// 上游的按压 lift / hover 磁吸 / 拖拽甩动未移植（静态观感与位移已同源）。
class AppDockBar extends StatefulWidget {
  const AppDockBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<FloatingDockItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  State<AppDockBar> createState() => _AppDockBarState();
}

class _AppDockBarState extends State<AppDockBar> with TickerProviderStateMixin {
  late final _Spring _lens = _Spring(this, widget.index.toDouble());
  late final _Spring _jelly = _Spring(this, 0, rest: _jellyRest);
  late final Listenable _motion = Listenable.merge([_lens, _jelly]);
  List<double> _labelWidths = const [];
  double _labelHeight = 0;
  String _measureKey = '';

  @override
  void initState() {
    super.initState();
    _lens.addListener(_wobble);
  }

  @override
  void didUpdateWidget(AppDockBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _lens.jumpTo(widget.index.toDouble());
      } else {
        _lens.springTo(widget.index.toDouble(), _travelSpring);
      }
    }
  }

  @override
  void dispose() {
    _lens.dispose();
    _jelly.dispose();
    super.dispose();
  }

  /// 上游 _wobble：lens 速度→拉伸、制动→挤压，交 jelly 弹簧。
  void _wobble() {
    final velocity = _lens.velocity;
    final braking = math.max(0.0, -_lens.acceleration * velocity.sign);
    final target =
        _jellyStretch * _saturate(velocity.abs() / _jellySpeed) -
        _jellySquash * _saturate(braking / _jellyBrake);
    if (target != _jelly.target) {
      _jelly.springTo(target, _jellySpring);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // FlClash dockShadows：iOS 式软宽投影，暗色强度 ×3。
    final strength = Theme.of(context).brightness == Brightness.dark
        ? 3.0
        : 1.0;
    final labelStyle = TextStyle(
      fontSize: _labelSize,
      fontWeight: FontWeight.w600,
      color: t.mutedForeground,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final key =
        '${widget.items.map((e) => e.label).join('\x00')}|${scaler.scale(_labelSize)}|$dir';
    if (key != _measureKey) {
      _measureKey = key;
      final sizes = [
        for (final item in widget.items)
          _measureLabel(context, item.label, labelStyle),
      ];
      _labelWidths = [for (final size in sizes) size.width];
      _labelHeight = sizes.fold(0.0, (m, s) => math.max(m, s.height));
    }
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08 * strength),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04 * strength),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: t.surfaceContainerHigh,
        shape: StadiumBorder(side: BorderSide(color: t.border)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: kDockBarHeight,
          child: Padding(
            padding: const EdgeInsets.all(_barPadding),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final layout = _dockLayout(constraints.maxWidth, _labelWidths);
                double roomOf(int i) => layout.cells[i] - _labelInset * 2;
                var labelScale = 1.0;
                for (final (i, width) in _labelWidths.indexed) {
                  if (width > roomOf(i)) {
                    labelScale = math.min(labelScale, roomOf(i) / width);
                  }
                }
                labelScale = math.max(labelScale, _minLabelSize / _labelSize);
                // 预构建静态双份内容，120Hz 弹簧动画每帧仅更新透镜矩形与裁剪框。
                final mutedItems = [
                  for (final item in widget.items)
                    _itemContent(
                      item,
                      t.mutedForeground,
                      labelStyle,
                      labelScale,
                      scaler,
                    ),
                ];
                final primaryItems = [
                  for (final item in widget.items)
                    _itemContent(
                      item,
                      t.primary,
                      labelStyle,
                      labelScale,
                      scaler,
                    ),
                ];
                // Miuix 取 primaryContainer，让原生主题也呈现 md-ui 的蓝色
                // tonal 选中胶囊。经典体系保留自身的 surface 层级。
                final lensPill = DecoratedBox(
                  decoration: ShapeDecoration(
                    color: AppStyle.isMiuix(context)
                        ? t.primaryContainer
                        : t.surfaceContainerHighest,
                    shape: const StadiumBorder(),
                  ),
                );
                return AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) {
                    final rect = layout.lensRect(
                      position: _lens.value,
                      stretch: _jelly.value,
                      height: constraints.maxHeight,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fromRect(rect: rect, child: lensPill),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: layout.inset,
                          ),
                          child: Row(
                            children: [
                              for (var i = 0; i < widget.items.length; i++)
                                SizedBox(
                                  width: layout.cells[i],
                                  child: _item(
                                    widget.items[i],
                                    i,
                                    layout,
                                    rect,
                                    mutedItems[i],
                                    primaryItems[i],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemContent(
    FloatingDockItem item,
    Color color,
    TextStyle labelStyle,
    double labelScale,
    TextScaler scaler,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _labelInset,
        0,
        _labelInset,
        _contentLift,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _DockIconWithBadge(
            icon: item.icon,
            size: _iconSize,
            color: color,
            badge: item.badge,
          ),
          const SizedBox(height: _labelGap),
          SizedBox(
            height: _labelHeight,
            child: Center(
              child: Text(
                item.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                textScaler: scaler,
                style: labelStyle.copyWith(
                  fontSize: _labelSize * labelScale,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 单元格：底份未选中色 + 被 lens 裁出的选中色份（上游 _LensTint 同效果）。
  Widget _item(
    FloatingDockItem item,
    int i,
    _DockLayout layout,
    Rect rect,
    Widget muted,
    Widget primary,
  ) {
    return Semantics(
      container: true,
      button: true,
      selected: i == widget.index,
      label: item.label,
      excludeSemantics: true,
      onTap: () => _activate(i),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _activate(i),
          child: Stack(
            children: [
              muted,
              ClipRect(
                clipper: _LensClipper(
                  rect: rect,
                  itemStart: layout.cellStart(i),
                ),
                child: primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _activate(int i) {
    HapticFeedback.selectionClick();
    widget.onTap(i);
  }
}

({double width, double height}) _measureLabel(
  BuildContext context,
  String label,
  TextStyle style,
) {
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final size = (width: painter.width, height: painter.height);
  painter.dispose();
  return size;
}

/// lens 在单元格本地坐标里的裁剪框（上游 _LensClip / _LensTint 同语义）。
class _LensClipper extends CustomClipper<Rect> {
  const _LensClipper({required this.rect, required this.itemStart});

  final Rect rect;
  final double itemStart;

  @override
  Rect getClip(Size size) => rect.shift(Offset(-itemStart, 0));

  @override
  bool shouldReclip(_LensClipper oldClipper) =>
      oldClipper.rect != rect || oldClipper.itemStart != itemStart;
}

/// 上游 _DockLayout：单元格铺满 bar 内宽，lens  resting 居中于单元格、
/// 宽 = 单元格 + 重叠量。
@immutable
class _DockLayout {
  _DockLayout({required this.inset, required this.cells, required this.lenses})
    : centers = _centersOf(inset, cells);

  factory _DockLayout.even(double span, int count, double lens) {
    if (count <= 1) {
      return _DockLayout(
        inset: _barPadding,
        cells: [if (count == 1) math.max(span - _barPadding * 2, 0)],
        lenses: [if (count == 1) span],
      );
    }
    final overlap = (lens * count - span) / (count - 1);
    return _DockLayout(
      inset: overlap / 2,
      cells: List.filled(count, math.max(lens - overlap, 0)),
      lenses: List.filled(count, lens),
    );
  }

  factory _DockLayout.titled(double span, List<double> rooms, double overlap) {
    final room = math.max(span - overlap, 0.0);
    final total = rooms.fold(0.0, (sum, room) => sum + room);
    final cells = total <= room
        ? [for (final want in rooms) want * room / total]
        : _squeeze(rooms, room);
    return _DockLayout(
      inset: overlap / 2,
      cells: cells,
      lenses: [for (final cell in cells) cell + overlap],
    );
  }

  final double inset;
  final List<double> cells;
  final List<double> lenses;
  final List<double> centers;

  static List<double> _squeeze(List<double> rooms, double room) {
    final floor = math.min(room / rooms.length, _iconSize + _labelInset * 2);
    final wide = rooms.toList()..sort((a, b) => b.compareTo(a));
    var cut = 0.0;
    var taken = 0.0;
    for (var count = 1; count <= wide.length; count++) {
      taken += wide[count - 1];
      cut = (taken - (room - (wide.length - count) * floor)) / count;
      if (count == wide.length || wide[count] - cut <= floor) {
        break;
      }
    }
    return [for (final want in rooms) math.max(want - cut, floor)];
  }

  static List<double> _centersOf(double inset, List<double> cells) {
    final centers = <double>[];
    var start = inset;
    for (final cell in cells) {
      centers.add(start + cell / 2);
      start += cell;
    }
    return centers;
  }

  int get _last => cells.length - 1;

  double cellStart(int index) => centers[index] - cells[index] / 2;

  double pitchAt(double position) {
    if (_last < 1) {
      return cells.isEmpty ? 1 : cells.first;
    }
    final index = position.floor().clamp(0, _last - 1);
    return centers[index + 1] - centers[index];
  }

  double centerAt(double position) {
    if (cells.isEmpty) {
      return 0;
    }
    if (_last < 1) {
      return centers.first + position * pitchAt(0);
    }
    final index = position.floor().clamp(0, _last - 1);
    return centers[index] + (position - index) * pitchAt(position);
  }

  double lensAt(double position) {
    if (cells.isEmpty) {
      return 0;
    }
    final clamped = position.clamp(0.0, _last.toDouble());
    final index = clamped.floor();
    if (index >= _last) {
      return lenses[_last];
    }
    return lerpDouble(lenses[index], lenses[index + 1], clamped - index)!;
  }

  /// lens  resting/行进中的框（bar 内坐标）；stretch 为 jelly 拉伸量。
  Rect lensRect({
    required double position,
    required double stretch,
    required double height,
  }) {
    final width = lensAt(position) * (1 + stretch);
    final lensHeight = height * (1 - stretch * _jellyAspect);
    return Rect.fromLTWH(
      centerAt(position) - width / 2,
      (height - lensHeight) / 2,
      width,
      lensHeight,
    );
  }
}

typedef _Spread = ({
  double rest,
  double reach,
  double most,
  double loose,
  double slack,
});

const _Spread _fiveSpread = (
  rest: 8.25,
  reach: 34,
  most: 20,
  loose: 22,
  slack: 78,
);

_Spread _fourSpread({required bool shortTitles}) => (
  rest: shortTitles ? 40 / 3 : 28 / 3,
  reach: 40,
  most: 22,
  loose: 28,
  slack: 82,
);

/// 上游 _dockLayout：≤3 项等分；更多项按标题宽比例 / 等分重叠规则排布。
_DockLayout _dockLayout(double span, List<double> titles) {
  final count = titles.length;
  if (count <= 3) {
    return _DockLayout.even(
      span,
      count,
      (span + _barPadding * 2 * (count - 1)) / math.max(count, 1),
    );
  }
  final widest = titles.reduce(math.max);
  final rooms = [
    for (final title in titles) math.max(_minCell, title + _titleRoom),
  ];
  final shortTitles = widest + _titleRoom <= _minCell;
  final spread = count == 4
      ? _fourSpread(shortTitles: shortTitles)
      : _fiveSpread;
  final wanted = rooms.reduce((sum, room) => sum + room);
  if (span < wanted + spread.slack) {
    return _DockLayout.titled(span, rooms, _crowdedOverlap);
  }
  final lens = math.max(
    (span + spread.rest * (count - 1)) / count,
    widest + spread.reach,
  );
  if ((lens * count - span) / (count - 1) > spread.most) {
    return _DockLayout.titled(span, rooms, spread.loose);
  }
  return _DockLayout.even(
    span,
    count,
    count == 4 && shortTitles ? math.max(lens, _minFourLens) : lens,
  );
}

/// 上游 _Spring：朝目标弹簧逼近；重定目标不重启 ticker（首帧无 elapsed）。
class _Spring extends ChangeNotifier implements ValueListenable<double> {
  _Spring(TickerProvider vsync, this._value, {this.rest = 1e-3}) {
    _ticker = vsync.createTicker(_tick);
  }

  final double rest;

  late final Ticker _ticker;
  double _value;
  double _target = 0;
  SpringSimulation? _simulation;
  SpringDescription? _spring;
  double _now = 0;
  double _start = 0;

  @override
  double get value => _value;

  double get target => _simulation == null ? _value : _target;

  double get velocity => _simulation?.dx(_now - _start) ?? 0;

  double get acceleration {
    final spring = _spring;
    if (_simulation == null || spring == null) {
      return 0;
    }
    return (spring.stiffness * (_target - _value) - spring.damping * velocity) /
        spring.mass;
  }

  void springTo(double target, SpringDescription spring) {
    _simulation = SpringSimulation(
      spring,
      _value,
      target,
      velocity,
      tolerance: Tolerance(
        distance: rest,
        velocity: rest * math.sqrt(spring.stiffness / spring.mass),
      ),
    );
    _spring = spring;
    _target = target;
    if (_ticker.isActive) {
      _start = _now;
      return;
    }
    _now = _start = 0;
    _ticker.start();
  }

  void jumpTo(double value) {
    _simulation = null;
    _ticker.stop();
    _value = value;
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final simulation = _simulation!;
    final time = _now - _start;
    if (simulation.isDone(time)) {
      _value = _target;
      _simulation = null;
      _ticker.stop();
    } else {
      _value = simulation.x(time);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Dock 图标 + V2 洋红计数角标（badge > 0 时贴右上角显示）。
class _DockIconWithBadge extends StatelessWidget {
  const _DockIconWithBadge({
    required this.icon,
    required this.size,
    this.color,
    this.badge = 0,
  });

  final String icon;
  final double size;
  final Color? color;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final base = AppIcon(icon, size: size, color: color);
    if (badge <= 0) return base;
    final t = context.tokens;
    final label = badge > 99 ? '99+' : '$badge';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        base,
        Positioned(
          top: -3,
          right: -8,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.magenta,
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: t.primaryForeground,
                height: 1.1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
