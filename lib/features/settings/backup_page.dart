import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../native/mock/mock_native.dart';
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
  const BackupPage({super.key});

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
    setState(() => _busy = true);
    try {
      final result = await Native.instance.backup.export(
        password: _passwordCtrl.text.isEmpty ? null : _passwordCtrl.text,
      );
      await shareFile(result.path, text: 'backup.shareText'.tr);
    } on NativeUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } catch (_) {
      AppToast.error('backup.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final path = file.path;
    if (path == null) return;
    setState(() => _busy = true);
    try {
      final summary = await Native.instance.backup.inspect(path);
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
      await Native.instance.backup.restore(path);
      AppToast.success('backup.restored'.tr);
    } on NativeUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } catch (_) {
      AppToast.error('backup.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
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