import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../domain/models.dart';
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
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'group_picker_sheet.dart';

/// 主机编辑器（§5.2 / V2 §2.3 + EasyTier 组网支持）：
/// 支持 SSH/SFTP 主机（含代理网络选择）与 EasyTier 组网条目新建/编辑。
class HostEditController extends GetxController {
  // ── 通用字段 ──
  final nameCtrl = TextEditingController();
  final hostCtrl = TextEditingController(); // SSH 地址 或 EasyTier 网络名
  final portCtrl = TextEditingController(text: '22');
  final userCtrl = TextEditingController();
  final passwordCtrl = TextEditingController(); // SSH 密码 或 EasyTier 网络密钥
  final passphraseCtrl = TextEditingController();

  // ── SSH 代理字段 ──
  final proxyMode = ProxyMode.global.obs;
  final proxyNetwork = ''.obs; // ProxyMode.easyTier 目标 EasyTier host id/名称
  final proxyHostCtrl = TextEditingController();
  final proxyPortCtrl = TextEditingController(text: '1080');
  final proxyUserCtrl = TextEditingController();
  final proxyPassCtrl = TextEditingController();

  // ── EasyTier 组网专属字段 ──
  final etAccess = EasyTierAccess.socks5.obs;
  final etSocks5PortCtrl = TextEditingController(text: '11080');
  final etIpv4Ctrl = TextEditingController();
  final etNodeNameCtrl = TextEditingController();
  final etPeersCtrl = TextEditingController();
  final etProxyNetworksCtrl = TextEditingController();
  final etListen = false.obs;
  final etListenPortCtrl = TextEditingController(text: '11010');
  final etLatencyFirst = false.obs;
  final etEncryption = true.obs;

  /// 当前编辑类型：'ssh' | 'sftp' | 'easytier'。
  final kind = 'ssh'.obs;
  final authMethod = 'password'.obs; // password | key
  final selectedKeyId = RxnString();
  final credentials = <CredentialEntry>[].obs;
  final errors = <String, String>{}.obs;
  final saving = false.obs;
  final importing = false.obs;

  /// 当前选中的分组 id（RxnInt：null = 尚未初始化；0 = 未分组）。
  final selectedGroupId = RxnInt();

  HostRow? original;

  bool get isEasyTier => kind.value == 'easytier';

  CredentialsApi get _credsApi => Engine.instance.credentials;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    String? editId;
    Map<String, dynamic>? preset;
    if (args is String) {
      editId = args;
    } else if (args is Map<String, dynamic>) {
      editId = args['hostId'] as String?;
      preset = args;
    }

    if (editId != null && editId.isNotEmpty) {
      original = Get.find<HostsController>().byId(editId);
    }

