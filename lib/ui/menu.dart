import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

class AppMenuEntry {
  const AppMenuEntry({
    required this.id,
    required this.label,
    this.icon,
    this.iconColor,
    this.danger = false,
    this.checked = false,
    this.separatorBefore = false,
    this.onTap,
  });

  final String id;
  final String label;
  final String? icon;
  final Color? iconColor;
  final bool danger;
  final bool checked;

  /// 与上一条目之间插入分组细线（visual-v2 §2.2 的 ctx-div）。
  final bool separatorBefore;
  final VoidCallback? onTap;
}

/// 菜单浮层几何（visual-v2 .ctx-menu / .ctx-item / .ctx-div）：
/// 236 宽 / 16 圆角 / 6 内衬；条目 10 圆角、9×11 内衬、10 图标间距；
/// 分组线 1px、5×8 外衬；锚定间距与屏幕安全边距 16。
const double _kMenuWidth = 236;
const double _kMenuPadding = 6;
const double _kItemRadius = 10;
const double _kItemPadH = 11;
const double _kItemPadV = 9;
const double _kItemGap = 10;
const double _kItemHeight = 38;
const double _kDividerHeight = 11;
const double _kAnchorGap = 16;
const double _kScreenMargin = 16;

/// ui/Menu：V2 锚定上下文菜单（visual-v2 §2.2，双体系同一锚定 / 抬升 / scrim 语义）。
///
/// - 经典：自绘实色浮层（menuSurface + borderStrong + 语义图标 + 分组细线），
///   长按传入 [liftPreview] 时目标卡片原地抬升（primaryRing + liftShadow）、页面压暗；
///   支持从条目起拖 glide 滑选（两套 UI 同源手势）。
/// - 两套 UI 均使用实色浮层和同一 scrim / 锚定宽度。
///
/// [anchorRect] 缺省取 [context] 的渲染盒（工具栏 ⋯ 按钮 / 列表行）。
Future<void> showAppMenu(
  BuildContext context,
  List<AppMenuEntry> entries, {
  Rect? anchorRect,
  Widget? liftPreview,
  BorderRadius? liftCorners,
}) async {
  if (entries.isEmpty) return;
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return;
  final targetRect = anchorRect ?? (box.localToGlobal(Offset.zero) & box.size);
  final t = context.tokens;
  // 菜单 glide 与条目 tap 双通道可能同帧触发：动作只执行一次。
  var fired = false;
  VoidCallback? guard(VoidCallback? fn) {
    if (fn == null) return null;
    return () {
      if (fired) return;
      fired = true;
      // 菜单 glide 通道在 pointer-up 时会再 pop 一次顶层路由：
      // 动作延到微任务执行，避免刚_push 的对话框/页面被那次 pop 带走。
      Future.microtask(fn);
    };
  }

  final style = AppStyle.of(context);
  await Navigator.of(context, rootNavigator: true).push<void>(
    _AppContextMenuRoute(
      targetRect: targetRect,
      entries: entries,
      liftPreview: liftPreview,
      liftCorners: liftCorners,
      tokens: t,
      style: style,
      reduceMotion: AppMotion.of(context, AppMotion.normal) == Duration.zero,
      guard: guard,
    ),
  );
}

/// 菜单路由：scrim + 抬升卡片 + 锚定浮层同页合成，
/// 页面自绘 scrim（路由 barrier 透明，避免双重压暗）。
class _AppContextMenuRoute extends PopupRoute<void> {
  _AppContextMenuRoute({
    required this.targetRect,
    required this.entries,
    required this.liftPreview,
    required this.liftCorners,
    required this.tokens,
    required this.style,
    required this.reduceMotion,
    required this.guard,
  });

  final Rect targetRect;
  final List<AppMenuEntry> entries;
  final Widget? liftPreview;
  final BorderRadius? liftCorners;
  final AppTokens tokens;
  final VisualStyle style;
  final bool reduceMotion;
  final VoidCallback? Function(VoidCallback?) guard;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'common.cancel'.tr;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : AppMotion.normal;

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : AppMotion.fast;

