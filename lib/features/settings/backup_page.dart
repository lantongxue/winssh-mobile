import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../native/mock/mock_native.dart';
import '../../state/hosts_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/share.dart';

/// 备份与恢复（§6.5）：.wspbak 与桌面端互认。
/// mock 引擎阶段明确提示不可用（不伪造容器格式）。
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

  bool get _enginePending => Native.instance is MockNativeApi;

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
      final result = await Native.instance.backup.export(password: password);
      await shareFile(result.path, text: 'backup.shareText'.tr);
    } on NativeUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on NativeException catch (e) {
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
      final backup = Native.instance.backup;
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
          } on NativeException catch (e) {
            error = e.message; // 密码错误或文件损坏：带回下一轮输入框
          }
        }
      } else {
        summary = await backup.inspect(path);
      }
      if (!mounted) return;
      final ok = await showAppConfirm(
        context,
        title: 'backup.restoreConfirmTitle'.tr,
        message: 'backup.restoreConfirmMessage'.trParams({
          'hosts': '${summary.hosts}',
          'credentials': '${summary.credentials}',
          'trusted': '${summary.trustedHosts}',
        }),
        confirmLabel: 'backup.restore'.tr,
        destructive: true,
      );
      if (!ok) return;
      await backup.restore(path, password: password);
      AppToast.success('backup.restored'.tr);
      await _reloadAfterRestore();
    } on NativeUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on NativeException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backup.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 整库恢复后刷新内存态：主机列表/收藏与全局设置（主题、终端字号等）都来自库。
  Future<void> _reloadAfterRestore() async {
    if (Get.isRegistered<HostsController>()) {
      await Get.find<HostsController>().load();
    }
    if (Get.isRegistered<SettingsController>()) {
      await Get.find<SettingsController>().load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppPage(
      title: 'backup.title'.tr,
      showBack: true,
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (_enginePending) ...[
            AppSurface(
              color: t.muted,
              bordered: false,
              child: Row(
                children: [
                  AppIcon(
                    AppIcons.info,
                    size: AppIconSize.sm,
                    color: t.mutedForeground,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      'backup.engineHint'.tr,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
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