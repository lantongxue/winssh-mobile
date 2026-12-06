import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/hosts_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/select.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 主机编辑器（§5.2）：校验内联、认证三分支、私钥导入、删除二次确认。
class HostEditController extends GetxController {
  final nameCtrl = TextEditingController();
  final hostCtrl = TextEditingController();
  final portCtrl = TextEditingController(text: '22');
  final userCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();
  final passphraseCtrl = TextEditingController();

  final authMethod = 'password'.obs; // password | key
  final selectedKeyId = RxnString();
  final credentials = <CredentialEntry>[].obs;
  final errors = <String, String>{}.obs;
  final saving = false.obs;
  final importing = false.obs;

  /// 当前选中的分组 id（RxnInt：null = 尚未初始化；0 = 未分组）。
  final selectedGroupId = RxnInt();

  HostRow? original;

  CredentialsApi get _credsApi => Engine.instance.credentials;
  HostsApi get _hostsApi => Engine.instance.hosts;

  @override
  void onInit() {
    super.onInit();
    final editId = Get.arguments as String?;
    if (editId != null) {
      original = Get.find<HostsController>().byId(editId);
    }
    final o = original;
    if (o != null) {
      nameCtrl.text = o.name;
      hostCtrl.text = o.hostname;
      portCtrl.text = '${o.port}';
      userCtrl.text = o.user;
      passwordCtrl.text = o.password;
      passphraseCtrl.text = o.keyPassphrase;
      authMethod.value = o.authMethod == 'key' ? 'key' : 'password';
      selectedGroupId.value = o.groupId;
    } else {
      // 新建：默认选中第一个分组（通常 Default）。
      final groups = Get.find<HostsController>().groups;
      selectedGroupId.value = groups.isEmpty ? 1 : groups.first.id;
    }
    loadCredentials();
  }

  Future<void> loadCredentials() async {
    credentials.assignAll(
      (await _credsApi.list()).where((c) => c.kind == 'private_key'),
    );
    // 编辑态：按 PEM 内容反查已导入密钥。
    final o = original;
    if (o != null && o.keyContent.isNotEmpty) {
      for (final c in credentials) {
        final pem = await _credsApi.getPem(c.id);
        if (pem == o.keyContent) {
          selectedKeyId.value = c.id;
          break;
        }
      }
    }
  }

  @override
  void onClose() {
    nameCtrl.dispose();
    hostCtrl.dispose();
    portCtrl.dispose();
    userCtrl.dispose();
    passwordCtrl.dispose();
    passphraseCtrl.dispose();
    super.onClose();
  }

  bool validate() {
    errors.clear();
    if (hostCtrl.text.trim().isEmpty) {
      errors['host'] = 'edit.hostRequired'.tr;
    }
    final port = int.tryParse(portCtrl.text.trim());
    if (port == null || port < 1 || port > 65535) {
      errors['port'] = 'edit.portInvalid'.tr;
    }
    if (userCtrl.text.trim().isEmpty) {
      errors['user'] = 'edit.userRequired'.tr;
    }
    if (authMethod.value == 'key' && selectedKeyId.value == null) {
      errors['key'] = 'edit.keyRequired'.tr;
    }
    return errors.isEmpty;
  }

