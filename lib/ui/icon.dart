import 'package:flutter/cupertino.dart';

import 'icons.dart';
import 'tokens.dart';

/// ui/Icon：原生 Cupertino 图标（双端同源图标字体）。
/// 页面/封装仍经 [AppIcons] 名字引用；此处单点映射到 CupertinoIcons。
/// 普通图标统一使用当前主题前景色。实心按钮等需要保证对比度的公共控件
/// 通过 [preserveColor] 显式保留按钮前景色。
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.name, {
    super.key,
    this.size = AppIconSize.md,
    this.color,
    this.preserveColor = false,
  });

  final String name;
  final double size;
  final Color? color;
  final bool preserveColor;

  static const Map<String, IconData> _cupertino = {
    // 导航 / dock
    AppIcons.server: CupertinoIcons.desktopcomputer,
    AppIcons.terminal: CupertinoIcons.chevron_left_slash_chevron_right,
    AppIcons.settings: CupertinoIcons.settings,
    AppIcons.chevronLeft: CupertinoIcons.chevron_left,
    AppIcons.chevronRight: CupertinoIcons.chevron_right,
    AppIcons.chevronDown: CupertinoIcons.chevron_down,
    AppIcons.chevronUp: CupertinoIcons.chevron_up,
    AppIcons.ellipsisVertical: CupertinoIcons.ellipsis_vertical,
    AppIcons.arrowUpDown: CupertinoIcons.arrow_up_arrow_down,
    AppIcons.sidebarLeft: CupertinoIcons.sidebar_left,
    AppIcons.sidebarRight: CupertinoIcons.sidebar_right,
    // 动作
    AppIcons.plus: CupertinoIcons.plus,
    AppIcons.search: CupertinoIcons.search,
    AppIcons.x: CupertinoIcons.xmark,
    AppIcons.check: CupertinoIcons.checkmark,
    AppIcons.pencil: CupertinoIcons.pencil,
    AppIcons.trash: CupertinoIcons.trash,
    AppIcons.copy: CupertinoIcons.doc_on_doc,
    AppIcons.share: CupertinoIcons.share,
    AppIcons.download: CupertinoIcons.arrow_down_circle,
    AppIcons.upload: CupertinoIcons.arrow_up_circle,
    AppIcons.refresh: CupertinoIcons.refresh,
    AppIcons.power: CupertinoIcons.power,
    AppIcons.paste: CupertinoIcons.doc_on_clipboard,
    AppIcons.externalLink: CupertinoIcons.arrow_up_right_square,
    AppIcons.eye: CupertinoIcons.eye,
    AppIcons.eyeOff: CupertinoIcons.eye_slash,
    // 文件 / 传输
    AppIcons.folder: CupertinoIcons.folder,
    AppIcons.folderOpen: CupertinoIcons.folder_open,
    AppIcons.folderPlus: CupertinoIcons.folder_badge_plus,
    AppIcons.file: CupertinoIcons.doc,
    AppIcons.fileText: CupertinoIcons.doc_text,
    AppIcons.filePlus: CupertinoIcons.doc_fill,
    AppIcons.image: CupertinoIcons.photo,
    AppIcons.link: CupertinoIcons.link,
    AppIcons.hardDrive: CupertinoIcons.cube_box,
    AppIcons.archive: CupertinoIcons.archivebox,
    AppIcons.arrowUp: CupertinoIcons.arrow_up,
    AppIcons.arrowDown: CupertinoIcons.arrow_down,
    AppIcons.arrowLeft: CupertinoIcons.arrow_left,
    AppIcons.arrowRight: CupertinoIcons.arrow_right,
    AppIcons.clock: CupertinoIcons.clock,
    // 状态 / 反馈
    AppIcons.circleCheck: CupertinoIcons.checkmark_circle,
    AppIcons.circleX: CupertinoIcons.xmark_circle,
    AppIcons.circleAlert: CupertinoIcons.exclamationmark_circle,
    AppIcons.triangleAlert: CupertinoIcons.exclamationmark_triangle,
    AppIcons.info: CupertinoIcons.info_circle,
    AppIcons.bell: CupertinoIcons.bell,
    AppIcons.wifi: CupertinoIcons.wifi,
    AppIcons.wifiOff: CupertinoIcons.wifi_slash,
    AppIcons.activity: CupertinoIcons.waveform,
    AppIcons.zap: CupertinoIcons.bolt,
    AppIcons.cpu: CupertinoIcons.square_grid_3x2,
    AppIcons.gauge: CupertinoIcons.gauge,
    AppIcons.pause: CupertinoIcons.pause,
    AppIcons.play: CupertinoIcons.play_arrow,
    AppIcons.minus: CupertinoIcons.minus,
    // 安全 / 设置
    AppIcons.shieldCheck: CupertinoIcons.checkmark_shield,
    AppIcons.shieldAlert: CupertinoIcons.exclamationmark_shield,
    AppIcons.key: CupertinoIcons.lock_shield,
    AppIcons.lock: CupertinoIcons.lock,
    AppIcons.fingerprint: CupertinoIcons.lock_circle,
    AppIcons.biometric: CupertinoIcons.viewfinder,
    AppIcons.backspace: CupertinoIcons.delete_left,
    AppIcons.sun: CupertinoIcons.sun_max,
    AppIcons.moon: CupertinoIcons.moon,
    AppIcons.monitor: CupertinoIcons.device_desktop,
    AppIcons.globe: CupertinoIcons.globe,
    AppIcons.type: CupertinoIcons.textformat,
    AppIcons.palette: CupertinoIcons.paintbrush,
    AppIcons.keyboard: CupertinoIcons.keyboard,
    AppIcons.sliders: CupertinoIcons.slider_horizontal_3,
    AppIcons.grid: CupertinoIcons.square_grid_2x2,
    AppIcons.list: CupertinoIcons.list_bullet,
    AppIcons.folderMove: CupertinoIcons.arrow_right_square,
    AppIcons.arrowUpRight: CupertinoIcons.arrow_up_right,
    AppIcons.laptop: CupertinoIcons.device_laptop,
    AppIcons.history: CupertinoIcons.clock_fill,
    AppIcons.layers: CupertinoIcons.square_stack_3d_up,
    AppIcons.cornerUpLeft: CupertinoIcons.arrow_turn_up_left,
    AppIcons.cloud: CupertinoIcons.cloud,
    // 主机/协议及设置项徽标实心字形
    AppIcons.layersFill: CupertinoIcons.square_stack_3d_up_fill,
    AppIcons.hardDriveFill: CupertinoIcons.cube_box_fill,
    AppIcons.cloudFill: CupertinoIcons.cloud_fill,
    AppIcons.folderFill: CupertinoIcons.folder_fill,
    AppIcons.meshFill: CupertinoIcons.circle_grid_hex_fill,
    AppIcons.terminalFill: CupertinoIcons.greaterthan_square_fill,
    AppIcons.displayFill: CupertinoIcons.tv_fill,
    AppIcons.remoteDesktopFill:
        CupertinoIcons.rectangle_fill_on_rectangle_fill,
    AppIcons.serialFill: CupertinoIcons.bolt_horizontal_fill,
    AppIcons.moonFill: CupertinoIcons.moon_stars_fill,
    AppIcons.paletteFill: CupertinoIcons.paintbrush_fill,
    AppIcons.bellFill: CupertinoIcons.bell_fill,
    AppIcons.keepaliveFill: CupertinoIcons.waveform_circle_fill,
    AppIcons.shieldCheckFill: CupertinoIcons.checkmark_shield_fill,
    AppIcons.keyFill: CupertinoIcons.lock_shield_fill,
    AppIcons.lockFill: CupertinoIcons.lock_fill,
    AppIcons.lockOpenFill: CupertinoIcons.lock_open_fill,
    AppIcons.lockCircleFill: CupertinoIcons.lock_circle_fill,
    AppIcons.biometricFill: CupertinoIcons.viewfinder_circle_fill,
    AppIcons.pinFill: CupertinoIcons.number_square_fill,
    AppIcons.patternFill: CupertinoIcons.circle_grid_3x3_fill,
    AppIcons.timerFill: CupertinoIcons.timer_fill,
    AppIcons.infoFill: CupertinoIcons.info_circle_fill,
    AppIcons.gridFill: CupertinoIcons.square_grid_2x2_fill,
    AppIcons.refreshFill: CupertinoIcons.arrow_2_circlepath_circle_fill,
    AppIcons.downloadFill: CupertinoIcons.arrow_down_circle_fill,
    AppIcons.fileFill: CupertinoIcons.doc_fill,
    AppIcons.fileTextFill: CupertinoIcons.doc_text_fill,
    AppIcons.externalLinkFill: CupertinoIcons.arrow_up_right_square_fill,
    AppIcons.linkFill: CupertinoIcons.link_circle_fill,
    AppIcons.compassFill: CupertinoIcons.compass_fill,
    AppIcons.archiveFill: CupertinoIcons.archivebox_fill,
    AppIcons.circleCheckFill: CupertinoIcons.checkmark_circle_fill,
    AppIcons.circleAlertFill: CupertinoIcons.exclamationmark_circle_fill,
    AppIcons.triangleAlertFill: CupertinoIcons.exclamationmark_triangle_fill,
  };

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final resolvedColor = preserveColor
        ? (color ?? IconTheme.of(context).color ?? t.foreground)
        : t.foreground;
    return Icon(
      _cupertino[name] ?? CupertinoIcons.question_circle,
      size: size,
      color: resolvedColor,
    );
  }
}
