import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/tokens.dart';

/// 会话页（§5.7）：活跃置顶、断开保留供重连、显式关闭移除。
class SessionsPage extends StatelessWidget {
  const SessionsPage({super.key});

  static Color stateColor(BuildContext context, SessionState state) {
    final t = context.tokens;
    return switch (state) {
      SessionState.ready => t.success,
      SessionState.connecting ||
      SessionState.hostkey ||
      SessionState.auth => t.warning,
      SessionState.disconnected => t.mutedForeground,
      SessionState.failed => t.destructive,
    };
  }

  static String stateLabel(SessionState state) => switch (state) {
    SessionState.ready => 'session.stateReady'.tr,
    SessionState.connecting => 'session.stateConnecting'.tr,
    SessionState.hostkey => 'session.stateHostkey'.tr,
    SessionState.auth => 'session.stateAuth'.tr,
    SessionState.disconnected => 'session.stateDisconnected'.tr,
    SessionState.failed => 'session.stateFailed'.tr,
  };

  @override
  Widget build(BuildContext context) {
    final sessions = Get.find<SessionsController>();
    final shell = Get.find<ShellController>();
    return AppPage(
      title: 'sessions.title'.tr,
      large: true,
      body: Obx(() {
        if (sessions.entries.isEmpty) {
          return AppEmpty(
            icon: AppIcons.terminal,
            title: 'sessions.emptyTitle'.tr,
            message: 'sessions.emptyMessage'.tr,
          );
        }
        final list = sessions.entries.toList()
          ..sort((a, b) {
            final ra = a.state.value == SessionState.ready ? 0 : 1;
            final rb = b.state.value == SessionState.ready ? 0 : 1;
            if (ra != rb) return ra.compareTo(rb);
            return b.createdAt.compareTo(a.createdAt);
          });
        return ListView.separated(
          padding: EdgeInsets.only(
            top: AppSpacing.sm,
            // dock 净空：内容可滚到悬浮 dock 下方，resting 不遮。
            bottom: AppSpacing.lg + DockInsetScope.of(context),
          ),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Padding(
            padding: EdgeInsets.only(left: AppSpacing.lg),
            child: Divider(height: 1),
          ),
          itemBuilder: (context, i) {
            final e = list[i];
            final minutes = DateTime.now().difference(e.createdAt).inMinutes;
            return Obx(
              () => AppListItem(
                leading: AppStatusDot(
                  color: stateColor(context, e.state.value),
                  size: 10,
                ),
                title: e.host.displayName,
                subtitle:
                    '${e.host.user} · ${'sessions.duration'.trParams({'n': '$minutes'})} · ${stateLabel(e.state.value)}',
                onTap: () => shell.openSession(e.id),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (e.state.value == SessionState.ready)
                      AppButton(
                        label: 'sessions.disconnect'.tr,
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.sm,
                        onPressed: () => sessions.disconnect(e),
                      )
                    else
                      AppButton(
                        label: 'sessions.reconnect'.tr,
                        variant: AppButtonVariant.secondary,
                        size: AppButtonSize.sm,
                        onPressed: () => sessions.reconnect(e),
                      ),
                    AppIconButton(
                      icon: AppIcons.x,
                      size: 36,
                      iconSize: AppIconSize.sm,
                      tooltip: 'sessions.close'.tr,
                      onPressed: () => sessions.close(e),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
