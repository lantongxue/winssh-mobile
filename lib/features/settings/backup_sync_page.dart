import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../engine/mock/mock_native.dart';
import '../../state/hosts_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/menu.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/select.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// 备份同步（§6.5 P1）：WebDAV / S3 远程备份恢复，与桌面端同键
/// backup.config、同落点、同 .wspbak 容器。App 不做后台常驻，
/// 自动备份由回前台/到期触发（BackupSyncController）。
class BackupSyncPage extends StatefulWidget {
  const BackupSyncPage({super.key});

  @override
  State<BackupSyncPage> createState() => _BackupSyncPageState();
}

class _BackupSyncPageState extends State<BackupSyncPage> {
  final _webdavEndpoint = TextEditingController();
  final _webdavRoot = TextEditingController();
  final _webdavUser = TextEditingController();
  final _webdavPassword = TextEditingController();
  final _s3Endpoint = TextEditingController();
  final _s3Region = TextEditingController();
  final _s3Bucket = TextEditingController();
  final _s3Root = TextEditingController();
  final _s3AccessKey = TextEditingController();
  final _s3SecretKey = TextEditingController();
  final _encryptPassword = TextEditingController();

  /// 开关/选择类字段与上次备份状态（文本字段在控制器里）。
  BackupConfig _config = const BackupConfig();
  List<S3PresetInfo> _presets = const [];
  bool _loading = true;
  bool _busy = false;
  bool _listing = false;
  List<BackupRemoteFile>? _files;

  Timer? _saveDebounce;
  bool _dirty = false;

