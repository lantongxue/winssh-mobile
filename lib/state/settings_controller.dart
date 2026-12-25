import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../engine/api.dart';
import '../ui/style.dart';
import '../ui/terminal_schemes.dart';

/// 全局设置（§5.8）。键名沿用桌面端 + app.* 前缀（§6.2）。
class SettingsController extends GetxController {
  static const String kTheme = 'ui.theme';
  static const String kVisualStyle = 'app.visual_style';

  /// 视觉体系（§7.7）。静态 Rx：App 根（WinSshApp）在 SettingsController
  /// 实例注入前即可 Obx 监听重建主题；load()/setVisualStyle 更新它。
  /// 无存储键 → miuix（默认）。
  static final visualStyle = VisualStyle.miuix.obs;

  /// 全局终端配色（桌面端同键同语义：存方案 id 一个词，空串 = 默认档）。
  static const String kTerminalScheme = 'terminal.scheme';
  static const String kTerminalFontSize = 'app.terminal_font_size';
  static const String kScrollback = 'app.scrollback';
  static const String kBellHaptics = 'app.bell_haptics';
  static const String kKeepaliveSecs = 'app.keepalive_secs';
  static const String kPromptHosts = 'app.prompt_hosts';
  static const String kSidebarCollapsed = 'app.sidebar_collapsed';
  static const String kHostsViewMode = 'app.hosts_view_mode';
  static const String kTerminalMonitorStrip = 'app.terminal_monitor_strip';
  static const String kMonitorPauseBackground = 'app.monitor_pause_background';

  final themeMode = ThemeMode.system.obs;
  final terminalScheme = ''.obs;
  final terminalFontSize = 13.0.obs;
  final scrollback = 1000.obs;
  final bellHaptics = true.obs;
  final keepaliveSecs = 30.obs;
  final sidebarCollapsed = false.obs;
  final hostsGridView = false.obs;
  final terminalMonitorStrip = true.obs;
  final monitorPauseInBackground = true.obs;
  final loaded = false.obs;

  SettingsApi get _api => Engine.instance.settings;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    final theme = await _api.get(kTheme);
    themeMode.value = switch (theme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    visualStyle.value = switch (await _api.get(kVisualStyle)) {
      'classic' => VisualStyle.classic,
      'forui' => VisualStyle.forui,
      'miuix' => VisualStyle.miuix,
      _ => VisualStyle.miuix,
    };
    terminalScheme.value = TerminalSchemes.decode(
      await _api.get(kTerminalScheme) ?? '',
    );
    terminalFontSize.value =
        (double.tryParse(await _api.get(kTerminalFontSize) ?? '') ?? 13).clamp(
          10,
          20,
        );
    scrollback.value = int.tryParse(await _api.get(kScrollback) ?? '') ?? 1000;
    bellHaptics.value = (await _api.get(kBellHaptics)) != '0';
    keepaliveSecs.value =
        int.tryParse(await _api.get(kKeepaliveSecs) ?? '') ?? 30;
    sidebarCollapsed.value = (await _api.get(kSidebarCollapsed)) == '1';
    hostsGridView.value = (await _api.get(kHostsViewMode)) == 'grid';
    terminalMonitorStrip.value = (await _api.get(kTerminalMonitorStrip)) != '0';
    monitorPauseInBackground.value =
        (await _api.get(kMonitorPauseBackground)) != '0';
    loaded.value = true;
    Get.changeThemeMode(themeMode.value);
  }

  void setThemeMode(ThemeMode mode) {
    themeMode.value = mode;
    Get.changeThemeMode(mode);
    _api.set(kTheme, mode.name);
  }

  /// 视觉风格切换（§7.7）：即时生效（静态 Rx 驱动 App 根重建）+ 持久化。
  void setVisualStyle(VisualStyle style) {
    visualStyle.value = style;
    _api.set(kVisualStyle, style.name);
  }

  /// 换全局终端配色：即时生效 + 持久化。认不出的 id 一律当默认档（空串），
  /// 与桌面端 set_global 同语义。
  void setTerminalScheme(String id) {
    terminalScheme.value = TerminalSchemes.find(id)?.id ?? '';
    _api.set(kTerminalScheme, terminalScheme.value);
  }

  void setTerminalFontSize(double value) {
    terminalFontSize.value = value.clamp(10, 20);
    _api.set(kTerminalFontSize, terminalFontSize.value.toStringAsFixed(0));
  }

  void setScrollback(int value) {
    scrollback.value = value;
    _api.set(kScrollback, '$value');
  }

  void setBellHaptics(bool value) {
    bellHaptics.value = value;
    _api.set(kBellHaptics, value ? '1' : '0');
  }

  void setKeepaliveSecs(int value) {
    keepaliveSecs.value = value;
    _api.set(kKeepaliveSecs, '$value');
  }

  /// 常规壳侧栏收起（§4.1，FlClash NavigationSidebar 同交互）：即时 + 持久化。
  void setSidebarCollapsed(bool value) {
    sidebarCollapsed.value = value;
    _api.set(kSidebarCollapsed, value ? '1' : '0');
  }

  /// V3 主机面板视图形态（分组列表 ↔ 双列卡片网格）：即时 + 持久化。
  void setHostsGridView(bool grid) {
    hostsGridView.value = grid;
    _api.set(kHostsViewMode, grid ? 'grid' : 'list');
  }

  /// 终端顶部迷你性能监控条显隐：即时 + 持久化（默认开启）。
  void setTerminalMonitorStrip(bool visible) {
    terminalMonitorStrip.value = visible;
    _api.set(kTerminalMonitorStrip, visible ? '1' : '0');
  }

  /// App 切至后台时自动挂起性能采集以省电省流量（默认开启）。
  void setMonitorPauseInBackground(bool pause) {
    monitorPauseInBackground.value = pause;
    _api.set(kMonitorPauseBackground, pause ? '1' : '0');
  }
}