  Future<void> importKey() async {
    importing.value = true;
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final pem = utf8.decode(bytes, allowMalformed: true);
      final imported = await _credsApi.importKey(file.name, pem);
      await loadCredentials();
      selectedKeyId.value = imported.id;
      AppToast.success(
        'edit.keyImported'.trParams({'algo': imported.algorithm}),
      );
    } on FormatException {
      AppToast.error('edit.keyInvalid'.tr);
    } catch (_) {
      AppToast.error('edit.keyInvalid'.tr);
    } finally {
      importing.value = false;
    }
  }

  /// 新建分组并选中。由 UI 的「新建分组」入口调用，名称校验内联。
  Future<void> createGroup(BuildContext context) async {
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
    if (name == null) return;
    final group = await _hostsApi.createGroup(name);
    // 刷新 HostsController 的分组列表，让选择器立即看到新分组。
    await Get.find<HostsController>().load();
    selectedGroupId.value = group.id;
  }

  Future<void> save(BuildContext context) async {
    if (!validate()) return;
    // 先捕获页面所在嵌套栈的 Navigator，异步落库后原栈 pop（Get.back()
    // 默认根栈会落空）。
    final nav = Navigator.maybeOf(context);
    saving.value = true;
    try {
      final method = authMethod.value;
      var keyContent = '';
      if (method == 'key' && selectedKeyId.value != null) {
        keyContent = await _credsApi.getPem(selectedKeyId.value!);
      }
      final row = HostRow(
        id: original?.id ?? '',
        groupId: selectedGroupId.value ?? original?.groupId ?? 1,
        name: nameCtrl.text.trim(),
        user: userCtrl.text.trim(),
        hostname: hostCtrl.text.trim(),
        port: int.parse(portCtrl.text.trim()),
        platform: original?.platform ?? '',
        kind: original?.kind ?? 'ssh',
        authMethod: method == 'key' ? 'key' : 'password',
        promptEveryTime: false,
        password: method == 'password' ? passwordCtrl.text : '',
        keyContent: keyContent,
        keyPassphrase: method == 'key' ? passphraseCtrl.text : '',
        tags: original?.tags ?? const [],
        sortOrder: original?.sortOrder ?? 0,
        favorites: original?.favorites ?? '',
        passthrough: original?.passthrough ?? const {},
      );
      final hosts = Get.find<HostsController>();
      if (original != null) {
        await hosts.updateHost(row);
      } else {
        await hosts.create(row);
      }
      AppToast.success('edit.saved'.tr);
      nav?.pop();
    } finally {
      saving.value = false;
    }
  }

  Future<void> delete(BuildContext context) async {
    final o = original;
    if (o == null) return;
    final nav = Navigator.maybeOf(context);
    final ok = await showAppConfirm(
      context,
      title: 'hosts.deleteTitle'.tr,
      message: 'hosts.deleteMessage'.trParams({'name': o.displayName}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    await Get.find<HostsController>().remove(o.id);
    AppToast.success('hosts.deleted'.tr);
    nav?.pop();
  }
}

class HostEditPage extends StatelessWidget {
  const HostEditPage({super.key});

  Widget _sectionLabel(BuildContext context, String label) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        bottom: AppSpacing.sm,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: t.mutedForeground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _sectionCard(BuildContext context, List<Widget> children) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<HostEditController>();
    final t = context.tokens;
    return AppPage(
      title: c.original != null ? 'edit.titleEdit'.tr : 'edit.titleNew'.tr,
      showBack: true,
      actions: [
        Obx(
          () => AppButton(
            label: 'edit.save'.tr,
            size: AppButtonSize.sm,
            loading: c.saving.value,
            onPressed: () => c.save(context),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
      ],
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          _sectionLabel(context, 'edit.sectionBasic'.tr),
          _sectionCard(context, [
            AppTextField(
              controller: c.nameCtrl,
              label: 'edit.name'.tr,
              hint: 'edit.nameHint'.tr,
            ),
            const SizedBox(height: AppSpacing.md),
            Obx(() {
              final groups = Get.find<HostsController>().groups;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: AppSelect<int>(
                      label: 'edit.group'.tr,
                      hint: 'edit.groupHint'.tr,
                      value: c.selectedGroupId.value,
                      options: [
                        for (final g in groups)
                          AppSelectOption(
                            value: g.id,
                            label: g.name.isEmpty
                                ? 'hosts.ungrouped'.tr
                                : g.name,
                            icon: AppIcons.folder,
                          ),
                      ],
                      onChanged: (v) => c.selectedGroupId.value = v,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AppField(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: t.muted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.border),
                      ),
                      child: AppIconButton(
                        icon: AppIcons.folderPlus,
                        size: 46,
                        color: t.coral,
                        tooltip: 'edit.newGroup'.tr,
                        onPressed: () => c.createGroup(context),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ]),
          const SizedBox(height: AppSpacing.lg),
          _sectionLabel(context, 'edit.sectionEndpoint'.tr),
          _sectionCard(context, [
            Obx(
              () => AppTextField(
                controller: c.hostCtrl,
                label: 'edit.host'.tr,
                required: true,
                hint: 'edit.hostHint'.tr,
                error: c.errors['host'],
                keyboardType: TextInputType.url,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 108,
                  child: Obx(
                    () => AppTextField(
                      controller: c.portCtrl,
                      label: 'edit.port'.tr,
                      error: c.errors['port'],
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Obx(
                    () => AppTextField(
                      controller: c.userCtrl,
                      label: 'edit.user'.tr,
                      required: true,
                      hint: 'edit.userHint'.tr,
                      error: c.errors['user'],
                    ),
                  ),
                ),
              ],
            ),
          ]),
          const SizedBox(height: AppSpacing.lg),
          _sectionLabel(context, 'edit.sectionAuth'.tr),
          _sectionCard(context, [
            SizedBox(
              width: double.infinity,
              child: Obx(
                () => AppSegmentedControl<String>(
                  value: c.authMethod.value,
                  segments: [
                    AppSegment(value: 'password', label: 'edit.authPassword'.tr),
                    AppSegment(value: 'key', label: 'edit.authKey'.tr),
                  ],
                  onChanged: (v) => c.authMethod.value = v,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Obx(() {
              switch (c.authMethod.value) {
                case 'key':
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSelect<String>(
                        label: 'edit.key'.tr,
                        hint: 'edit.keyHint'.tr,
                        value: c.selectedKeyId.value,
                        error: c.errors['key'],
                        options: [
                          for (final cred in c.credentials)
                            AppSelectOption(
                              value: cred.id,
                              label: cred.name,
                              subtitle:
                                  '${cred.algorithm} · ${cred.fingerprint.length > 16 ? cred.fingerprint.substring(0, 16) : cred.fingerprint}…',
                              icon: AppIcons.key,
                            ),
                        ],
                        onChanged: (v) => c.selectedKeyId.value = v,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Obx(
                        () => AppButton(
                          label: 'edit.importKey'.tr,
                          icon: AppIcons.upload,
                          variant: AppButtonVariant.secondary,
                          size: AppButtonSize.sm,
                          expanded: true,
                          loading: c.importing.value,
                          onPressed: c.importKey,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        controller: c.passphraseCtrl,
                        label: 'edit.passphrase'.tr,
                        hint: 'edit.passphraseHint'.tr,
                        secure: true,
                      ),
                    ],
                  );
                default:
                  return AppTextField(
                    controller: c.passwordCtrl,
                    label: 'edit.password'.tr,
                    secure: true,
                  );
              }
            }),
          ]),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AppIcon(
                    AppIcons.lock,
                    size: 13,
                    color: t.primary,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'edit.credsHint'.tr,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: t.mutedForeground,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (c.original != null) ...[
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'edit.deleteHost'.tr,
              icon: AppIcons.trash,
              variant: AppButtonVariant.danger,
              expanded: true,
              onPressed: () => c.delete(context),
            ),
          ],
          const SizedBox(height: AppSpacing.xxl),
        ],
      ),
    );
  }
}