  bool get _enginePending => Engine.instance is MockEngineApi;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    // 离开页面时把未落库的表单改动写回（自动备份读的是库里的配置）。
    if (_dirty) unawaited(_persist());
    for (final c in [
      _webdavEndpoint, _webdavRoot, _webdavUser, _webdavPassword,
      _s3Endpoint, _s3Region, _s3Bucket, _s3Root, _s3AccessKey,
      _s3SecretKey, _encryptPassword,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ── 配置读写 ────────────────────────────────────────────────

  Future<void> _load() async {
    try {
      final api = Engine.instance.backupSync;
      final config = await api.configGet();
      final presets = await api.s3Presets();
      if (!mounted) return;
      setState(() {
        _config = config;
        _presets = presets;
        _fillControllers(config);
        _loading = false;
      });
    } on EngineUnavailableException {
      if (mounted) setState(() => _loading = false);
    } on EngineException catch (e) {
      AppToast.error(e.message);
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fillControllers(BackupConfig c) {
    _webdavEndpoint.text = c.webdav.endpoint;
    _webdavRoot.text = c.webdav.root;
    _webdavUser.text = c.webdav.username;
    _webdavPassword.text = c.webdav.password;
    _s3Endpoint.text = c.s3.endpoint;
    _s3Region.text = c.s3.region;
    _s3Bucket.text = c.s3.bucket;
    _s3Root.text = c.s3.root;
    _s3AccessKey.text = c.s3.accessKeyId;
    _s3SecretKey.text = c.s3.secretAccessKey;
    _encryptPassword.text = c.password;
  }

  /// 表单 → 配置（引擎侧对空白做 trim，这里先收拾干净）。
  BackupConfig _formConfig() => _config.copyWith(
    webdav: WebdavConfig(
      endpoint: _webdavEndpoint.text.trim(),
      root: _webdavRoot.text.trim(),
      username: _webdavUser.text.trim(),
      password: _webdavPassword.text.trim(),
    ),
    s3: _config.s3.copyWith(
      endpoint: _s3Endpoint.text.trim(),
      region: _s3Region.text.trim(),
      bucket: _s3Bucket.text.trim(),
      root: _s3Root.text.trim(),
      accessKeyId: _s3AccessKey.text.trim(),
      secretAccessKey: _s3SecretKey.text.trim(),
    ),
    password: _encryptPassword.text.trim(),
  );

  void _scheduleSave() {
    _dirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _persist);
  }

  Future<void> _persist() async {
    _saveDebounce?.cancel();
    _dirty = false;
    try {
      await Engine.instance.backupSync.configSet(_formConfig());
    } on EngineUnavailableException {
      // mock 阶段不落库，也不打扰。
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
    }
  }

  // ── 动作 ────────────────────────────────────────────────────

  Future<void> _test() async {
    setState(() => _busy = true);
    try {
      await Engine.instance.backupSync.test(_formConfig());
      AppToast.success('backupSync.testOk'.tr);
      await _loadFiles();
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupNow() async {
    final config = _formConfig();
    // 明文上传引导（§8）：备份含全部凭据，默认引导加密。
    if (!config.encrypt || config.password.isEmpty) {
      final ok = await showAppConfirm(
        context,
        title: 'backupSync.plaintextTitle'.tr,
        message: 'backupSync.plaintextMessage'.tr,
        confirmLabel: 'backupSync.uploadAnyway'.tr,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final api = Engine.instance.backupSync;
      final name = await api.backupNow(config);
      AppToast.success('backupSync.uploaded'.trParams({'name': name}));
      // 引擎已更新上次备份时间与状态，读回展示。
      final updated = await api.configGet();
      if (mounted) setState(() => _config = updated);
      await _loadFiles();
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadFiles() async {
    if (_listing) return;
    setState(() => _listing = true);
    try {
      final files = await Engine.instance.backupSync.list(_formConfig());
      if (mounted) setState(() => _files = files);
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
    } finally {
      if (mounted) setState(() => _listing = false);
    }
  }

  Future<void> _restore(BackupRemoteFile file) async {
    String? error;
    while (true) {
      if (!mounted) return;
      final password = await showAppDialog<String>(
        context,
        title: 'backupSync.restoreTitle'.tr,
        barrierDismissible: false,
        content: _RestoreDialogContent(initialError: error),
      );
      if (password == null || !mounted) return;
      setState(() => _busy = true);
      try {
        await Engine.instance.backupSync.restore(
          _formConfig(),
          file.name,
          password: password.isEmpty ? null : password,
        );
        AppToast.success('backupSync.restored'.tr);
        await _reloadAfterRestore();
        return;
      } on EngineException catch (e) {
        // 解密类错误带回密码输入框重试（引擎文案与桌面端同口径）；
        // 其余（网络/校验）直接 toast。
        if (e.message.contains('解密密码') || e.message.contains('解密失败')) {
          error = e.message;
          continue;
        }
        AppToast.error(e.message);
        return;
      } on EngineUnavailableException {
        AppToast.error('backup.engineRequired'.tr);
        return;
      } catch (_) {
        AppToast.error('backupSync.failed'.tr);
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete(BackupRemoteFile file) async {
    final ok = await showAppConfirm(
      context,
      title: 'backupSync.deleteTitle'.tr,
      message: 'backupSync.deleteMessage'.trParams({'name': file.name}),
      confirmLabel: 'backupSync.delete'.tr,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await Engine.instance.backupSync.delete(_formConfig(), file.name);
      AppToast.success('backupSync.deleted'.tr);
      await _loadFiles();
    } on EngineUnavailableException {
      AppToast.error('backup.engineRequired'.tr);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    } catch (_) {
      AppToast.error('backupSync.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 整库恢复后刷新内存态（与本地导入同口径）。
  Future<void> _reloadAfterRestore() async {
    if (Get.isRegistered<HostsController>()) {
      await Get.find<HostsController>().load();
    }
    if (Get.isRegistered<SettingsController>()) {
      await Get.find<SettingsController>().load();
    }
  }

  // ── 表单选项 ────────────────────────────────────────────────

  static const _intervalOptions = [30, 60, 360, 720, 1440];
  static const _retentionOptions = [3, 5, 10, 20, 50];

  String _intervalLabel(int mins) => mins >= 60 && mins % 60 == 0
      ? 'backupSync.hours'.trParams({'n': '${mins ~/ 60}'})
      : 'backupSync.minutes'.trParams({'n': '$mins'});

  /// 桌面端可能写入任意数值：不在档位里的当前值并入选项，照常展示。
  List<int> _merged(List<int> base, int current) {
    final values = [...base];
    if (!values.contains(current)) values.add(current);
    values.sort();
    return values;
  }

  void _applyPreset(String id) {
    final preset = _presets.where((p) => p.id == id).firstOrNull;
    setState(() {
      _config = _config.copyWith(
        s3: _config.s3.copyWith(
          preset: id,
          endpoint: preset?.defaultEndpoint ?? _config.s3.endpoint,
          region: preset?.defaultRegion ?? _config.s3.region,
          pathStyle: preset?.pathStyle ?? _config.s3.pathStyle,
        ),
      );
      if (preset != null) {
        _s3Endpoint.text = preset.defaultEndpoint;
        _s3Region.text = preset.defaultRegion;
      }
    });
    _dirty = true;
    unawaited(_persist());
  }

  // ── 视图 ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'backupSync.title'.tr,
      showBack: true,
      body: _loading
          ? const Center(child: AppSpinner())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                if (_enginePending) ...[
                  _hintBanner('backupSync.engineHint'.tr),
                  const SizedBox(height: AppSpacing.lg),
                ],
                _autoSection(context),
                const SizedBox(height: AppSpacing.lg),
                _storageSection(context),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'backupSync.test'.tr,
                        icon: AppIcons.activity,
                        variant: AppButtonVariant.secondary,
                        loading: _busy,
                        onPressed: _test,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton(
                        label: 'backupSync.now'.tr,
                        icon: AppIcons.upload,
                        loading: _busy,
                        onPressed: _backupNow,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                _cloudSection(context),
              ],
            ),
    );
  }

  Widget _hintBanner(String text) {
    final t = context.tokens;
    return AppSurface(
      color: t.muted,
      bordered: false,
      child: Row(
        children: [
          AppIcon(AppIcons.info, size: AppIconSize.sm, color: t.mutedForeground),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) =>
      Text(text, style: Theme.of(context).textTheme.titleSmall);

  Widget _switchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final t = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.bodyMedium),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: t.mutedForeground,
                  ),
                ),
            ],
          ),
        ),
        AppSwitch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _field(
    TextEditingController controller, {
    required String label,
    String? hint,
    bool secure = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppTextField(
        controller: controller,
        label: label,
        hint: hint,
        secure: secure,
        onChanged: (_) => _scheduleSave(),
      ),
    );
  }

  Widget _autoSection(BuildContext context) {
    final t = context.tokens;
    final status = _config.lastBackupStatus;
    final failed = status != null && status.startsWith('失败');
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _switchRow(
            title: 'backupSync.auto'.tr,
            subtitle: 'backupSync.autoDesc'.tr,
            value: _config.enabled,
            onChanged: (v) {
              setState(() => _config = _config.copyWith(enabled: v));
              _dirty = true;
              unawaited(_persist());
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSelect<int>(
            label: 'backupSync.interval'.tr,
            value: _config.intervalMins,
            options: [
              for (final mins in _merged(_intervalOptions, _config.intervalMins))
                AppSelectOption(value: mins, label: _intervalLabel(mins)),
            ],
            onChanged: (v) {
              setState(() => _config = _config.copyWith(intervalMins: v));
              _dirty = true;
              unawaited(_persist());
            },
          ),
          const SizedBox(height: AppSpacing.md),
          AppSelect<int>(
            label: 'backupSync.retention'.tr,
            value: _config.retentionCount,
            options: [
              for (final n in _merged(_retentionOptions, _config.retentionCount))
                AppSelectOption(
                  value: n,
                  label: 'backupSync.copies'.trParams({'n': '$n'}),
                ),
            ],
            onChanged: (v) {
              setState(() => _config = _config.copyWith(retentionCount: v));
              _dirty = true;
              unawaited(_persist());
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              AppIcon(
                failed ? AppIcons.circleAlert : AppIcons.circleCheck,
                size: AppIconSize.sm,
                color: failed ? t.destructive : t.mutedForeground,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _config.lastBackupAt == null
                          ? 'backupSync.never'.tr
                          : 'backupSync.lastAt'.trParams({
                              'time': _config.lastBackupAt!,
                            }),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (status != null)
                      Text(
                        status,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: failed ? t.destructive : t.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _storageSection(BuildContext context) {
    final s3 = _config.s3;
    final presetIds = _presets.map((p) => p.id).toList();
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, 'backupSync.storage'.tr),
          const SizedBox(height: AppSpacing.md),
          AppSegmentedControl<BackupProtocol>(
            value: _config.protocol,
            segments: const [
              AppSegment(value: BackupProtocol.webdav, label: 'WebDAV'),
              AppSegment(value: BackupProtocol.s3, label: 'S3'),
            ],
            onChanged: (v) {
              setState(() => _config = _config.copyWith(protocol: v));
              _dirty = true;
              unawaited(_persist());
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_config.protocol == BackupProtocol.webdav) ...[
            _field(
              _webdavEndpoint,
              label: 'backupSync.endpoint'.tr,
              hint: 'backupSync.endpointHint'.tr,
            ),
            _field(_webdavRoot, label: 'backupSync.root'.tr),
            _field(_webdavUser, label: 'backupSync.username'.tr),
            _field(
              _webdavPassword,
              label: 'backupSync.webdavPassword'.tr,
              secure: true,
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: AppSelect<String>(
                label: 'backupSync.s3Preset'.tr,
                value: s3.preset,
                options: [
                  for (final p in _presets)
                    AppSelectOption(value: p.id, label: p.name),
                  if (!presetIds.contains(s3.preset))
                    AppSelectOption(value: s3.preset, label: s3.preset),
                ],
                onChanged: _applyPreset,
              ),
            ),
            _field(
              _s3Endpoint,
              label: 'backupSync.s3Endpoint'.tr,
              hint: 'backupSync.s3EndpointHint'.tr,
            ),
            _field(
              _s3Region,
              label: 'backupSync.s3Region'.tr,
              hint: 'backupSync.s3RegionHint'.tr,
            ),
            _field(_s3Bucket, label: 'backupSync.s3Bucket'.tr),
            _field(_s3Root, label: 'backupSync.s3Root'.tr),
            _field(_s3AccessKey, label: 'backupSync.s3AccessKey'.tr),
            _field(
              _s3SecretKey,
              label: 'backupSync.s3SecretKey'.tr,
              secure: true,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: _switchRow(
                title: 'backupSync.pathStyle'.tr,
                subtitle: 'backupSync.pathStyleDesc'.tr,
                value: s3.pathStyle,
                onChanged: (v) {
                  setState(
                    () => _config = _config.copyWith(
                      s3: _config.s3.copyWith(pathStyle: v),
                    ),
                  );
                  _dirty = true;
                  unawaited(_persist());
                },
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Divider(height: 1, color: context.tokens.border),
          ),
          _switchRow(
            title: 'backupSync.encrypt'.tr,
            value: _config.encrypt,
            onChanged: (v) {
              setState(() => _config = _config.copyWith(encrypt: v));
              _dirty = true;
              unawaited(_persist());
            },
          ),
          if (_config.encrypt) ...[
            const SizedBox(height: AppSpacing.md),
            _field(
              _encryptPassword,
              label: 'backupSync.encryptPassword'.tr,
              hint: 'backupSync.encryptPasswordHint'.tr,
              secure: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _cloudSection(BuildContext context) {
    final t = context.tokens;
    final files = _files;
    return AppSurface(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: _sectionTitle(context, 'backupSync.cloud'.tr),
                ),
                if (_listing)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.sm),
                    child: AppSpinner(size: 18),
                  )
                else
                  AppIconButton(
                    icon: AppIcons.refresh,
                    size: 36,
                    iconSize: AppIconSize.sm,
                    tooltip: 'common.refresh'.tr,
                    onPressed: _loadFiles,
                  ),
              ],
            ),
          ),
          if (files == null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'backupSync.cloudHint'.tr,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: t.mutedForeground,
                ),
              ),
            )
          else if (files.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'backupSync.cloudEmpty'.tr,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: t.mutedForeground,
                ),
              ),
            )
          else
            for (final file in files)
              AppListItem(
                height: 60,
                leading: const AppIcon(AppIcons.archive),
                title: file.updatedAt ?? file.name,
                subtitle: file.name,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      Fmt.bytes(file.size),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Builder(
                      builder: (menuContext) => AppIconButton(
                        icon: AppIcons.ellipsisVertical,
                        size: 36,
                        iconSize: AppIconSize.sm,
                        tooltip: file.name,
                        onPressed: () => showAppMenu(menuContext, [
                          AppMenuEntry(
                            id: 'restore',
                            label: 'backupSync.restore'.tr,
                            icon: AppIcons.history,
                            onTap: () => _restore(file),
                          ),
                          AppMenuEntry(
                            id: 'delete',
                            label: 'backupSync.delete'.tr,
                            icon: AppIcons.trash,
                            danger: true,
                            onTap: () => _delete(file),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
                onTap: () => _restore(file),
              ),
        ],
      ),
    );
  }
}

/// 云端恢复对话框：整库覆盖警示 + 可选备份密码（明文副本留空）。
/// 解密失败时带错误重开（与本地导入的密码重试同语义）。
class _RestoreDialogContent extends StatefulWidget {
  const _RestoreDialogContent({this.initialError});

  final String? initialError;

  @override
  State<_RestoreDialogContent> createState() => _RestoreDialogContentState();
}

class _RestoreDialogContentState extends State<_RestoreDialogContent> {
  final _controller = TextEditingController();
  late String? _error = widget.initialError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'backupSync.restoreMessage'.tr,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.tokens.foreground,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          controller: _controller,
          label: 'backupSync.restorePassword'.tr,
          error: _error,
          secure: true,
          autofocus: true,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppButton(
              label: 'backupSync.restore'.tr,
              variant: AppButtonVariant.danger,
              size: AppButtonSize.sm,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}