import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/easytier_controller.dart';
import '../../state/hosts_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/sheet.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// EasyTier 组网控制台页面（对齐桌面端面板 + V3 双视觉体系）。
///
/// 展示：
/// - 启停控制 + 运行状态 + 接入入口（SOCKS5 / TUN VPN）+ 虚拟 IPv4 + NAT / 版本；
/// - 对等节点列表（直连/中继、延迟 ms、丢包、收发流量、协议、代理子网、一键建 SSH）；
/// - 配置摘要 + 查看生成 TOML + 运行事件日志。
class EasyTierConsolePage extends StatelessWidget {
  const EasyTierConsolePage({super.key});

  void _copy(String text) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    AppToast.success('common.copied'.tr);
  }

  void _showTomlSheet(BuildContext context, HostRow host) {
    final t = context.tokens;
    String content;
    try {
      content = Engine.instance.easytier.buildTomlConfig(host);
    } catch (e) {
      content = '# Error: $e';
    }
    showAppSheet<void>(
      context,
      title: 'easytier.viewToml'.tr,
      leadingIcon: AppIcons.fileText,
      leadingIconColor: t.sky,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.recessed,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: t.cardBorder),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  content,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    height: 1.45,
                    color: t.foreground,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'common.copy'.tr,
            icon: AppIcons.copy,
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.sm,
            expanded: true,
            onPressed: () => _copy(content),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String label, {Widget? trailing}) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: t.mutedForeground,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context,
    Widget child, {
    EdgeInsetsGeometry? padding,
  }) {
    final t = context.tokens;
    final card = AppSolidScope(
      child: Material(
        color: t.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: t.cardBorder),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: padding == null
              ? child
              : Padding(padding: padding, child: child),
        ),
      ),
    );
    final shadows = t.cardShadow;
    if (shadows == null) return card;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: shadows,
      ),
      child: card,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hostId = Get.arguments as String? ?? '';
    final hosts = Get.find<HostsController>();
    final easytier = Get.find<EasyTierController>();
    final shell = Get.find<ShellController>();
    final t = context.tokens;

    return Obx(() {
      final host = hosts.byId(hostId);
      if (host == null) {
        return AppPage(
          title: 'easytier.title'.tr,
          showBack: true,
          centerTitle: true,
          bordered: true,
          body: Center(
            child: Text(
              'easytier.notFound'.tr,
              style: TextStyle(color: t.mutedForeground),
            ),
          ),
        );
      }

      final state = easytier.stateOf(host.id);
      final info = easytier.infoOf(host.id);
      final error = easytier.errorOf(host.id);
      final running = state == EasyTierRuntimeState.running;
      final busy = easytier.isBusy(host.id);
      final settings = host.easytierSettings;
      final isTun = settings.access == EasyTierAccess.tun;

      final (Color statusColor, String statusText) = switch (state) {
        EasyTierRuntimeState.running => (t.teal, 'easytier.statusRunning'.tr),
        EasyTierRuntimeState.starting => (t.warning, 'easytier.starting'.tr),
        EasyTierRuntimeState.stopping => (t.warning, 'easytier.stopping'.tr),
        EasyTierRuntimeState.error => (
          t.destructive,
          'easytier.statusError'.tr,
        ),
        EasyTierRuntimeState.stopped => (
          t.mutedForeground,
          'easytier.statusStopped'.tr,
        ),
      };

      final virtualIp = (info?.virtualIpv4.isNotEmpty == true)
          ? info!.virtualIpv4
          : (settings.ipv4.isNotEmpty ? settings.ipv4 : 'easytier.dhcp'.tr);
      final coreVersion =
          info?.myNode?.version ?? easytier.nativeVersion ?? '2.7.1';

      return AppPage(
        title: host.displayName,
        showBack: true,
        centerTitle: true,
        bordered: true,
        actions: [
          if (running)
            AppIconButton(
              icon: AppIcons.refresh,
              subtle: true,
              tooltip: 'common.refresh'.tr,
              onPressed: () => easytier.refreshAll(),
            ),
          if (running) const SizedBox(width: 6),
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.xs),
            child: AppIconButton(
              icon: AppIcons.pencil,
              subtle: true,
              tooltip: 'common.edit'.tr,
              onPressed: () => shell.openHostEdit(hostId: host.id),
            ),
          ),
        ],
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xxl,
          ),
          children: [
            if (!easytier.isNativeAvailable) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                decoration: BoxDecoration(
                  color: t.warningContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: t.warning.withValues(alpha: 0.35)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppIcon(
                      AppIcons.triangleAlert,
                      size: 16,
                      color: t.onWarningContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'easytier.nativeMissing'.tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: t.onWarningContainer,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Hero 状态与启停控制卡 ──
            _card(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: running ? t.tealSoft : t.skySoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: running
                                ? t.tealRing
                                : t.sky.withValues(alpha: 0.25),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: AppIcon(
                          AppIcons.globe,
                          size: 20,
                          color: running ? t.teal : t.sky,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppStatusDot(
                                      color: statusColor,
                                      size: 8,
                                      glow: running,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      statusText,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: t.foreground,
                                      ),
                                    ),
                                  ],
                                ),
                                AppBadge(
                                  label: isTun
                                      ? 'TUN VPN'
                                      : 'SOCKS5 :${settings.socks5Port}',
                                  tone: isTun
                                      ? AppBadgeTone.sky
                                      : AppBadgeTone.teal,
                                  monospace: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              host.hostname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 12,
                                color: t.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppButton(
                    label: running ? 'easytier.stop'.tr : 'easytier.start'.tr,
                    icon: AppIcons.power,
                    variant: running
                        ? AppButtonVariant.danger
                        : AppButtonVariant.primary,
                    expanded: true,
                    loading: busy,
                    onPressed: busy
                        ? null
                        : () async {
                            if (running) {
                              await easytier.stop(host.id);
                              AppToast.info('easytier.stopped'.tr);
                            } else {
                              final ok = await easytier.start(host);
                              if (ok) {
                                AppToast.success('easytier.started'.tr);
                              } else {
                                final msg = easytier.errorOf(host.id) ?? '';
                                AppToast.error(
                                  'easytier.startFailed'.trParams({
                                    'reason': msg,
                                  }),
                                );
                              }
                            }
                          },
                  ),
                  if (error != null && error.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: t.destructiveContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Text(
                        error,
                        style: TextStyle(
                          fontSize: 12,
                          color: t.onDestructiveContainer,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Divider(height: 1, color: t.dividerHairline),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      _MetricCell(
                        label: 'easytier.virtualIp'.tr,
                        value: virtualIp,
                        monospace: true,
                        onTap: info?.virtualIpOnly.isNotEmpty == true
                            ? () => _copy(info!.virtualIpOnly)
                            : null,
                      ),
                      _MetricCell(
                        label: isTun
                            ? 'easytier.tunInterface'.tr
                            : 'easytier.socks5Endpoint'.tr,
                        value: isTun
                            ? (info?.devName.isNotEmpty == true
                                  ? info!.devName
                                  : 'VPN')
                            : '127.0.0.1:${settings.socks5Port}',
                        monospace: true,
                        onTap: !isTun
                            ? () => _copy('127.0.0.1:${settings.socks5Port}')
                            : null,
                      ),
                      _MetricCell(
                        label: 'easytier.natType'.tr,
                        value: info?.myNode?.natType ?? '—',
                        monospace: true,
                      ),
                      _MetricCell(
                        label: 'easytier.coreVersion'.tr,
                        value: coreVersion,
                        monospace: true,
                      ),
                    ],
                  ),
                ],
              ),
              padding: const EdgeInsets.all(AppSpacing.lg),
            ),

            const SizedBox(height: AppSpacing.lg),

            // ── 对等节点列表 ──
            _sectionLabel(
              context,
              'easytier.peersTitle'.tr,
              trailing: running
                  ? AppBadge(
                      label: 'easytier.peersCount'.trParams({
                        'n': '${info?.peers.length ?? 0}',
                      }),
                      tone: AppBadgeTone.teal,
                      monospace: true,
                    )
                  : null,
            ),
            if (!running)
              _card(
                context,
                Row(
                  children: [
                    AppIcon(
                      AppIcons.wifiOff,
                      size: 16,
                      color: t.mutedForeground,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'easytier.peersEmptyStopped'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          color: t.mutedForeground,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(AppSpacing.lg),
              )
            else if (info == null || info.peers.isEmpty)
              _card(
                context,
                Row(
                  children: [
                    AppIcon(AppIcons.activity, size: 16, color: t.teal),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'easytier.peersEmptyWaiting'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          color: t.mutedForeground,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(AppSpacing.lg),
              )
            else
              _card(
                context,
                Column(
                  children: [
                    for (var i = 0; i < info.peers.length; i++) ...[
                      _PeerTile(
                        peer: info.peers[i],
                        onCopyIp: () => _copy(info.peers[i].ipOnly),
                        onCreateSsh: info.peers[i].ipOnly.isEmpty
                            ? null
                            : () => shell.openHostEdit(
                                preset: {
                                  'presetHost': info.peers[i].ipOnly,
                                  'presetName': info.peers[i].hostname,
                                  'presetEasyTierId': host.id,
                                },
                              ),
                      ),
                      if (i < info.peers.length - 1)
                        Divider(height: 1, color: t.dividerHairline),
                    ],
                  ],
                ),
              ),

            const SizedBox(height: AppSpacing.lg),

            // ── 配置摘要 ──
            _sectionLabel(
              context,
              'easytier.configSummary'.tr,
              trailing: GestureDetector(
                onTap: () => _showTomlSheet(context, host),
                child: Text(
                  'easytier.viewToml'.tr,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.primary,
                  ),
                ),
              ),
            ),
            _card(
              context,
              Column(
                children: [
                  _SummaryRow(
                    label: 'easytier.peers'.tr,
                    value: settings.peers.isEmpty
                        ? '—'
                        : settings.peers.join('\n'),
                    monospace: true,
                  ),
                  if (settings.proxyNetworks.isNotEmpty) ...[
                    Divider(height: 1, color: t.dividerHairline),
                    _SummaryRow(
                      label: 'easytier.proxyNetworks'.tr,
                      value: settings.proxyNetworks.join(', '),
                      monospace: true,
                    ),
                  ],
                  Divider(height: 1, color: t.dividerHairline),
                  _SummaryRow(
                    label: 'easytier.encryption'.tr,
                    value: settings.encryption ? 'ON' : 'OFF',
                    monospace: true,
                  ),
                  Divider(height: 1, color: t.dividerHairline),
                  _SummaryRow(
                    label: 'easytier.latencyFirst'.tr,
                    value: settings.latencyFirst ? 'ON' : 'OFF',
                    monospace: true,
                  ),
                  if (settings.listen) ...[
                    Divider(height: 1, color: t.dividerHairline),
                    _SummaryRow(
                      label: 'easytier.listenPort'.tr,
                      value: '${settings.listenPort}',
                      monospace: true,
                    ),
                  ],
                ],
              ),
            ),

            if (running && info != null) ...[
              const SizedBox(height: AppSpacing.lg),
              _sectionLabel(context, 'easytier.eventsTitle'.tr),
              _card(
                context,
                info.events.isEmpty
                    ? Text(
                        'easytier.eventsEmpty'.tr,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: t.mutedForeground,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final ev in info.events.reversed.take(20))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                ev,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 11,
                                  height: 1.4,
                                  color: t.mutedForeground,
                                ),
                              ),
                            ),
                        ],
                      ),
                padding: const EdgeInsets.all(12),
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.label,
    required this.value,
    this.monospace = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool monospace;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: t.mutedForeground)),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: monospace ? 'JetBrains Mono' : null,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: t.foreground,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              AppIcon(AppIcons.copy, size: 12, color: t.mutedForeground),
            ],
          ],
        ),
      ],
    );

    if (onTap == null) {
      return SizedBox(width: 148, child: content);
    }
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: onTap,
      child: SizedBox(width: 148, child: content),
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({
    required this.peer,
    required this.onCopyIp,
    this.onCreateSsh,
  });

  final EasyTierPeerInfo peer;
  final VoidCallback onCopyIp;
  final VoidCallback? onCreateSsh;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            peer.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: t.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        AppBadge(
                          label: peer.isDirect
                              ? 'easytier.direct'.tr
                              : 'easytier.relay'.trParams({
                                  'hops': '${peer.cost}',
                                }),
                          tone: peer.isDirect
                              ? AppBadgeTone.teal
                              : AppBadgeTone.warning,
                        ),
                      ],
                    ),
                    if (peer.ipv4.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: onCopyIp,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              peer.ipv4,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 11.5,
                                color: t.primary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            AppIcon(AppIcons.copy, size: 11, color: t.primary),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onCreateSsh != null)
                AppButton(
                  label: 'easytier.addSshHost'.tr,
                  icon: AppIcons.terminal,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  onPressed: onCreateSsh,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                '${peer.latencyMs.toStringAsFixed(1)} ms',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11,
                  color: t.mutedForeground,
                ),
              ),
              if (peer.tunnelProto.isNotEmpty)
                Text(
                  peer.tunnelProto.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11,
                    color: t.mutedForeground,
                  ),
                ),
              Text(
                '↓${Fmt.bytes(peer.rxBytes)}  ↑${Fmt.bytes(peer.txBytes)}',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11,
                  color: t.mutedForeground,
                ),
              ),
              if (peer.lossRate > 0)
                Text(
                  'loss ${(peer.lossRate * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11,
                    color: t.warning,
                  ),
                ),
            ],
          ),
          if (peer.proxyCidrs.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final cidr in peer.proxyCidrs)
                  AppBadge(
                    label: cidr,
                    tone: AppBadgeTone.sky,
                    monospace: true,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: t.mutedForeground),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontFamily: monospace ? 'JetBrains Mono' : null,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: t.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
