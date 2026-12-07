import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/menu.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 私钥管理（§5.8 安全组）：查看指纹 / 重命名 / 删除 / 导入。
class KeysPage extends StatefulWidget {
  const KeysPage({super.key});

  @override
  State<KeysPage> createState() => _KeysPageState();
}

class _KeysPageState extends State<KeysPage> {
  List<CredentialEntry> _entries = [];
  bool _loading = true;

  CredentialsApi get _api => Engine.instance.credentials;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _api.list();
    if (!mounted) return;
    setState(() {
      _entries = list.where((c) => c.kind == 'private_key').toList();
      _loading = false;
    });
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final bytes = await file.readAsBytes();
    try {
      await _api.importKey(file.name, utf8.decode(bytes, allowMalformed: true));
      AppToast.success('keys.imported'.tr);
      await _load();
    } catch (_) {
      AppToast.error('edit.keyInvalid'.tr);
    }
  }

  Future<void> _rename(CredentialEntry e) async {
    final name = await showAppTextDialog(
      context,
      title: 'keys.rename'.tr,
      label: 'keys.name'.tr,
      initialValue: e.name,
      confirmLabel: 'common.save'.tr,
      validate: (v) => v.isEmpty ? 'keys.nameEmpty'.tr : null,
    );
    if (name == null || name == e.name) return;
    await _api.rename(e.id, name);
    await _load();
  }

  Future<void> _delete(CredentialEntry e) async {
    final ok = await showAppConfirm(
      context,
      title: 'keys.deleteTitle'.tr,
      message: 'keys.deleteMessage'.trParams({'name': e.name}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    await _api.remove(e.id);
    AppToast.success('keys.deleted'.tr);
    await _load();
  }

  void _menu(BuildContext context, CredentialEntry e) {
    final t = context.tokens;
    showAppMenu(context, [
      AppMenuEntry(
        id: 'rename',
        label: 'keys.rename'.tr,
        icon: AppIcons.pencil,
        iconColor: t.sky,
        onTap: () => _rename(e),
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'common.delete'.tr,
        icon: AppIcons.trash,
        danger: true,
        onTap: () => _delete(e),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppPage(
      title: 'keys.title'.tr,
      showBack: true,
      bordered: true,
      actions: [
        AppIconButton(
          icon: AppIcons.plus,
          subtle: true,
          tooltip: 'keys.import'.tr,
          onPressed: _import,
        ),
      ],
      body: _loading
          ? const Center(child: AppSpinner())
          : _entries.isEmpty
          ? AppEmpty(
              icon: AppIcons.key,
              title: 'keys.empty'.tr,
              message: 'keys.emptyMessage'.tr,
              actionLabel: 'keys.import'.tr,
              onAction: _import,
            )
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              children: [
                AppGroup(
                  children: [
                    for (final e in _entries)
                      Builder(
                        builder: (itemContext) => AppListItem(
                          leading: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: t.coralSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: AppIcon(
                              AppIcons.key,
                              size: 15,
                              color: t.coral,
                            ),
                          ),
                          title: e.name,
                          subtitleWidget: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.algorithm,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Text(
                                e.fingerprint,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontFamily: 'JetBrains Mono',
                                      fontSize: AppFontSize.caption,
                                    ),
                              ),
                            ],
                          ),
                          onTap: () => _menu(itemContext, e),
                          onLongPress: () => _menu(itemContext, e),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