    final o = original;
    if (o != null) {
      kind.value = o.kind;
      nameCtrl.text = o.name;
      hostCtrl.text = o.hostname;
      portCtrl.text = '${o.port}';
      userCtrl.text = o.user;
      passwordCtrl.text = o.password;
      passphraseCtrl.text = o.keyPassphrase;
      authMethod.value = o.authMethod == 'key' ? 'key' : 'password';
      selectedGroupId.value = o.groupId;

      // SSH 代理字段
      proxyMode.value = o.proxy.mode;
      proxyNetwork.value = o.proxy.network;
      proxyHostCtrl.text = o.proxy.config.host;
      proxyPortCtrl.text = '${o.proxy.config.port}';
      proxyUserCtrl.text = o.proxy.config.username;
      proxyPassCtrl.text = o.proxy.config.password;

      // EasyTier 配置字段
      final et = o.easytierSettings;
      etAccess.value = et.access;
      etSocks5PortCtrl.text = '${et.socks5Port}';
      etIpv4Ctrl.text = et.ipv4;
      etNodeNameCtrl.text = et.nodeName;
      etPeersCtrl.text = et.peers.join('\n');
      etProxyNetworksCtrl.text = et.proxyNetworks.join('\n');
      etListen.value = et.listen;
      etListenPortCtrl.text = '${et.listenPort}';
      etLatencyFirst.value = et.latencyFirst;
      etEncryption.value = et.encryption;
    } else {
      final groups = Get.find<HostsController>().groups;
      selectedGroupId.value = groups.isEmpty ? 1 : groups.first.id;
      if (preset != null) {
        if (preset['kind'] is String) {
          kind.value = preset['kind'] as String;
        }
        if (preset['presetHost'] is String) {
          hostCtrl.text = preset['presetHost'] as String;
        }
        if (preset['presetName'] is String) {
          nameCtrl.text = preset['presetName'] as String;
        }
        if (preset['presetEasyTierId'] is String &&
            (preset['presetEasyTierId'] as String).isNotEmpty) {
          proxyMode.value = ProxyMode.easyTier;
          proxyNetwork.value = preset['presetEasyTierId'] as String;
        }
      }
    }
    loadCredentials();
  }

  Future<void> loadCredentials() async {
    credentials.assignAll(
      (await _credsApi.list()).where((c) => c.kind == 'private_key'),
    );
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
    proxyHostCtrl.dispose();
    proxyPortCtrl.dispose();
    proxyUserCtrl.dispose();
    proxyPassCtrl.dispose();
    etSocks5PortCtrl.dispose();
    etIpv4Ctrl.dispose();
    etNodeNameCtrl.dispose();
    etPeersCtrl.dispose();
    etProxyNetworksCtrl.dispose();
    etListenPortCtrl.dispose();
    super.onClose();
  }

  void fillPublicEasyTierPeer() {
    final existing = _splitLines(etPeersCtrl.text);
    const defaultPeer = 'tcp://public.easytier.top:11010';
    if (!existing.contains(defaultPeer)) {
      existing.add(defaultPeer);
      etPeersCtrl.text = existing.join('\n');
    }
  }

  List<String> _splitLines(String raw) => raw
      .split(RegExp(r'[\n,;]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  static bool _isValidIpv4OrCidr(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return true;
    final parts = trimmed.split('/');
    if (parts.length > 2) return false;
    final addr = InternetAddress.tryParse(parts[0].trim());
    if (addr == null || addr.type != InternetAddressType.IPv4) return false;
    if (parts.length == 2) {
      final prefix = int.tryParse(parts[1].trim());
      if (prefix == null || prefix < 0 || prefix > 32) return false;
    }
    return true;
  }

  bool validate() {
    errors.clear();
    if (isEasyTier) {
      if (hostCtrl.text.trim().isEmpty) {
        errors['host'] = 'easytier.networkNameRequired'.tr;
      }
      if (etAccess.value == EasyTierAccess.socks5) {
        final p = int.tryParse(etSocks5PortCtrl.text.trim());
        if (p == null || p < 1 || p > 65535) {
          errors['socks5Port'] = 'edit.portInvalid'.tr;
        }
      }
      if (etListen.value) {
        final lp = int.tryParse(etListenPortCtrl.text.trim());
        if (lp == null || lp < 1 || lp > 65535) {
          errors['listenPort'] = 'edit.portInvalid'.tr;
        }
      }
      if (!_isValidIpv4OrCidr(etIpv4Ctrl.text)) {
        errors['etIpv4'] = 'easytier.ipv4Invalid'.tr;
      }
      return errors.isEmpty;
    }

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
    if (proxyMode.value == ProxyMode.custom) {
      if (proxyHostCtrl.text.trim().isEmpty) {
        errors['proxyHost'] = 'edit.hostRequired'.tr;
      }
      final pp = int.tryParse(proxyPortCtrl.text.trim());
      if (pp == null || pp < 1 || pp > 65535) {
        errors['proxyPort'] = 'edit.portInvalid'.tr;
      }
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

  HostProxy _buildHostProxy() {
    switch (proxyMode.value) {
      case ProxyMode.global:
        return HostProxy.defaultValue;
      case ProxyMode.disabled:
        return const HostProxy(mode: ProxyMode.disabled);
      case ProxyMode.easyTier:
        return HostProxy(
          mode: ProxyMode.easyTier,
          network: proxyNetwork.value.trim(),
        );
      case ProxyMode.custom:
        return HostProxy(
          mode: ProxyMode.custom,
          config: ProxyConfig(
            host: proxyHostCtrl.text.trim(),
            port: int.tryParse(proxyPortCtrl.text.trim()) ?? 1080,
            username: proxyUserCtrl.text.trim(),
            password: proxyPassCtrl.text,
          ),
        );
      case ProxyMode.clash:
        return HostProxy(
          mode: ProxyMode.clash,
          network: proxyNetwork.value.trim(),
        );
    }
  }

  EasyTierSettings _buildEasyTierSettings() {
    return EasyTierSettings(
      peers: _splitLines(etPeersCtrl.text),
      ipv4: etIpv4Ctrl.text.trim(),
      nodeName: etNodeNameCtrl.text.trim(),
      proxyNetworks: _splitLines(etProxyNetworksCtrl.text),
      access: etAccess.value,
      socks5Port: int.tryParse(etSocks5PortCtrl.text.trim()) ?? 11080,
      listen: etListen.value,
      listenPort: int.tryParse(etListenPortCtrl.text.trim()) ?? 11010,
      latencyFirst: etLatencyFirst.value,
      encryption: etEncryption.value,
    );
  }

  Future<void> save(BuildContext context) async {
    if (!validate()) return;
    final nav = Navigator.maybeOf(context);
    saving.value = true;
    try {
      final HostRow row;
      if (isEasyTier) {
        row = HostRow(
          id: original?.id ?? '',
          groupId: selectedGroupId.value ?? original?.groupId ?? 1,
          name: nameCtrl.text.trim(),
          user: '',
          hostname: hostCtrl.text.trim(),
          port: 0,
          platform: original?.platform ?? '',
          kind: 'easytier',
          authMethod: 'password',
          promptEveryTime: false,
          password: passwordCtrl.text,
          tags: original?.tags ?? const [],
          sortOrder: original?.sortOrder ?? 0,
          favorites: original?.favorites ?? '',
          terminalScheme: original?.terminalScheme ?? '',
          easytierSettings: _buildEasyTierSettings(),
          passthrough: original?.passthrough ?? const {},
        );
      } else {
        final method = authMethod.value;
        var keyContent = '';
        if (method == 'key' && selectedKeyId.value != null) {
          keyContent = await _credsApi.getPem(selectedKeyId.value!);
        }
        row = HostRow(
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
          terminalScheme: original?.terminalScheme ?? '',
          proxy: _buildHostProxy(),
          easytierSettings:
              original?.easytierSettings ?? const EasyTierSettings(),
          passthrough: original?.passthrough ?? const {},
        );
      }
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

  Future<void> _pickGroup(BuildContext context, HostEditController c) async {
    final picked = await showGroupPickerSheet(
      context,
      selectedGroupId: c.selectedGroupId.value,
    );
    if (picked != null) c.selectedGroupId.value = picked;
  }

  void _pickProxyMode(BuildContext context, HostEditController c) {
    final t = context.tokens;
    final options = <(ProxyMode, String, String?)>[
      (ProxyMode.global, 'edit.proxyGlobal'.tr, null),
      (ProxyMode.disabled, 'edit.proxyDisabled'.tr, null),
      (ProxyMode.easyTier, 'edit.proxyEasyTier'.tr, null),
      (ProxyMode.custom, 'edit.proxyCustom'.tr, null),
    ];
    showAppSheet<void>(
      context,
      title: 'edit.proxyMode'.tr,
      leadingIcon: AppIcons.globe,
      leadingIconColor: t.sky,
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              AppListItem(
                title: opt.$2,
                selected: c.proxyMode.value == opt.$1,
                trailing: c.proxyMode.value == opt.$1
                    ? AppIcon(AppIcons.check, size: 16, color: t.primary)
                    : null,
                onTap: () {
                  c.proxyMode.value = opt.$1;
                  if (opt.$1 == ProxyMode.easyTier &&
                      c.proxyNetwork.value.isEmpty) {
                    final etHosts = Get.find<HostsController>().easyTierHosts;
                    if (etHosts.isNotEmpty) {
                      c.proxyNetwork.value = etHosts.first.id;
                    }
                  }
                  Navigator.of(sheetCtx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  void _pickEasyTierNetwork(BuildContext context, HostEditController c) {
    final t = context.tokens;
    final etHosts = Get.find<HostsController>().easyTierHosts;
    showAppSheet<void>(
      context,
      title: 'edit.proxySelectNetwork'.tr,
      leadingIcon: AppIcons.globe,
      leadingIconColor: t.teal,
      child: Builder(
        builder: (sheetCtx) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: etHosts.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Text(
                    'edit.proxyNoEasyTier'.tr,
                    style: TextStyle(color: t.mutedForeground),
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final et in etHosts)
                      AppListItem(
                        leading: AppIcon(
                          AppIcons.globe,
                          size: 17,
                          color: t.teal,
                        ),
                        title: et.displayName,
                        subtitle:
                            '${et.hostname} · ${et.easytierSettings.access == EasyTierAccess.tun ? 'TUN' : 'SOCKS5 :${et.easytierSettings.socks5Port}'}',
                        selected:
                            c.proxyNetwork.value == et.id ||
                            c.proxyNetwork.value == et.hostname,
                        trailing:
                            (c.proxyNetwork.value == et.id ||
                                c.proxyNetwork.value == et.hostname)
                            ? AppIcon(
                                AppIcons.check,
                                size: 16,
                                color: t.primary,
                              )
                            : null,
                        onTap: () {
                          c.proxyNetwork.value = et.id;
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

  Widget _switchRow(
    BuildContext context, {
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final t = context.tokens;
    return _formRow(
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: t.foreground,
              ),
            ),
          ),
          AppSwitch(value: value, onChanged: onChanged),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    );
  }

  List<Widget> _buildEasyTierSections(
    BuildContext context,
    HostEditController c,
  ) {
    final t = context.tokens;
    return [
      _sectionLabel(context, 'easytier.sectionNetwork'.tr),
      _formCard(context, [
        _formRow(
          Obx(
            () => AppTextField(
              controller: c.hostCtrl,
              label: 'easytier.networkName'.tr,
              required: true,
              hint: 'easytier.networkNameHint'.tr,
              error: c.errors['host'],
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.passwordCtrl,
            label: 'easytier.networkSecret'.tr,
            hint: 'easytier.networkSecretHint'.tr,
            secure: true,
            borderless: true,
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 'easytier.sectionAccess'.tr),
      _formCard(context, [
        _formRow(
          SizedBox(
            width: double.infinity,
            child: Obx(
              () => AppSegmentedControl<EasyTierAccess>(
                value: c.etAccess.value,
                segments: [
                  AppSegment(
                    value: EasyTierAccess.socks5,
                    label: 'easytier.accessSocks5'.tr,
                  ),
                  AppSegment(
                    value: EasyTierAccess.tun,
                    label: 'easytier.accessTun'.tr,
                  ),
                ],
                onChanged: (v) => c.etAccess.value = v,
              ),
            ),
          ),
        ),
        Obx(() {
          if (c.etAccess.value == EasyTierAccess.socks5) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _formRow(
                  AppTextField(
                    controller: c.etSocks5PortCtrl,
                    label: 'easytier.socks5Port'.tr,
                    error: c.errors['socks5Port'],
                    keyboardType: TextInputType.number,
                    borderless: true,
                    monospace: true,
                  ),
                ),
                Divider(height: 1, color: t.dividerHairline),
                _formRow(
                  Text(
                    'easytier.accessSocks5Hint'.tr,
                    style: TextStyle(
                      fontSize: 12,
                      color: t.mutedForeground,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            );
          }
          return _formRow(
            Text(
              'easytier.accessTunHint'.tr,
              style: TextStyle(
                fontSize: 12,
                color: t.mutedForeground,
                height: 1.4,
              ),
            ),
          );
        }),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 'easytier.sectionNodes'.tr),
      _formCard(context, [
        _formRow(
          Obx(
            () => AppTextField(
              controller: c.etIpv4Ctrl,
              label: 'easytier.ipv4'.tr,
              hint: 'easytier.ipv4Hint'.tr,
              error: c.errors['etIpv4'],
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.etNodeNameCtrl,
            label: 'easytier.nodeName'.tr,
            hint: 'easytier.nodeNameHint'.tr,
            borderless: true,
            monospace: true,
          ),
        ),
        _formRow(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: c.etPeersCtrl,
                label: 'easytier.peers'.tr,
                hint: 'easytier.peersHint'.tr,
                maxLines: 3,
                borderless: true,
                monospace: true,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton(
                  label: 'easytier.fillPublicPeer'.tr,
                  icon: AppIcons.plus,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  onPressed: c.fillPublicEasyTierPeer,
                ),
              ),
            ],
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.etProxyNetworksCtrl,
            label: 'easytier.proxyNetworks'.tr,
            hint: 'easytier.proxyNetworksHint'.tr,
            maxLines: 2,
            borderless: true,
            monospace: true,
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 'easytier.sectionAdvanced'.tr),
      _formCard(context, [
        Obx(
          () => _switchRow(
            context,
            label: 'easytier.encryption'.tr,
            value: c.etEncryption.value,
            onChanged: (v) => c.etEncryption.value = v,
          ),
        ),
        Obx(
          () => _switchRow(
            context,
            label: 'easytier.latencyFirst'.tr,
            value: c.etLatencyFirst.value,
            onChanged: (v) => c.etLatencyFirst.value = v,
          ),
        ),
        Obx(
          () => Column(
            children: [
              _switchRow(
                context,
                label: 'easytier.listen'.tr,
                value: c.etListen.value,
                onChanged: (v) => c.etListen.value = v,
              ),
              if (c.etListen.value) ...[
                Divider(height: 1, color: t.dividerHairline),
                _formRow(
                  AppTextField(
                    controller: c.etListenPortCtrl,
                    label: 'easytier.listenPort'.tr,
                    error: c.errors['listenPort'],
                    keyboardType: TextInputType.number,
                    borderless: true,
                    monospace: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ]),
    ];
  }

  List<Widget> _buildSshSections(BuildContext context, HostEditController c) {
    final t = context.tokens;
    return [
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
      _sectionLabel(context, 'edit.sectionProxy'.tr),
      _formCard(context, [
        _formRow(
          Obx(() {
            final mode = c.proxyMode.value;
            final label = switch (mode) {
              ProxyMode.global => 'edit.proxyGlobal'.tr,
              ProxyMode.disabled => 'edit.proxyDisabled'.tr,
              ProxyMode.easyTier => 'edit.proxyEasyTier'.tr,
              ProxyMode.custom => 'edit.proxyCustom'.tr,
              ProxyMode.clash => 'Clash',
            };
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _pickProxyMode(context, c),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'edit.proxyMode'.tr,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: t.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.foreground,
                          ),
                        ),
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
            );
          }),
        ),
        Obx(() {
          if (c.proxyMode.value == ProxyMode.easyTier) {
            final etHosts = Get.find<HostsController>().easyTierHosts;
            HostRow? picked;
            for (final h in etHosts) {
              if (h.id == c.proxyNetwork.value ||
                  h.hostname == c.proxyNetwork.value) {
                picked = h;
                break;
              }
            }
            return Column(
              children: [
                Divider(height: 1, color: t.dividerHairline),
                _formRow(
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _pickEasyTierNetwork(context, c),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: t.tealSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: AppIcon(
                            AppIcons.globe,
                            size: 15,
                            color: t.teal,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'edit.proxySelectNetwork'.tr,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: t.mutedForeground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                picked?.displayName ??
                                    (c.proxyNetwork.value.isNotEmpty
                                        ? c.proxyNetwork.value
                                        : 'edit.proxyNoEasyTier'.tr),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: picked != null
                                      ? t.foreground
                                      : t.mutedForeground,
                                ),
                              ),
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
              ],
            );
          }

          if (c.proxyMode.value == ProxyMode.custom) {
            return Column(
              children: [
                Divider(height: 1, color: t.dividerHairline),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _formRow(
                          AppTextField(
                            controller: c.proxyHostCtrl,
                            label: 'edit.proxyHost'.tr,
                            hint: 'edit.proxyHostHint'.tr,
                            error: c.errors['proxyHost'],
                            borderless: true,
                            monospace: true,
                          ),
                        ),
                      ),
                      VerticalDivider(width: 1, color: t.dividerHairline),
                      SizedBox(
                        width: 88,
                        child: _formRow(
                          AppTextField(
                            controller: c.proxyPortCtrl,
                            label: 'edit.proxyPort'.tr,
                            error: c.errors['proxyPort'],
                            keyboardType: TextInputType.number,
                            borderless: true,
                            monospace: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.dividerHairline),
                _formRow(
                  AppTextField(
                    controller: c.proxyUserCtrl,
                    label: 'edit.proxyUser'.tr,
                    borderless: true,
                    monospace: true,
                  ),
                ),
                Divider(height: 1, color: t.dividerHairline),
                _formRow(
                  AppTextField(
                    controller: c.proxyPassCtrl,
                    label: 'edit.proxyPass'.tr,
                    secure: true,
                    borderless: true,
                  ),
                ),
              ],
            );
          }

          return const SizedBox.shrink();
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
    ];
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
          if (c.original == null) ...[
            Obx(
              () => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: SizedBox(
                  width: double.infinity,
                  child: AppSegmentedControl<String>(
                    value: c.isEasyTier ? 'easytier' : 'ssh',
                    segments: [
                      AppSegment(value: 'ssh', label: 'edit.kindSsh'.tr),
                      AppSegment(
                        value: 'easytier',
                        label: 'edit.kindEasyTier'.tr,
                      ),
                    ],
                    onChanged: (v) {
                      c.errors.clear();
                      c.kind.value = v;
                    },
                  ),
                ),
              ),
            ),
          ],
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
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _pickGroup(context, c),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'edit.group'.tr,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: t.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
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
                    ],
                  ),
                );
              }),
            ),
          ]),
          const SizedBox(height: AppSpacing.md),
          Obx(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: c.isEasyTier
                  ? _buildEasyTierSections(context, c)
                  : _buildSshSections(context, c),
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
