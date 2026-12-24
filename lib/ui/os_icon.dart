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

/// V3 主机 OS / 协议徽标瓦片：
/// - SSH/SFTP 且有已知平台：渲染 `assets/icons/os/*.svg` + 克制 OS 语义底色；
/// - SSH/SFTP 无平台信息：渲染精密终端图标（在线着 teal / 空闲着 primary）；
/// - S3 对象存储：渲染琥珀色立方体（固定桶）/ 层叠（根模式全部桶）图标；
/// - EasyTier 组网：渲染天蓝/青绿地球图标；
/// - 桌面端只读协议（RDP / VNC 等）：渲染等宽缩写铭牌；
/// - 存在活跃会话时叠加柔和 teal 光环与右下角在线圆点。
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
    final parsedKind = HostKind.fromStrOrDefault(kind);
    final isEasyTier = parsedKind == HostKind.easyTier;
    final isS3 = parsedKind == HostKind.s3;
    final isWebdav = parsedKind == HostKind.webdav;
    final isFtp = parsedKind == HostKind.ftp;
    final osKey = connectable ? normalizeOsPlatform(platform) : null;
    final iconSize = (size * 0.48).clamp(13.0, 20.0);

    final BoxDecoration deco;
    final Widget inner;

    if (isEasyTier) {
      final accent = live ? t.teal : t.sky;
      deco = BoxDecoration(
        color: accent.withValues(alpha: t.isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: live ? t.tealRing : accent.withValues(alpha: 0.28),
          width: live ? 1.4 : 1.0,
        ),
      );
      inner = AppIcon(AppIcons.globe, size: iconSize, color: accent);
    } else if (isS3) {
      deco = BoxDecoration(
        color: t.warningSoft,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: t.warning.withValues(alpha: t.isDark ? 0.30 : 0.26),
        ),
      );
      inner = AppIcon(
        s3RootMode ? AppIcons.layers : AppIcons.hardDrive,
        size: iconSize,
        color: t.warning,
      );
    } else if (isWebdav) {
      deco = BoxDecoration(
        color: t.tealSoft,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: live
              ? t.tealRing
              : t.teal.withValues(alpha: t.isDark ? 0.30 : 0.26),
          width: live ? 1.4 : 1.0,
        ),
      );
      inner = AppIcon(AppIcons.cloud, size: iconSize, color: t.teal);
    } else if (isFtp) {
      deco = BoxDecoration(
        color: t.tealSoft,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: live
              ? t.tealRing
              : t.teal.withValues(alpha: t.isDark ? 0.30 : 0.26),
          width: live ? 1.4 : 1.0,
        ),
      );
      inner = AppIcon(AppIcons.folder, size: iconSize, color: t.teal);
    } else if (!connectable) {
      deco = BoxDecoration(
        color: t.well,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: t.cardBorder),
      );
      inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _kindTileLabel(kind),
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: size <= 32 ? 9 : 10,
              fontWeight: FontWeight.w700,
              color: t.mutedForeground,
              letterSpacing: 0.3,
            ),
          ),
        ),
      );
    } else if (osKey != null) {
      final palette = t.osStyle(osKey);
      deco = BoxDecoration(
        color: palette.bg,
        borderRadius: BorderRadius.circular(radius),
        border: live ? Border.all(color: t.tealRing, width: 1.4) : null,
      );
      inner = SvgPicture.asset(
        'assets/icons/os/$osKey.svg',
        width: iconSize,
        height: iconSize,
        colorFilter: ColorFilter.mode(palette.fg, BlendMode.srcIn),
      );
    } else {
      final accent = live ? t.teal : t.primary;
      deco = BoxDecoration(
        color: accent.withValues(alpha: t.isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: live ? t.tealRing : accent.withValues(alpha: 0.24),
          width: live ? 1.4 : 1.0,
        ),
      );
      inner = AppIcon(AppIcons.terminal, size: iconSize, color: accent);
    }

    final tile = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: deco,
      child: inner,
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

  static String _kindTileLabel(String raw) {
    return switch (HostKind.fromStrOrDefault(raw)) {
      HostKind.ssh => 'SSH',
      HostKind.sftp => 'SFTP',
      HostKind.ftp => 'FTP',
      HostKind.s3 => 'S3',
      HostKind.webdav => 'DAV',
      HostKind.vnc => 'VNC',
      HostKind.rdp => 'RDP',
      HostKind.telnet => 'TEL',
      HostKind.serial => 'SER',
      HostKind.easyTier => 'ET',
    };
  }
}

/// 折叠态机架摘要栏右侧的微型 OS / 协议预览图标（18×18）。
class OsPlatformMiniDot extends StatelessWidget {
  const OsPlatformMiniDot({
    super.key,
    required this.platform,
    required this.connectable,
    this.kind = 'ssh',
  });

  final String platform;
  final bool connectable;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final parsedKind = HostKind.fromStrOrDefault(kind);
    if (parsedKind == HostKind.s3) {
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.warningSoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: AppIcon(AppIcons.hardDrive, size: 10, color: t.warning),
      );
    }
    if (parsedKind == HostKind.webdav) {
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.tealSoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: AppIcon(AppIcons.cloud, size: 10, color: t.teal),
      );
    }
    if (parsedKind == HostKind.ftp) {
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.tealSoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: AppIcon(AppIcons.folder, size: 10, color: t.teal),
      );
    }
    if (parsedKind == HostKind.easyTier) {
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.skySoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: AppIcon(AppIcons.globe, size: 10, color: t.sky),
      );
    }
    final osKey = connectable ? normalizeOsPlatform(platform) : null;
    if (osKey != null) {
      final palette = t.osStyle(osKey);
      return Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: SvgPicture.asset(
          'assets/icons/os/$osKey.svg',
          width: 10,
          height: 10,
          colorFilter: ColorFilter.mode(palette.fg, BlendMode.srcIn),
        ),
      );
    }
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: connectable ? t.primaryContainer : t.well,
        borderRadius: BorderRadius.circular(6),
      ),
      child: AppIcon(
        connectable ? AppIcons.terminal : AppIcons.laptop,
        size: 10,
        color: connectable ? t.primary : t.mutedForeground,
      ),
    );
  }
}
