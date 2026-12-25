import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/hosts_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/field.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/sheet.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/share.dart';

/// 备份与恢复（§6.5）：.wspbak 与桌面端互认。
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.pickFile = FilePicker.pickFile});

  /// 文件选择 seam（测试注入）；默认系统 Picker（OS 层）。
  final Future<PlatformFile?> Function() pickFile;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final _passwordCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    // 引擎侧对口令做 trim：纯空白等同未设密码，走明文引导。
    final password = _passwordCtrl.text.trim().isEmpty
        ? null
        : _passwordCtrl.text;
    // 明文导出引导（§8）：备份含全部凭据，默认引导设置加密密码。
    if (password == null) {
      final ok = await showAppConfirm(
        context,
        title: 'backup.plaintextTitle'.tr,
        message: 'backup.plaintextMessage'.tr,
        confirmLabel: 'backup.exportAnyway'.tr,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final result = await Engine.instance.backup.export(password: password);
      await shareFile(result.path, text: 'backup.shareText'.tr);
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backup.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final file = await widget.pickFile();
    if (file == null) return;
    final path = file.path;
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final backup = Engine.instance.backup;
      String? password;
      BackupSummary summary;
      if (await backup.isEncrypted(path)) {
        // 加密备份：先取解密密码；错口令内联报错后重试（桌面端同语义）。
        String? error;
        while (true) {
          if (!mounted) return;
          final input = await showAppTextDialog(
            context,
            title: 'backup.decryptTitle'.tr,
            label: 'backup.decryptLabel'.tr,
            hint: 'backup.decryptHint'.tr,
            confirmLabel: 'backup.decryptConfirm'.tr,
            secure: true,
            initialError: error,
            validate: (v) => v.isEmpty ? 'backup.passwordEmpty'.tr : null,
          );
          if (input == null) return; // 取消导入
          try {
            summary = await backup.inspect(path, password: input);
            password = input;
            break;
          } on EngineException catch (e) {
            error = e.message; // 密码错误或文件损坏：带回下一轮输入框
          }
        }
      } else {
        summary = await backup.inspect(path);
      }
      if (!mounted) return;
      final ok = await _confirmRestoreSheet(file.name, summary);
      if (!ok) return;
      await backup.restore(path, password: password);
      AppToast.success('backup.restored'.tr);
      await _reloadAfterRestore();
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backup.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmRestoreSheet(
    String fileName,
    BackupSummary summary,
  ) async {
    final t = context.tokens;
    final message = 'backup.restoreConfirmMessage'.trParams({
      'hosts': '${summary.hosts}',
      'credentials': '${summary.credentials}',
      'trusted': '${summary.trustedHosts}',
    });
    final result = await showAppSheet<bool>(
      context,
      title: 'backup.restoreConfirmTitle'.tr,
      leading: AppIconTile(icon: AppIcons.archiveFill, color: t.primary),
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSolidScope(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: t.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppBadge(
                          label: summary.encrypted
                              ? 'AES-256-GCM'
                              : 'Plaintext',
                          tone: summary.encrypted
                              ? AppBadgeTone.teal
                              : AppBadgeTone.warning,
                          monospace: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: t.dividerHairline),
                    const SizedBox(height: 10),
                    Text(
                      message,
                      style: Theme.of(sheetCtx).textTheme.bodySmall?.copyWith(
                        color: t.mutedForeground,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'common.cancel'.tr,
                    variant: AppButtonVariant.secondary,
                    expanded: true,
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton(
                    label: 'backup.restore'.tr,
                    variant: AppButtonVariant.danger,
                    expanded: true,
                    onPressed: () => Navigator.of(sheetCtx).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return result ?? false;
  }

  /// 整库恢复后刷新内存态：主机列表/收藏与全局设置（主题、终端字号等）都来自库。
  ///
  /// 恢复本身已经成功、新库也已接上；这里只是刷新页面内存态，
  /// 失败不该反过来报「恢复失败」（重进页面会重新读）。
  Future<void> _reloadAfterRestore() async {
    try {
      if (Get.isRegistered<HostsController>()) {
        await Get.find<HostsController>().load();
      }
    } catch (_) {}
    try {
      if (Get.isRegistered<SettingsController>()) {
        await Get.find<SettingsController>().load();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'backup.title'.tr,
      subtitle: 'backup.engineHint'.tr,
      showBack: true,
      bordered: true,
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          AppSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'backup.export'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'backup.exportDesc'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _passwordCtrl,
                  label: 'backup.password'.tr,
                  hint: 'backup.passwordHint'.tr,
                  secure: true,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'backup.exportAction'.tr,
                  icon: AppIcons.download,
                  expanded: true,
                  loading: _busy,
                  onPressed: _export,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'backup.import'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'backup.importDesc'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton(
                  label: 'backup.importAction'.tr,
                  icon: AppIcons.upload,
                  variant: AppButtonVariant.secondary,
                  expanded: true,
                  loading: _busy,
                  onPressed: _import,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
