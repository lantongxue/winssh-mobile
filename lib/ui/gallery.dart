import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../state/settings_controller.dart';
import 'badge.dart';
import 'breadcrumb.dart';
import 'button.dart';
import 'chip.dart';
import 'dialog.dart';
import 'feedback.dart';
import 'field.dart';
import 'floating_dock.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'key_bar.dart';
import 'list_item.dart';
import 'menu.dart';
import 'page.dart';
import 'segmented.dart';
import 'select.dart';
import 'sheet.dart';
import 'sidebar_item.dart';
import 'slider.dart';
import 'style.dart';
import 'surface.dart';
import 'toggle.dart';
import 'tokens.dart';
import 'toast.dart';

/// ui Gallery 调试页（§7.5）：全组件 × 全变体 × 深浅色，评审用。
/// 仅开发构建入口（设置页 kDebugMode 分支）。
class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  final _textCtrl = TextEditingController(text: 'root@10.0.0.8');
  final _passwordCtrl = TextEditingController(text: 'hunter2');
  final _keyBar = KeyBarController();
  String _segment = 'a';
  String _chip = 'all';
  String? _selectValue = '1';
  bool _switch = true;
  bool _check = true;
  double _slider = 14;

  @override
  void dispose() {
    _textCtrl.dispose();
    _passwordCtrl.dispose();
    _keyBar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final settings = Get.find<SettingsController>();
    return AppPage(
      title: 'ui Gallery',
      showBack: true,
      actions: [
        // 视觉体系循环切换（§7.7）：classic → glass → miuix，全组件即时对照。
        Obx(
          () {
            final cur = SettingsController.visualStyle.value;
            final next = VisualStyle
                .values[(cur.index + 1) % VisualStyle.values.length];
            return AppIconButton(
              icon: switch (cur) {
                VisualStyle.classic => AppIcons.zap,
                VisualStyle.glass => AppIcons.grid,
                VisualStyle.miuix => AppIcons.layers,
              },
              tooltip: 'visual style (${cur.name})',
              onPressed: () => settings.setVisualStyle(next),
            );
          },
        ),
        Obx(
          () => AppIconButton(
            icon: settings.themeMode.value == ThemeMode.dark
                ? AppIcons.sun
                : AppIcons.moon,
            onPressed: () => settings.setThemeMode(
              settings.themeMode.value == ThemeMode.dark
                  ? ThemeMode.light
                  : ThemeMode.dark,
            ),
          ),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          _section(context, 'Tokens', _tokens(t)),
          _section(context, 'Button', _buttons()),
          _section(context, 'IconButton', _iconButtons()),
          _section(
            context,
            'Field / Input',
            Column(
              children: [
                AppTextField(
                  controller: _textCtrl,
                  label: '地址',
                  hint: '10.0.0.8',
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _passwordCtrl,
                  label: '密码',
                  secure: true,
                ),
                const SizedBox(height: AppSpacing.lg),
                const AppTextField(
                  label: '端口',
                  error: '端口须在 1–65535 之间',
                  hint: '22',
                ),
              ],
            ),
          ),
          _section(
            context,
            'Select',
            AppSelect<String>(
              label: '私钥',
              value: _selectValue,
              options: const [
                AppSelectOption(
                  value: '1',
                  label: 'id_ed25519',
                  subtitle: 'ED25519',
                  icon: AppIcons.key,
                ),
                AppSelectOption(value: '2', label: 'id_rsa', subtitle: 'RSA'),
              ],
              onChanged: (v) => setState(() => _selectValue = v),
            ),
          ),
          _section(
            context,
            'SegmentedControl',
            AppSegmentedControl<String>(
              value: _segment,
              segments: const [
                AppSegment(value: 'a', label: '密码'),
                AppSegment(value: 'b', label: '私钥'),
                AppSegment(value: 'c', label: '每次询问'),
              ],
              onChanged: (v) => setState(() => _segment = v),
            ),
          ),
          _section(
            context,
            'FilterChip',
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final (value, label) in const [
                  ('all', '全部 16'),
                  ('ssh', 'SSH'),
                  ('s3', 'S3'),
                  ('rdp', 'RDP'),
                ])
                  AppFilterChip(
                    label: label,
                    selected: _chip == value,
                    onTap: () => setState(() => _chip = value),
                  ),
              ],
            ),
          ),
          _section(
            context,
            'Switch / Checkbox / Slider',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppSwitch(
                      value: _switch,
                      onChanged: (v) => setState(() => _switch = v),
                    ),
                    const SizedBox(width: AppSpacing.xl),
                    AppCheckbox(
                      value: _check,
                      onChanged: (v) => setState(() => _check = v),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    const Text('保存密码'),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppSlider(
                  value: _slider,
                  min: 10,
                  max: 20,
                  divisions: 10,
                  label: '${_slider.round()}pt',
                  onChanged: (v) => setState(() => _slider = v),
                ),
              ],
            ),
          ),
          _section(
            context,
            'Badge / StatusDot',
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const AppBadge(label: 'success', tone: AppBadgeTone.success),
                const AppBadge(label: 'warning', tone: AppBadgeTone.warning),
                const AppBadge(label: 'muted'),
                const AppBadge(
                  label: 'destructive',
                  tone: AppBadgeTone.destructive,
                ),
                const AppBadge(label: 'primary', tone: AppBadgeTone.primary),
                AppStatusDot(color: t.success),
                AppStatusDot(color: t.warning),
                AppStatusDot(color: t.mutedForeground),
                AppStatusDot(color: t.destructive),
              ],
            ),
          ),
          _section(
            context,
            'ListItem',
            AppSurface(
              padding: EdgeInsets.zero,
              clip: true,
              child: Column(
                children: [
                  AppListItem(
                    title: 'prod-web-01',
                    subtitle: 'root@10.0.0.8:22 · 私钥',
                    onTap: () {},
                  ),
                  AppListItem(
                    title: 'staging-db',
                    subtitle: 'deploy@stg.example.com:22 · 密码',
                    selected: true,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
          _section(
            context,
            'Empty / Skeleton / Spinner / Progress',
            Column(
              children: [
                AppEmpty(
                  icon: AppIcons.server,
                  title: '还没有主机',
                  message: '点右上角 + 添加第一台服务器',
                  actionLabel: '添加主机',
                  onAction: () {},
                ),
                const AppSkeleton(height: 44),
                const SizedBox(height: AppSpacing.md),
                const Row(
                  children: [
                    AppSpinner(),
                    SizedBox(width: AppSpacing.lg),
                    Expanded(child: AppProgress(value: 0.62)),
                  ],
                ),
              ],
            ),
          ),
          _section(
            context,
            'KeyBar',
            KeyBar(
              controller: _keyBar,
              onSend: (_) {},
              onPaste: () {},
              onCollapse: () {},
            ),
          ),
          _section(
            context,
            'Breadcrumb',
            AppBreadcrumb(
              segments: const ['home', 'deploy', 'app'],
              onTap: (_) {},
            ),
          ),
          _section(
            context,
            'SidebarItem',
            Column(
              children: [
                SidebarItem(
                  icon: AppIcons.server,
                  label: '主机',
                  selected: true,
                  onTap: () {},
                ),
                SidebarItem(
                  icon: AppIcons.arrowUpDown,
                  label: '传输',
                  badge: const AppBadge(label: '2', tone: AppBadgeTone.warning),
                  onTap: () {},
                ),
              ],
            ),
          ),
          _section(
            context,
            'Overlays · Toast / Menu / Dialog / Sheet',
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                AppButton(
                  label: 'Toast',
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => AppToast.success('已连接到 prod-web-01'),
                ),
                AppButton(
                  label: 'Toast error',
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => AppToast.error('认证失败：密码错误'),
                ),
                Builder(
                  builder: (btnContext) => AppButton(
                    label: 'Menu',
                    size: AppButtonSize.sm,
                    variant: AppButtonVariant.secondary,
                    icon: AppIcons.ellipsisVertical,
                    onPressed: () => showAppMenu(btnContext, [
                      AppMenuEntry(
                        id: 'edit',
                        label: '编辑',
                        icon: AppIcons.pencil,
                        onTap: () => AppToast.info('编辑'),
                      ),
                      AppMenuEntry(
                        id: 'dup',
                        label: '复制',
                        icon: AppIcons.copy,
                        onTap: () => AppToast.info('复制'),
                      ),
                      AppMenuEntry(
                        id: 'del',
                        label: '删除',
                        icon: AppIcons.trash,
                        danger: true,
                        onTap: () => AppToast.error('删除'),
                      ),
                    ]),
                  ),
                ),
                AppButton(
                  label: 'Dialog',
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => showAppConfirm(
                    context,
                    title: '删除主机？',
                    message: 'prod-web-01 将被永久移除，此操作不可撤销。',
                    confirmLabel: '删除',
                    destructive: true,
                  ),
                ),
                AppButton(
                  label: 'Sheet',
                  size: AppButtonSize.sm,
                  variant: AppButtonVariant.secondary,
                  onPressed: () => showAppSheet<void>(
                    context,
                    title: '选择会话',
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppListItem(
                          title: 'prod-web-01',
                          subtitle: 'root@10.0.0.8:22',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        AppListItem(
                          title: 'staging-db',
                          subtitle: 'deploy@stg.example.com:22',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          _section(
            context,
            'FloatingDock',
            SizedBox(
              height: 200,
              child: FloatingDock(
                items: const [
                  FloatingDockItem(icon: AppIcons.server, label: '主机'),
                  FloatingDockItem(icon: AppIcons.terminal, label: '会话'),
                  FloatingDockItem(icon: AppIcons.settings, label: '设置'),
                ],
                index: 0,
                onTap: (_) {},
                body: Center(
                  child: Text(
                    'Glass surface dock preview',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }

  Widget _tokens(AppTokens t) {
    final swatches = <(String, Color)>[
      ('background', t.background),
      ('foreground', t.foreground),
      ('card', t.card),
      ('popover', t.popover),
      ('primary', t.primary),
      ('secondary', t.secondary),
      ('muted', t.muted),
      ('accent', t.accent),
      ('destructive', t.destructive),
      ('success', t.success),
      ('warning', t.warning),
      ('border', t.border),
      ('terminal-bg', t.terminalBg),
    ];
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final (name, color) in swatches)
          Container(
            width: 96,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: t.border),
            ),
            child: Text(
              name,
              style: TextStyle(
                fontSize: AppFontSize.caption,
                color: color.computeLuminance() > 0.5
                    ? t.foreground
                    : t.background,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buttons() {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        AppButton(label: 'Primary', onPressed: () {}),
        AppButton(
          label: 'Secondary',
          variant: AppButtonVariant.secondary,
          onPressed: () {},
        ),
        AppButton(
          label: 'Ghost',
          variant: AppButtonVariant.ghost,
          onPressed: () {},
        ),
        AppButton(
          label: 'Outline',
          variant: AppButtonVariant.outline,
          onPressed: () {},
        ),
        AppButton(
          label: 'Danger',
          variant: AppButtonVariant.danger,
          onPressed: () {},
        ),
        AppButton(label: 'Loading', loading: true, onPressed: () {}),
        const AppButton(label: 'Disabled', disabled: true),
        AppButton(
          label: 'Small',
          size: AppButtonSize.sm,
          icon: AppIcons.plus,
          onPressed: () {},
        ),
      ],
    );
  }

  Widget _iconButtons() {
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        AppIconButton(icon: AppIcons.plus, onPressed: () {}),
        AppIconButton(icon: AppIcons.search, onPressed: () {}),
        AppIconButton(icon: AppIcons.ellipsisVertical, onPressed: () {}),
        AppIconButton(icon: AppIcons.keyboard, onPressed: () {}),
        AppIconButton(
          icon: AppIcons.trash,
          color: context.tokens.destructive,
          onPressed: () {},
        ),
        const AppIconButton(icon: AppIcons.power),
      ],
    );
  }
}
