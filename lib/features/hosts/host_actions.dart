import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/easytier_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/icons.dart';
import '../../ui/menu.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'group_picker_sheet.dart';

/// 主机行上的认证方式副标题。与列表/菜单共用同一个口径。
String hostAuthLabel(HostRow h) {
  if (h.promptEveryTime) return 'hosts.authPrompt'.tr;
  if (h.authMethod == 'key') return 'hosts.authKey'.tr;
  return 'hosts.authPassword'.tr;
}

/// 主机行长按菜单（§5.1 / visual-v2 §2.2）：终端 / 仅 SFTP ─ 编辑 / 复制 ─ 删除。
///
/// 紧凑壳与平板侧栏共用，菜单内的动作语义只在这里定义一份。
/// [anchorRect] / [liftPreview] 由主机行传入：原地抬升目标卡片 + 锚定浮层。
Future<void> showHostMenu(
  BuildContext context,
  HostRow h, {
  Rect? anchorRect,
  Widget? liftPreview,
  BorderRadius? liftCorners,
}) async {
  final shell = Get.find<ShellController>();
  final easytier = Get.isRegistered<EasyTierController>()
      ? Get.find<EasyTierController>()
      : null;
  final etRunning = h.isEasyTier && (easytier?.isRunning(h.id) ?? false);
  final hasS3Session =
      h.isS3 &&
      Get.isRegistered<SessionsController>() &&
      Get.find<SessionsController>().hasActiveSessionForHost(h.id);
  final hasWebdavSession =
      h.isWebdav &&
      Get.isRegistered<SessionsController>() &&
      Get.find<SessionsController>().hasActiveSessionForHost(h.id);
  final hasFtpSession =
      h.isFtp &&
      Get.isRegistered<SessionsController>() &&
      Get.find<SessionsController>().hasActiveSessionForHost(h.id);
  final t = context.tokens;
  await showAppMenu(
    context,
    [
      if (h.isS3)
        AppMenuEntry(
          id: 's3_open',
          label: 's3.openBrowser'.tr,
          icon: AppIcons.hardDrive,
          iconColor: t.warning,
          onTap: () => shell.openS3(h.id),
        ),
      if (hasS3Session)
        AppMenuEntry(
          id: 's3_new_session',
          label: 's3.newSession'.tr,
          icon: AppIcons.plus,
          iconColor: t.warning,
          onTap: () => shell.openS3(h.id, createNew: true),
        ),
      if (h.isS3)
        AppMenuEntry(
          id: 's3_test',
          label: 's3.testConnection'.tr,
          icon: AppIcons.zap,
          iconColor: t.teal,
          onTap: () => testS3Host(h),
        ),
      if (h.isWebdav)
        AppMenuEntry(
          id: 'webdav_open',
          label: 'webdav.openBrowser'.tr,
          icon: AppIcons.cloud,
          iconColor: t.teal,
          onTap: () => shell.openWebdav(h.id),
        ),
      if (hasWebdavSession)
        AppMenuEntry(
          id: 'webdav_new_session',
          label: 'webdav.newSession'.tr,
          icon: AppIcons.plus,
          iconColor: t.teal,
          onTap: () => shell.openWebdav(h.id, createNew: true),
        ),
      if (h.isWebdav)
        AppMenuEntry(
          id: 'webdav_test',
          label: 'webdav.testConnection'.tr,
          icon: AppIcons.zap,
          iconColor: t.teal,
          onTap: () => testWebdavHost(h),
        ),
      if (h.isFtp)
        AppMenuEntry(
          id: 'ftp_open',
          label: 'ftp.openBrowser'.tr,
          icon: AppIcons.folder,
          iconColor: t.teal,
          onTap: () => shell.openFtp(h.id),
        ),
      if (hasFtpSession)
        AppMenuEntry(
          id: 'ftp_new_session',
          label: 'ftp.newSession'.tr,
          icon: AppIcons.plus,
          iconColor: t.teal,
          onTap: () => shell.openFtp(h.id, createNew: true),
        ),
      if (h.isFtp)
        AppMenuEntry(
          id: 'ftp_test',
          label: 'ftp.testConnection'.tr,
          icon: AppIcons.zap,
          iconColor: t.teal,
          onTap: () => testFtpHost(h),
        ),
      if (h.isEasyTier)
        AppMenuEntry(
          id: 'easytier_console',
          label: 'easytier.openConsole'.tr,
          icon: AppIcons.globe,
          iconColor: t.sky,
          onTap: () => shell.openEasyTier(h.id),
        ),
      if (h.isEasyTier && easytier != null)
        AppMenuEntry(
          id: 'easytier_toggle',
          label: etRunning ? 'easytier.stop'.tr : 'easytier.start'.tr,
          icon: AppIcons.power,
          iconColor: etRunning ? t.destructive : t.teal,
          onTap: () => toggleEasyTierHost(h),
        ),
      if (h.connectable)
        AppMenuEntry(
          id: 'connect',
          label: 'hosts.connect'.tr,
          icon: AppIcons.terminal,
          iconColor: t.teal,
          onTap: () => shell.connectHost(h),
        ),
      if (h.connectable)
        AppMenuEntry(
          id: 'monitor',
          label: 'monitor.open'.tr,
          icon: AppIcons.activity,
          iconColor: t.teal,
          onTap: () => shell.openHostMonitor(h),
        ),
      if (h.connectable)
        AppMenuEntry(
          id: 'sftp',
          label: 'hosts.sftpOnly'.tr,
          icon: AppIcons.folder,
          iconColor: t.coral,
          onTap: () async {
            try {
              final entry = await Get.find<SessionsController>().connect(h);
              shell.openSftp(entry.id);
            } on EngineException catch (e) {
              AppToast.error(e.message);
            }
          },
        ),
      AppMenuEntry(
        id: 'move_group',
        label: 'hosts.moveToGroup'.tr,
        icon: AppIcons.folderMove,
        iconColor: t.warning,
        separatorBefore: true,
        onTap: () => moveHostToGroup(context, h),
      ),
      AppMenuEntry(
        id: 'edit',
        label: 'hosts.editConfig'.tr,
        icon: AppIcons.pencil,
        iconColor: t.sky,
        onTap: () => shell.openHostEdit(hostId: h.id),
      ),
      AppMenuEntry(
        id: 'duplicate',
        label: 'hosts.duplicate'.tr,
        icon: AppIcons.copy,
        iconColor: t.mutedForeground,
        onTap: () async {
          await Get.find<HostsController>().create(
            h.copyWith(id: '', name: '${h.displayName} copy'),
          );
          AppToast.success('hosts.duplicated'.tr);
        },
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'hosts.deleteHost'.tr,
        icon: AppIcons.trash,
        danger: true,
        separatorBefore: true,
        onTap: () => confirmDeleteHost(context, h),
      ),
    ],
    anchorRect: anchorRect,
    liftPreview: liftPreview,
    liftCorners: liftCorners,
  );
}

