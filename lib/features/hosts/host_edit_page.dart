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
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/sheet.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 主机编辑器（§5.2 / V2 §2.3）：校验内联、内嵌细线分组表单卡、私钥导入、删除二次确认。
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
    await Get.find<HostsController>().load();
    selectedGroupId.value = group.id;
  }

  Future<void> save(BuildContext context) async {
    if (!validate()) return;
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
      padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: t.mutedForeground,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _formCard(BuildContext context, List<Widget> rows) {
    final t = context.tokens;
    final kids = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      kids.add(rows[i]);
      if (i < rows.length - 1) {
        kids.add(Divider(height: 1, color: t.dividerHairline));
      }
    }
    final card = AppSolidScope(
      child: Material(
        color: t.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: t.cardBorder),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: kids,
          ),
        ),
      ),
    );
    final shadows = t.cardShadow;
    if (shadows == null) return card;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: shadows,
      ),
      child: card,
    );
  }

  Widget _formRow(Widget child, {EdgeInsetsGeometry? padding}) => Padding(
    padding:
        padding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    child: child,
  );

  void _pickGroup(BuildContext context, HostEditController c) {
    final groups = Get.find<HostsController>().groups;
    final t = context.tokens;
    showAppSheet<void>(
      context,
      title: 'edit.group'.tr,
      leadingIcon: AppIcons.folder,
      leadingIconColor: t.coral,
      child: Builder(
        builder: (sheetCtx) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final g in groups)
                AppListItem(
                  leading: AppIcon(AppIcons.folder, size: 17, color: t.coral),
                  title: g.name.isEmpty ? 'hosts.ungrouped'.tr : g.name,
                  selected: c.selectedGroupId.value == g.id,
                  trailing: c.selectedGroupId.value == g.id
                      ? AppIcon(AppIcons.check, size: 16, color: t.primary)
                      : null,
                  onTap: () {
                    c.selectedGroupId.value = g.id;
                    Navigator.of(sheetCtx).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _pickKey(BuildContext context, HostEditController c) {
    final t = context.tokens;
    showAppSheet<void>(
      context,
      title: 'edit.key'.tr,
      leadingIcon: AppIcons.key,
      leadingIconColor: t.teal,
      child: Builder(
        builder: (sheetCtx) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: c.credentials.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'edit.keyHint'.tr,
                        style: TextStyle(color: t.mutedForeground),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                        label: 'edit.importKey'.tr,
                        icon: AppIcons.upload,
                        size: AppButtonSize.sm,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          c.importKey();
                        },
                      ),
                    ],
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final cred in c.credentials)
                      AppListItem(
                        leading: AppIcon(
                          AppIcons.key,
                          size: 17,
                          color: t.teal,
                        ),
                        title: cred.name,
                        subtitle:
                            '${cred.algorithm} · ${cred.fingerprint.length > 16 ? cred.fingerprint.substring(0, 16) : cred.fingerprint}…',
                        selected: c.selectedKeyId.value == cred.id,
                        trailing: c.selectedKeyId.value == cred.id
                            ? AppIcon(
                                AppIcons.check,
                                size: 16,
                                color: t.primary,
                              )
                            : null,
                        onTap: () {
                          c.selectedKeyId.value = cred.id;
                          Navigator.of(sheetCtx).pop();
                        },
                      ),
                  ],
                ),
        ),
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
      centerTitle: true,
      bordered: true,
      actions: [
        Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Obx(
            () => AppButton(
              label: 'edit.save'.tr,
              size: AppButtonSize.sm,
              pill: true,
              loading: c.saving.value,
              onPressed: () => c.save(context),
            ),
          ),
        ),
        if (AppStyle.isClassic(context)) const SizedBox(width: AppSpacing.xs),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          _sectionLabel(context, 'edit.sectionBasic'.tr),
          _formCard(context, [
            _formRow(
              AppTextField(
                controller: c.nameCtrl,
                label: 'edit.name'.tr,
                hint: 'edit.nameHint'.tr,
                borderless: true,
              ),
            ),
            _formRow(
              Obx(() {
                final groups = Get.find<HostsController>().groups;
                final selectedId = c.selectedGroupId.value;
                HostGroup? current;
                for (final g in groups) {
                  if (g.id == selectedId) {
                    current = g;
                    break;
                  }
                }
                final groupLabel = current == null
                    ? 'edit.groupHint'.tr
                    : (current.name.isEmpty
                          ? 'hosts.ungrouped'.tr
                          : current.name);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'edit.group'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: t.mutedForeground,
                          ),
                        ),
                        const Spacer(),
                        Tooltip(
                          message: 'edit.newGroup'.tr,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => c.createGroup(context),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(
                                    AppIcons.folderPlus,
                                    size: 13,
                                    color: t.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'edit.newGroup'.tr,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: t.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _pickGroup(context, c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: t.coralSoft,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: t.coral.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(
                                      AppIcons.folder,
                                      size: 14,
                                      color: t.coral,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        groupLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: t.foreground,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AppIcon(
                              AppIcons.chevronRight,
                              size: 15,
                              color: t.mutedForeground,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ]),
          const SizedBox(height: AppSpacing.md),
          _sectionLabel(context, 'edit.sectionEndpoint'.tr),
          _formCard(context, [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _formRow(
                      Obx(
                        () => AppTextField(
                          controller: c.hostCtrl,
                          label: 'edit.host'.tr,
                          required: true,
                          hint: 'edit.hostHint'.tr,
                          error: c.errors['host'],
                          keyboardType: TextInputType.url,
                          borderless: true,
                          monospace: true,
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: t.dividerHairline),
                  SizedBox(
                    width: 88,
                    child: _formRow(
                      Obx(
                        () => AppTextField(
                          controller: c.portCtrl,
                          label: 'edit.port'.tr,
                          error: c.errors['port'],
                          keyboardType: TextInputType.number,
                          borderless: true,
                          monospace: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _formRow(
              Obx(
                () => AppTextField(
                  controller: c.userCtrl,
                  label: 'edit.user'.tr,
                  required: true,
                  hint: 'edit.userHint'.tr,
                  error: c.errors['user'],
                  borderless: true,
                  monospace: true,
                ),
              ),
            ),
          ]),
          const SizedBox(height: AppSpacing.md),
          _sectionLabel(context, 'edit.sectionAuth'.tr),
          _formCard(context, [
            _formRow(
              SizedBox(
                width: double.infinity,
                child: Obx(
                  () => AppSegmentedControl<String>(
                    value: c.authMethod.value,
                    segments: [
                      AppSegment(
                        value: 'password',
                        label: 'edit.authPassword'.tr,
                      ),
                      AppSegment(value: 'key', label: 'edit.authKey'.tr),
                    ],
                    onChanged: (v) => c.authMethod.value = v,
                  ),
                ),
              ),
            ),
            Obx(() {
              if (c.authMethod.value != 'key') {
                return _formRow(
                  AppTextField(
                    controller: c.passwordCtrl,
                    label: 'edit.password'.tr,
                    secure: true,
                    borderless: true,
                  ),
                );
              }
              CredentialEntry? selected;
              for (final cred in c.credentials) {
                if (cred.id == c.selectedKeyId.value) {
                  selected = cred;
                  break;
                }
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _formRow(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'edit.key'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: t.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Material(
                          color: t.recessed,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                            side: BorderSide(
                              color: c.errors['key'] != null
                                  ? t.destructive
                                  : t.cardBorder,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _pickKey(context, c),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: t.tealSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: AppIcon(
                                      AppIcons.key,
                                      size: 16,
                                      color: t.teal,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          selected?.name ?? 'edit.keyHint'.tr,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: selected != null
                                                ? t.foreground
                                                : t.mutedForeground,
                                          ),
                                        ),
                                        if (selected != null) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            '${selected.algorithm} · ${selected.fingerprint.length > 18 ? selected.fingerprint.substring(0, 18) : selected.fingerprint}…',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'JetBrains Mono',
                                              fontSize: 10.5,
                                              color: t.mutedForeground,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  AppIcon(
                                    AppIcons.chevronRight,
                                    size: 15,
                                    color: t.mutedForeground,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (c.errors['key'] != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            c.errors['key']!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: t.destructive,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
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
                      ],
                    ),
                  ),
                  Divider(height: 1, color: t.dividerHairline),
                  _formRow(
                    AppTextField(
                      controller: c.passphraseCtrl,
                      label: 'edit.passphrase'.tr,
                      hint: 'edit.passphraseHint'.tr,
                      secure: true,
                      borderless: true,
                    ),
                  ),
                ],
              );
            }),
          ]),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AppIcon(AppIcons.lock, size: 13, color: t.primary),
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
        ],
      ),
    );
  }
}
