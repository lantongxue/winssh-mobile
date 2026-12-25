import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../domain/enums.dart';
import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

/// 将 `hosts.platform` 原始值归一到 `assets/icons/os/` 下的文件名键。
/// 返回 null 表示未记录或未知平台，由调用方回退到通用终端图标。
String? normalizeOsPlatform(String raw) {
  final p = raw.trim().toLowerCase();
  if (p.isEmpty) return null;
  if (p.contains('ubuntu')) return 'ubuntu';
  if (p.contains('debian')) return 'debian';
  if (p.contains('alpine')) return 'alpine';
  if (p.contains('rocky')) return 'rocky';
  if (p.contains('arch')) return 'arch';
  if (p.contains('centos')) return 'centos';
  if (p.contains('redhat') || p.contains('rhel')) return 'redhat';
  if (p.contains('macos') || p.contains('darwin') || p.contains('osx')) {
    return 'macos';
  }
  if (p.contains('win')) return 'windows';
  if (p.contains('linux')) return 'linux';
  return null;
}

/// 主机 / 协议徽标的统一视觉描述：
/// 所有类型共用同一套「无描边柔和语义底托 + 同色面性（实心）字形」设计语言，
/// 确保 OS 品牌标（SVG）与协议标（Cupertino 实心字形）在同一列中体量、色彩、边界一致。
final class _HostTileVisual {
  const _HostTileVisual({
    required this.fg,
    required this.bg,
    this.osAssetKey,
    this.iconName,
  });

  final Color fg;
  final Color bg;
  final String? osAssetKey;
  final String? iconName;

  static _HostTileVisual resolve(
    AppTokens t, {
    required String kind,
    required String platform,
    required bool connectable,
    required bool live,
    bool s3RootMode = false,
  }) {
    final parsedKind = HostKind.fromStrOrDefault(kind);
    switch (parsedKind) {
      case HostKind.easyTier:
        final tone = t.hostTileTone(live ? t.teal : t.sky);
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.meshFill,
        );
      case HostKind.s3:
        final tone = t.hostTileTone(t.warning);
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: s3RootMode ? AppIcons.layersFill : AppIcons.hardDriveFill,
        );
      case HostKind.webdav:
        final tone = t.hostTileTone(t.teal);
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.cloudFill,
        );
      case HostKind.ftp:
        final tone = t.hostTileTone(t.teal);
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.folderFill,
        );
      case HostKind.rdp:
        final tone = t.hostTileNeutral;
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.displayFill,
        );
      case HostKind.vnc:
        final tone = t.hostTileNeutral;
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.remoteDesktopFill,
        );
      case HostKind.telnet:
        final tone = t.hostTileNeutral;
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.terminalFill,
        );
      case HostKind.serial:
        final tone = t.hostTileNeutral;
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.serialFill,
        );
      case HostKind.ssh:
      case HostKind.sftp:
        final osKey = connectable ? normalizeOsPlatform(platform) : null;
        if (osKey != null) {
          final palette = t.osStyle(osKey);
          return _HostTileVisual(
            fg: palette.fg,
            bg: palette.bg,
            osAssetKey: osKey,
          );
        }
        final tone = t.hostTileTone(live ? t.teal : t.primary);
        return _HostTileVisual(
          fg: tone.fg,
          bg: tone.bg,
          iconName: AppIcons.terminalFill,
        );
    }
  }

  Widget buildGlyph({required double svgSize, required double iconSize}) {
    final key = osAssetKey;
    if (key != null) {
      return SvgPicture.asset(
        'assets/icons/os/$key.svg',
        width: svgSize,
        height: svgSize,
        colorFilter: ColorFilter.mode(fg, BlendMode.srcIn),
      );
    }
    return AppIcon(
      iconName ?? AppIcons.terminalFill,
      size: iconSize,
      color: fg,
      preserveColor: true,
    );
  }
}

/// V3 主机 OS / 协议徽标瓦片：
/// 统一「无描边柔和语义底托 + 同色面性实心图标」视觉语言；
/// - SSH/SFTP 且有已知平台：渲染 `assets/icons/os/*.svg` + OS 语义底色；
/// - SSH/SFTP 无平台信息：渲染实心终端图标（在线着 teal / 空闲着 primary）；
/// - S3 对象存储：渲染琥珀色实心立方体（固定桶）/ 实心层叠（根模式全部桶）；
/// - EasyTier 组网：渲染天蓝/青绿实心网状节点图标；
/// - WebDAV / FTP：渲染青绿实心云盘 / 实心文件夹图标；
/// - 桌面端只读协议（RDP / VNC / Telnet / Serial）：渲染中性石板色实心协议图标；
/// - 存在活跃会话时统一叠加柔和 teal 光环与右下角在线圆点。
class OsPlatformTile extends StatelessWidget {
  const OsPlatformTile({
    super.key,
    required this.kind,
    required this.platform,
    required this.connectable,
    required this.live,
    this.s3RootMode = false,
    this.size = 38,
    this.radius = 11,
  });

  final String kind;
  final String platform;
  final bool connectable;
  final bool live;
  final bool s3RootMode;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final visual = _HostTileVisual.resolve(
      t,
      kind: kind,
      platform: platform,
      connectable: connectable,
      live: live,
      s3RootMode: s3RootMode,
    );
    // OS SVG 占满 24×24 viewBox，Cupertino 字体字形带少量内边距；
    // 略微校准光学尺寸使两类面性字形视觉大小一致。
    final svgSize = (size * 0.47).clamp(13.0, 19.0);
    final iconSize = (size * 0.51).clamp(14.0, 21.0);

    final tile = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: visual.bg,
        borderRadius: BorderRadius.circular(radius),
        border: live ? Border.all(color: t.tealRing, width: 1.4) : null,
      ),
      child: visual.buildGlyph(svgSize: svgSize, iconSize: iconSize),
    );

    if (!live) return tile;
    final dotSize = size <= 32 ? 8.5 : 10.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          right: -2.5,
          bottom: -2.5,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: t.teal,
              shape: BoxShape.circle,
              border: Border.all(color: t.card, width: 1.8),
            ),
          ),
        ),
      ],
    );
  }
}

/// 折叠态机架摘要栏右侧的微型 OS / 协议预览图标（18×18）。
class OsPlatformMiniDot extends StatelessWidget {
  const OsPlatformMiniDot({
    super.key,
    required this.platform,
    required this.connectable,
    this.kind = 'ssh',
    this.s3RootMode = false,
  });

  final String platform;
  final bool connectable;
  final String kind;
  final bool s3RootMode;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final visual = _HostTileVisual.resolve(
      t,
      kind: kind,
      platform: platform,
      connectable: connectable,
      live: false,
      s3RootMode: s3RootMode,
    );
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: visual.bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: visual.buildGlyph(svgSize: 10, iconSize: 11),
    );
  }
}