  @override
  TickerFuture didPush() {
    final ticker = super.didPush();
    HapticFeedback.mediumImpact();
    return ticker;
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _AppContextMenuPage(route: this, animation: animation);
  }
}

class _AppContextMenuPage extends StatefulWidget {
  const _AppContextMenuPage({required this.route, required this.animation});

  final _AppContextMenuRoute route;
  final Animation<double> animation;

  @override
  State<_AppContextMenuPage> createState() => _AppContextMenuPageState();
}

class _AppContextMenuPageState extends State<_AppContextMenuPage> {
  final GlobalKey _platterKey = GlobalKey();
  late final List<GlobalKey?> _itemKeys;
  Size? _measured;
  int? _hovered;
  bool _popped = false;

  _AppContextMenuRoute get _route => widget.route;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(_route.entries.length, (_) => GlobalKey());
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointer);
    WidgetsBinding.instance.addPostFrameCallback(_measure);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointer);
    super.dispose();
  }

  void _measure(Duration _) {
    if (!mounted) return;
    final box = _platterKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size != _measured) {
      setState(() => _measured = box.size);
    }
  }

  void _pop() {
    if (_popped) return;
    _popped = true;
    Navigator.of(context, rootNavigator: true).pop();
  }

  void _select(int index) {
    final e = _route.entries[index];
    if (e.onTap == null) return;
    _pop();
    _route.guard(e.onTap)?.call();
  }

  /// 从菜单条目起拖滑过条目 glide 选中（与菜单交互同一手势语义；
  /// Navigator.push 会取消长按原指针，故按住原指针的滑动不跨路由存活）。
  /// 普通点按由条目 / scrim 自己的 GestureDetector 处理，_popped 防重入。
  void _handlePointer(PointerEvent event) {
    if (!mounted || _popped) return;
    if (event is PointerMoveEvent) {
      _updateHover(event.position);
    } else if (event is PointerUpEvent) {
      _updateHover(event.position);
      final index = _hovered;
      if (index != null) _select(index);
    } else if (event is PointerCancelEvent) {
      if (_hovered != null) setState(() => _hovered = null);
    }
  }

  void _updateHover(Offset global) {
    int? found;
    for (var i = 0; i < _itemKeys.length; i++) {
      final box =
          _itemKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && _route.entries[i].onTap != null) {
        final local = box.globalToLocal(global);
        if (box.paintBounds.contains(local)) {
          found = i;
          break;
        }
      }
    }
    if (found != _hovered) {
      setState(() => _hovered = found);
      if (found != null) HapticFeedback.selectionClick();
    }
  }

  double get _estimatedHeight {
    var h = _kMenuPadding * 2;
    for (final e in _route.entries) {
      h += e.separatorBefore ? _kDividerHeight : 0;
      h += _kItemHeight;
    }
    return h;
  }

  Rect _place(Size screen, EdgeInsets padding, Size panel) {
    final topSafe = padding.top + _kScreenMargin;
    final bottomSafe = screen.height - padding.bottom - _kScreenMargin;
    final target = _route.targetRect;
    final spaceBelow = bottomSafe - target.bottom;
    final spaceAbove = target.top - topSafe;
    final below =
        spaceBelow >= panel.height + _kAnchorGap || spaceBelow >= spaceAbove;
    final top =
        (below
                ? target.bottom + _kAnchorGap
                : target.top - _kAnchorGap - panel.height)
            .clamp(topSafe, math.max(topSafe, bottomSafe - panel.height))
            .toDouble();
    final left = target.left
        .clamp(
          _kScreenMargin,
          math.max(_kScreenMargin, screen.width - panel.width - _kScreenMargin),
        )
        .toDouble();
    return Rect.fromLTWH(left, top, panel.width, panel.height);
  }

  @override
  Widget build(BuildContext context) {
    final t = _route.tokens;
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final panelSize = _measured ?? Size(_kMenuWidth, _estimatedHeight);
    final rect = _place(screen, padding, panelSize);
    final below = rect.top >= _route.targetRect.bottom;
    final maxHeight =
        screen.height - padding.top - padding.bottom - _kScreenMargin * 2;

    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, _) {
        final v = Curves.easeOutCubic.transform(
          widget.animation.value.clamp(0.0, 1.0),
        );
        final liftRadii =
            _route.liftCorners ?? BorderRadius.circular(AppRadius.lg);
        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. scrim：压暗页面（含抬升卡片留下的空槽），点按收起。
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _pop,
                child: ColoredBox(
                  color: t.scrim.withValues(alpha: t.scrim.a * v),
                ),
              ),
            ),
            // 2. 原地抬升的目标卡片：primaryRing 描边 + 抬升投影，点按收起。
            if (_route.liftPreview != null)
              Positioned.fromRect(
                rect: _route.targetRect,
                child: Opacity(
                  opacity: v,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _pop,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: liftRadii,
                        boxShadow: t.liftShadow,
                      ),
                      child: _route.liftPreview!,
                    ),
                  ),
                ),
              ),
            // 3. 锚定浮层：HyperOS 走 MiuixPopupRevealClipper；Forui 走原版 FCard/FItem 菜单浮层；
            // Classic 走 V2 实色菜单。
            Positioned(
              left: rect.left,
              top: rect.top,
              width: rect.width,
              child: switch (_route.style) {
                VisualStyle.miuix => MiuixThemeBridge(
                  child: Transform.scale(
                    scale: 0.15 + 0.85 * v,
                    alignment: below ? Alignment.topLeft : Alignment.bottomLeft,
                    child: Opacity(
                      opacity: v,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxHeight),
                        child: ClipPath(
                          clipper: MiuixPopupRevealClipper(
                            progress: v,
                            position: MiuixPopupLayoutPosition(
                              showBelow: below,
                              showAbove: !below,
                              isRightAligned: false,
                            ),
                            cornerRadius: MiuixListPopupDefaults.cornerRadius,
                          ),
                          child: _MiuixMenuPanel(
                            key: _platterKey,
                            entries: _route.entries,
                            itemKeys: _itemKeys,
                            hovered: _hovered,
                            onSelect: _select,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                VisualStyle.forui => ForuiThemeBridge(
                  child: Transform.scale(
                    scale: 0.94 + 0.06 * v,
                    alignment: below ? Alignment.topLeft : Alignment.bottomLeft,
                    child: Opacity(
                      opacity: v,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxHeight),
                        child: _ForuiMenuPanel(
                          key: _platterKey,
                          entries: _route.entries,
                          itemKeys: _itemKeys,
                          hovered: _hovered,
                          tokens: t,
                          onSelect: _select,
                        ),
                      ),
                    ),
                  ),
                ),
                VisualStyle.classic => Transform.scale(
                  scale: 0.92 + 0.08 * v,
                  alignment: below ? Alignment.topLeft : Alignment.bottomLeft,
                  child: Opacity(
                    opacity: v,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxHeight),
                      child: _MenuPanel(
                        key: _platterKey,
                        entries: _route.entries,
                        itemKeys: _itemKeys,
                        hovered: _hovered,
                        tokens: t,
                        onSelect: _select,
                      ),
                    ),
                  ),
                ),
              },
            ),
          ],
        );
      },
    );
  }
}