/// 测试一台 S3 主机连通性并弹出结果提示。
Future<void> testS3Host(HostRow h) async {
  try {
    final res = await Engine.instance.s3.testConnection(h);
    if (res.bucket != null && res.bucket!.isNotEmpty) {
      AppToast.success(
        's3.testOkBucket'.trParams({
          'bucket': res.bucket!,
          'ms': '${res.latencyMs}',
        }),
      );
    } else {
      AppToast.success(
        's3.testOkBuckets'.trParams({
          'n': '${res.bucketCount ?? 0}',
          'ms': '${res.latencyMs}',
        }),
      );
    }
  } on EngineException catch (e) {
    AppToast.error(e.message);
  } catch (e) {
    AppToast.error('$e');
  }
}

/// 测试一台 WebDAV 主机连通性并弹出结果提示。
Future<void> testWebdavHost(HostRow h) async {
  try {
    final res = await Engine.instance.webdav.testConnection(h);
    final authText = res.anonymous
        ? 'webdav.authAnonymous'.tr
        : switch (res.detectedAuth) {
            WebdavAuthMode.digest => 'Digest',
            WebdavAuthMode.basic || WebdavAuthMode.auto => 'Basic',
          };
    AppToast.success(
      'webdav.testOk'.trParams({
        'auth': authText,
        'n': '${res.itemCount}',
        'ms': '${res.latencyMs}',
      }),
    );
  } on EngineException catch (e) {
    AppToast.error(e.message);
  } catch (e) {
    AppToast.error('$e');
  }
}

/// 测试一台 FTP/FTPS 主机连通性并弹出结果提示。
Future<void> testFtpHost(HostRow h) async {
  try {
    final res = await Engine.instance.ftp.testConnection(h);
    AppToast.success(
      'ftp.testOk'.trParams({
        'n': '${res.itemCount}',
        'ms': '${res.latencyMs}',
      }),
    );
  } on EngineException catch (e) {
    AppToast.error(e.message);
  } catch (e) {
    AppToast.error('$e');
  }
}

/// V3 长按快捷「移动至其他分组」：弹出同心分组选择器并即时归类。
Future<void> toggleEasyTierHost(HostRow h) async {
  if (!Get.isRegistered<EasyTierController>()) return;
  final easytier = Get.find<EasyTierController>();
  if (easytier.isRunning(h.id)) {
    await easytier.stop(h.id);
    AppToast.info('easytier.stopped'.tr);
  } else {
    final ok = await easytier.start(h);
    if (ok) {
      AppToast.success('easytier.started'.tr);
    } else {
      final msg = easytier.errorOf(h.id) ?? '';
      AppToast.error('easytier.startFailed'.trParams({'reason': msg}));
    }
  }
}

Future<void> moveHostToGroup(BuildContext context, HostRow h) async {
  final picked = await showGroupPickerSheet(
    context,
    selectedGroupId: h.groupId,
  );
  if (picked == null || picked == h.groupId) return;
  final hosts = Get.find<HostsController>();
  await hosts.updateHost(h.copyWith(groupId: picked));
  final rawName = hosts.groupNameOf(picked);
  final name = rawName.isEmpty ? 'hosts.ungrouped'.tr : rawName;
  AppToast.success('hosts.movedToGroup'.trParams({'name': name}));
}

Future<void> confirmDeleteHost(BuildContext context, HostRow h) async {
  final ok = await showAppConfirm(
    context,
    title: 'hosts.deleteTitle'.tr,
    message: 'hosts.deleteMessage'.trParams({'name': h.displayName}),
    confirmLabel: 'common.delete'.tr,
    destructive: true,
  );
  if (!ok) return;
  await Get.find<HostsController>().remove(h.id);
  AppToast.success('hosts.deleted'.tr);
}

/// 分组菜单（§5.1）：重命名 / 删除。「未分组」占位（id=-1）不显示菜单。
/// 删除时若组内有主机，确认框可选「同时删除组内主机」；默认分组同样可删
/// （主机迁到其余分组，唯一分组时只能连带删主机）。
void showGroupMenu(BuildContext context, HostGroup group) {
  if (group.id == -1) return;
  showAppMenu(context, [
    AppMenuEntry(
      id: 'rename',
      label: 'group.rename'.tr,
      icon: AppIcons.pencil,
      onTap: () => _renameGroup(context, group),
    ),
    AppMenuEntry(
      id: 'delete',
      label: 'common.delete'.tr,
      icon: AppIcons.trash,
      danger: true,
      onTap: () => _confirmDeleteGroup(context, group),
    ),
  ]);
}

/// 顶栏快捷新建分组对话框（V2）。
Future<HostGroup?> showCreateGroupDialog(BuildContext context) async {
  final name = await showAppTextDialog(
    context,
    title: 'edit.newGroup'.tr,
    label: 'edit.groupName'.tr,
    hint: 'edit.groupNameHint'.tr,
    confirmLabel: 'common.create'.tr,
    validate: (value) {
      if (value.isEmpty) return 'edit.groupNameEmpty'.tr;
      final groups = Get.find<HostsController>().groups;
      if (groups.any((g) => g.name.toLowerCase() == value.toLowerCase())) {
        return 'edit.groupNameExists'.tr;
      }
      return null;
    },
  );
  if (name == null) return null;
  final group = await Engine.instance.hosts.createGroup(name);
  await Get.find<HostsController>().load();
  return group;
}

Future<void> _renameGroup(BuildContext context, HostGroup group) async {
  final name = await showAppTextDialog(
    context,
    title: 'group.rename'.tr,
    label: 'edit.groupName'.tr,
    initialValue: group.name,
    hint: 'edit.groupNameHint'.tr,
    confirmLabel: 'common.save'.tr,
    validate: (value) {
      if (value.isEmpty) return 'edit.groupNameEmpty'.tr;
      final groups = Get.find<HostsController>().groups;
      if (groups.any(
        (g) => g.id != group.id && g.name.toLowerCase() == value.toLowerCase(),
      )) {
        return 'edit.groupNameExists'.tr;
      }
      return null;
    },
  );
  if (name == null) return;
  await Get.find<HostsController>().renameGroup(group.id, name);
  AppToast.success('group.renamed'.tr);
}

/// 删除分组确认框。组内有主机时提供「同时删除组内主机」勾选：
/// 勾选 → 分组与主机一起删（CASCADE）；未勾选 → 主机迁到其余分组。
/// 若这是唯一分组（无处可迁），则只能连带删主机，文案明确说明。
Future<void> _confirmDeleteGroup(BuildContext context, HostGroup group) async {
  final hosts = Get.find<HostsController>();
  final count = hosts.hosts.where((h) => h.groupId == group.id).length;
  // 还有其他分组时，未勾选可把主机迁过去；唯一分组时无处可迁。
  final hasOther = hosts.groups.any((g) => g.id != group.id);
  final forceDeleteHosts = count > 0 && !hasOther;
  final deleteHosts = (count > 0 && !forceDeleteHosts) ? false.obs : null;

  final ok = await showAppDialog<bool>(
    context,
    title: 'group.deleteTitle'.tr,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('group.deleteMessage'.trParams({'name': group.name})),
        if (forceDeleteHosts)
          Text('group.deleteOnlyGroupHosts'.trParams({'count': '$count'})),
        if (deleteHosts != null)
          Obx(
            () => AppCheckboxLabel(
              value: deleteHosts.value,
              label: 'group.deleteHosts'.trParams({'count': '$count'}),
              onChanged: (v) => deleteHosts.value = v,
            ),
          ),
      ],
    ),
    actions: [
      AppButton(
        label: 'common.cancel'.tr,
        variant: AppButtonVariant.ghost,
        size: AppButtonSize.sm,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      AppButton(
        label: 'common.delete'.tr,
        variant: AppButtonVariant.danger,
        size: AppButtonSize.sm,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  if (ok != true) return;
  await hosts.deleteGroup(
    group.id,
    deleteHosts: forceDeleteHosts || (deleteHosts?.value ?? false),
  );
  AppToast.success('group.deleted'.tr);
}