/// Forui 体系菜单浮层：原版 FCard 风格浮面 + 1px colors.border + 原版 FItem 条目与 FDivider。
class _ForuiMenuPanel extends StatelessWidget {
  const _ForuiMenuPanel({
    super.key,
    required this.entries,
    required this.itemKeys,
    required this.hovered,
    required this.tokens,
    required this.onSelect,
  });

  final List<AppMenuEntry> entries;
  final List<GlobalKey?> itemKeys;
  final int? hovered;
  final AppTokens tokens;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final fTheme = FTheme.of(context);
    final fc = fTheme.colors;
    final itemStyle = FItemStyleDelta.delta(
      backgroundColor: FVariants.all(Colors.transparent),
      contentDecoration: FVariantsDelta.delta([
        FVariantOperation.base(
          const DecorationDelta.shapeDelta(color: Colors.transparent),
        ),
        FVariantOperation.exact(
          {
            FTappableVariant.hovered,
            FTappableVariant.pressed,
            FTappableVariant.selected,
          },
          DecorationDelta.shapeDelta(color: fc.secondary),
        ),
      ]),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fc.card,
        shadows: tokens.menuShadow,
        shape: RoundedSuperellipseBorder(
          borderRadius: fTheme.style.borderRadius.md,
          side: BorderSide(color: fc.border, width: fTheme.style.borderWidth),
        ),
      ),
      child: SizedBox(
        width: _kMenuWidth,
        child: ClipRRect(
          borderRadius: fTheme.style.borderRadius.md,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (entries[i].separatorBefore)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: FDivider(
                        style: FDividerStyleDelta.delta(
                          color: fc.border,
                          padding: EdgeInsetsGeometryDelta.value(
                            EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),
                  KeyedSubtree(
                    key: itemKeys[i],
                    child: FItem(
                      variant: entries[i].danger
                          ? FItemVariant.destructive
                          : FItemVariant.primary,
                      style: itemStyle,
                      selected: hovered == i,
                      prefix: entries[i].icon == null
                          ? null
                          : AppIcon(
                              entries[i].icon!,
                              size: 16,
                              color: entries[i].danger
                                  ? fc.destructive
                                  : (entries[i].iconColor ?? fc.foreground),
                            ),
                      title: Text(
                        entries[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      suffix: entries[i].checked
                          ? AppIcon(
                              AppIcons.check,
                              size: 15,
                              color: fc.primary,
                            )
                          : null,
                      onPress: () => onSelect(i),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// V2 实色菜单浮层：menuSurface + 1px borderStrong + 顶部内高光 + 分组细线。
class _MenuPanel extends StatelessWidget {
  const _MenuPanel({
    super.key,
    required this.entries,
    required this.itemKeys,
    required this.hovered,
    required this.tokens,
    required this.onSelect,
  });

  final List<AppMenuEntry> entries;
  final List<GlobalKey?> itemKeys;
  final int? hovered;
  final AppTokens tokens;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final radius = BorderRadius.circular(AppRadius.lg);
    return Container(
      width: _kMenuWidth,
      decoration: BoxDecoration(
        color: t.menuSurface,
        borderRadius: radius,
        border: Border.all(color: t.borderStrong),
        boxShadow: t.menuShadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(_kMenuPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (entries[i].separatorBefore)
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 5,
                      ),
                      color: t.dividerHairline,
                    ),
                  _MenuItem(
                    key: itemKeys[i],
                    entry: entries[i],
                    hovered: hovered == i,
                    tokens: t,
                    onTap: () => onSelect(i),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuItem extends StatefulWidget {
  const _MenuItem({
    super.key,
    required this.entry,
    required this.hovered,
    required this.tokens,
    required this.onTap,
  });

  final AppMenuEntry entry;
  final bool hovered;
  final AppTokens tokens;
  final VoidCallback onTap;

  @override
  State<_MenuItem> createState() => _MenuItemState();
}

class _MenuItemState extends State<_MenuItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final e = widget.entry;
    final ink = e.danger ? t.destructive : t.foreground;
    final highlight = _pressed || widget.hovered;
    return Semantics(
      button: true,
      label: e.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: _pressed ? Duration.zero : AppMotion.fast,
          curve: AppMotion.curve,
          decoration: BoxDecoration(
            color: highlight ? t.well : const Color(0x00000000),
            borderRadius: BorderRadius.circular(_kItemRadius),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: _kItemPadH,
            vertical: _kItemPadV,
          ),
          child: Row(
            children: [
              if (e.icon != null) ...[
                AppIcon(
                  e.icon!,
                  size: AppIconSize.sm,
                  color: e.danger
                      ? t.destructive
                      : (e.iconColor ?? t.mutedForeground),
                ),
                const SizedBox(width: _kItemGap),
              ],
              Expanded(
                child: Text(
                  e.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: ink,
                  ),
                ),
              ),
              if (e.checked) ...[
                const SizedBox(width: AppSpacing.sm),
                AppIcon(AppIcons.check, size: AppIconSize.sm, color: t.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// HyperOS 体系菜单浮层：原版 MiuixListPopup 样式（surfaceContainer + 16dp 超椭圆 +
/// MiuixDropdownDefaults 内边距与字体 + MiuixHorizontalDivider 分组线）。
class _MiuixMenuPanel extends StatelessWidget {
  const _MiuixMenuPanel({
    super.key,
    required this.entries,
    required this.itemKeys,
    required this.hovered,
    required this.onSelect,
  });

  final List<AppMenuEntry> entries;
  final List<GlobalKey?> itemKeys;
  final int? hovered;
  final void Function(int) onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final mc = theme.colors;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: _kMenuWidth,
        decoration: ShapeDecoration(
          color: mc.surfaceContainer,
          shape: const MiuixSquircleBorder(
            cornerRadius: MiuixListPopupDefaults.cornerRadius,
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                if (entries[i].separatorBefore)
                  const Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: MiuixDropdownDefaults.insideHorizontalPadding,
                    ),
                    child: MiuixHorizontalDivider(),
                  ),
                _MiuixMenuItem(
                  key: itemKeys[i],
                  entry: entries[i],
                  isFirst: i == 0,
                  isLast: i == entries.length - 1,
                  hovered: hovered == i,
                  onTap: () => onSelect(i),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiuixMenuItem extends StatelessWidget {
  const _MiuixMenuItem({
    super.key,
    required this.entry,
    required this.isFirst,
    required this.isLast,
    required this.hovered,
    required this.onTap,
  });

  final AppMenuEntry entry;
  final bool isFirst;
  final bool isLast;
  final bool hovered;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final mc = theme.colors;
    final e = entry;
    final ink = e.danger
        ? mc.error
        : (e.checked ? mc.primary : mc.onSurfaceContainer);
    final iconTint = e.danger
        ? mc.error
        : (e.checked ? mc.primary : (e.iconColor ?? mc.onSurfaceContainer));
    final topPad = isFirst ? 16.0 : MiuixDropdownDefaults.middleVerticalPadding;
    final bottomPad = isLast
        ? 16.0
        : MiuixDropdownDefaults.middleVerticalPadding;
    return Semantics(
      button: true,
      label: e.label,
      child: MiuixPressable(
        onPressed: onTap,
        child: ColoredBox(
          color: hovered
              ? mc.onBackground.withValues(alpha: 0.06)
              : Colors.transparent,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              MiuixDropdownDefaults.insideHorizontalPadding,
              topPad,
              MiuixDropdownDefaults.insideHorizontalPadding,
              bottomPad,
            ),
            child: Row(
              children: [
                if (e.icon != null) ...[
                  AppIcon(e.icon!, size: 18, color: iconTint),
                  const SizedBox(width: MiuixDropdownDefaults.iconEndPadding),
                ],
                Expanded(
                  child: MiuixText(
                    e.label,
                    style: theme.textStyles.headline2,
                    fontWeight: FontWeight.w500,
                    color: ink,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (e.checked) ...[
                  const SizedBox(
                    width: MiuixDropdownDefaults.checkIconStartPadding,
                  ),
                  AppIcon(AppIcons.check, size: 16, color: mc.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
