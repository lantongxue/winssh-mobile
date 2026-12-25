import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/s3.dart';
import '../../domain/webdav.dart';
import '../../engine/api.dart';
import '../../state/hosts_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/sheet.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/theme.dart';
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

  // ── S3 对象存储专属字段 ──
  final s3Preset = 'custom'.obs;
  final s3BucketCtrl = TextEditingController();
  final s3RegionCtrl = TextEditingController();
  final s3Addressing = S3Addressing.auto.obs;
  final s3EndpointText = ''.obs;
  final s3RegionText = ''.obs;
  final testingS3 = false.obs;
  final s3TestOk = RxnBool();
  final s3TestMessage = RxnString();

  // ── WebDAV 专属字段 ──
  final webdavAuth = WebdavAuthMode.auto.obs;
  final webdavRootCtrl = TextEditingController();
  final webdavAllowInvalidCerts = false.obs;
  final testingWebdav = false.obs;
  final webdavTestOk = RxnBool();
  final webdavTestMessage = RxnString();

  // ── FTP / FTPS 专属字段 ──
  final ftpSecurity = FtpSecurity.plain.obs;
  final testingFtp = false.obs;
  final ftpTestOk = RxnBool();
  final ftpTestMessage = RxnString();

  /// 当前编辑类型：'ssh' | 'sftp' | 'ftp' | 's3' | 'webdav' | 'easytier'。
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
  bool get isS3 => kind.value == 's3';
  bool get isWebdav => kind.value == 'webdav';
  bool get isFtp => kind.value == 'ftp';

  String? get inferredS3Region => inferS3Region(s3EndpointText.value);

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

      // S3 配置字段
      final s3 = o.s3Settings;
      s3Preset.value = s3.preset;
      s3BucketCtrl.text = s3.bucket;
      s3RegionCtrl.text = s3.region;
      s3Addressing.value = s3.addressing;

      // WebDAV 配置字段
      final wd = o.webdavSettings;
      webdavAuth.value = wd.auth;
      webdavRootCtrl.text = wd.root;
      webdavAllowInvalidCerts.value = wd.allowInvalidCerts;
      ftpSecurity.value = o.ftpSettings.security;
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
        if (kind.value == 'ftp' && portCtrl.text.trim() == '22') {
          portCtrl.text = '${ftpSecurity.value.defaultPort}';
        }
      }
    }
    s3EndpointText.value = hostCtrl.text;
    s3RegionText.value = s3RegionCtrl.text;
    hostCtrl.addListener(_onHostTextChanged);
    s3RegionCtrl.addListener(_onS3RegionChanged);
    loadCredentials();
  }

  void _onHostTextChanged() {
    s3EndpointText.value = hostCtrl.text;
  }

  void _onS3RegionChanged() {
    s3RegionText.value = s3RegionCtrl.text;
  }

  void applyS3Preset(String presetId) {
    final p = S3HostPreset.byId(presetId);
    s3Preset.value = p.id;
    if (p.defaultEndpoint.isNotEmpty) {
      hostCtrl.text = p.defaultEndpoint;
    }
    s3RegionCtrl.text = p.defaultRegion;
    s3Addressing.value = p.addressing;
    errors.remove('host');
    s3TestOk.value = null;
    s3TestMessage.value = null;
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
    hostCtrl.removeListener(_onHostTextChanged);
    s3RegionCtrl.removeListener(_onS3RegionChanged);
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
    s3BucketCtrl.dispose();
    s3RegionCtrl.dispose();
    webdavRootCtrl.dispose();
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
    if (isFtp) {
      if (hostCtrl.text.trim().isEmpty) {
        errors['host'] = 'ftp.endpointRequired'.tr;
      }
      final port = int.tryParse(portCtrl.text.trim());
      if (port == null || port < 1 || port > 65535) {
        errors['port'] = 'edit.portInvalid'.tr;
      }
      return errors.isEmpty;
    }
    if (isWebdav) {
      final rawEndpoint = hostCtrl.text.trim();
      if (rawEndpoint.isEmpty) {
        errors['host'] = 'webdav.endpointRequired'.tr;
      } else {
        try {
          parseWebdavEndpoint(rawEndpoint);
        } on FormatException {
          errors['host'] = 'webdav.endpointInvalid'.tr;
        }
      }
      return errors.isEmpty;
    }

    if (isS3) {
      final rawEndpoint = hostCtrl.text.trim();
      if (rawEndpoint.isEmpty) {
        errors['host'] = 's3.endpointRequired'.tr;
      } else {
        try {
          parseS3Endpoint(rawEndpoint, region: s3RegionCtrl.text.trim());
        } on FormatException {
          errors['host'] = 's3.endpointInvalid'.tr;
        }
      }
      final bucket = s3BucketCtrl.text.trim();
      if (bucket.isNotEmpty) {
        final valid =
            bucket.length >= 3 &&
            bucket.length <= 63 &&
            !bucket.contains('..') &&
            RegExp(r'^[a-z0-9][a-z0-9.-]+[a-z0-9]$').hasMatch(bucket);
        if (!valid) {
          errors['s3Bucket'] = 's3.bucketInvalid'.tr;
        }
      }
      return errors.isEmpty;
    }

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

  S3Settings _buildS3Settings() {
    return S3Settings(
      preset: s3Preset.value,
      bucket: s3BucketCtrl.text.trim(),
      region: s3RegionCtrl.text.trim(),
      addressing: s3Addressing.value,
    );
  }

  WebdavSettings _buildWebdavSettings() {
    return WebdavSettings(
      auth: webdavAuth.value,
      root: webdavRootCtrl.text.trim(),
      allowInvalidCerts: webdavAllowInvalidCerts.value,
    );
  }

  FtpSettings _buildFtpSettings() => FtpSettings(security: ftpSecurity.value);

  HostRow _buildFtpRow() {
    return HostRow(
      id: original?.id ?? '',
      groupId: selectedGroupId.value ?? original?.groupId ?? 1,
      name: nameCtrl.text.trim(),
      user: userCtrl.text.trim(),
      hostname: hostCtrl.text.trim(),
      port: int.tryParse(portCtrl.text.trim()) ?? ftpSecurity.value.defaultPort,
      platform: original?.platform ?? '',
      kind: 'ftp',
      authMethod: 'password',
      promptEveryTime: false,
      password: passwordCtrl.text,
      tags: original?.tags ?? const [],
      sortOrder: original?.sortOrder ?? 0,
      favorites: original?.favorites ?? '',
      terminalScheme: original?.terminalScheme ?? '',
      ftpSettings: _buildFtpSettings(),
      s3Settings: original?.s3Settings ?? const S3Settings(),
      webdavSettings: original?.webdavSettings ?? const WebdavSettings(),
      passthrough: original?.passthrough ?? const {},
    );
  }

  Future<void> testFtpConnection() async {
    if (!validate()) return;
    testingFtp.value = true;
    ftpTestOk.value = null;
    ftpTestMessage.value = null;
    try {
      final res = await Engine.instance.ftp.testConnection(_buildFtpRow());
      ftpTestOk.value = true;
      ftpTestMessage.value = 'ftp.testOk'.trParams({
        'n': '${res.itemCount}',
        'ms': '${res.latencyMs}',
      });
    } on EngineException catch (e) {
      ftpTestOk.value = false;
      ftpTestMessage.value = e.message;
    } catch (e) {
      ftpTestOk.value = false;
      ftpTestMessage.value = '$e';
    } finally {
      testingFtp.value = false;
    }
  }

  HostRow _buildWebdavRow() {
    return HostRow(
      id: original?.id ?? '',
      groupId: selectedGroupId.value ?? original?.groupId ?? 1,
      name: nameCtrl.text.trim(),
      user: userCtrl.text.trim(),
      hostname: hostCtrl.text.trim(),
      port: 0,
      platform: original?.platform ?? '',
      kind: 'webdav',
      authMethod: 'password',
      promptEveryTime: false,
      password: passwordCtrl.text,
      tags: original?.tags ?? const [],
      sortOrder: original?.sortOrder ?? 0,
      favorites: original?.favorites ?? '',
      terminalScheme: original?.terminalScheme ?? '',
      s3Settings: original?.s3Settings ?? const S3Settings(),
      ftpSettings: original?.ftpSettings ?? const FtpSettings(),
      webdavSettings: _buildWebdavSettings(),
      passthrough: original?.passthrough ?? const {},
    );
  }

  Future<void> testWebdavConnection() async {
    if (!validate()) return;
    testingWebdav.value = true;
    webdavTestOk.value = null;
    webdavTestMessage.value = null;
    try {
      final res = await Engine.instance.webdav.testConnection(
        _buildWebdavRow(),
      );
      webdavTestOk.value = true;
      final authText = res.anonymous
          ? 'webdav.authAnonymous'.tr
          : switch (res.detectedAuth) {
              WebdavAuthMode.digest => 'Digest',
              WebdavAuthMode.basic || WebdavAuthMode.auto => 'Basic',
            };
      webdavTestMessage.value = 'webdav.testOk'.trParams({
        'auth': authText,
        'n': '${res.itemCount}',
        'ms': '${res.latencyMs}',
      });
    } on EngineException catch (e) {
      webdavTestOk.value = false;
      webdavTestMessage.value = e.message;
    } catch (e) {
      webdavTestOk.value = false;
      webdavTestMessage.value = '$e';
    } finally {
      testingWebdav.value = false;
    }
  }

  HostRow _buildS3Row() {
    return HostRow(
      id: original?.id ?? '',
      groupId: selectedGroupId.value ?? original?.groupId ?? 1,
      name: nameCtrl.text.trim(),
      user: userCtrl.text.trim(),
      hostname: hostCtrl.text.trim(),
      port: 0,
      platform: original?.platform ?? '',
      kind: 's3',
      authMethod: 'password',
      promptEveryTime: false,
      password: passwordCtrl.text,
      tags: original?.tags ?? const [],
      sortOrder: original?.sortOrder ?? 0,
      favorites: original?.favorites ?? '',
      terminalScheme: original?.terminalScheme ?? '',
      s3Settings: _buildS3Settings(),
      ftpSettings: original?.ftpSettings ?? const FtpSettings(),
      webdavSettings: original?.webdavSettings ?? const WebdavSettings(),
      passthrough: original?.passthrough ?? const {},
    );
  }

  Future<void> testS3Connection() async {
    if (!validate()) return;
    testingS3.value = true;
    s3TestOk.value = null;
    s3TestMessage.value = null;
    try {
      final res = await Engine.instance.s3.testConnection(_buildS3Row());
      s3TestOk.value = true;
      if (res.bucket != null && res.bucket!.isNotEmpty) {
        s3TestMessage.value = 's3.testOkBucket'.trParams({
          'bucket': res.bucket!,
          'ms': '${res.latencyMs}',
        });
      } else {
        s3TestMessage.value = 's3.testOkBuckets'.trParams({
          'n': '${res.bucketCount ?? 0}',
          'ms': '${res.latencyMs}',
        });
      }
    } on EngineException catch (e) {
      s3TestOk.value = false;
      s3TestMessage.value = e.message;
    } catch (e) {
      s3TestOk.value = false;
      s3TestMessage.value = '$e';
    } finally {
      testingS3.value = false;
    }
  }

  Future<void> save(BuildContext context) async {
    if (!validate()) return;
    final nav = Navigator.maybeOf(context);
    saving.value = true;
    try {
      final HostRow row;
      if (isFtp) {
        row = _buildFtpRow();
      } else if (isWebdav) {
        row = _buildWebdavRow();
      } else if (isS3) {
        row = _buildS3Row();
      } else if (isEasyTier) {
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
          s3Settings: original?.s3Settings ?? const S3Settings(),
          ftpSettings: original?.ftpSettings ?? const FtpSettings(),
          webdavSettings: original?.webdavSettings ?? const WebdavSettings(),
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
          s3Settings: original?.s3Settings ?? const S3Settings(),
          ftpSettings: original?.ftpSettings ?? const FtpSettings(),
          webdavSettings: original?.webdavSettings ?? const WebdavSettings(),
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
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fTheme = FTheme.of(fCtx);
            return Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 7, top: 6),
              child: Text(
                label,
                style: fTheme.typography.body.xs.copyWith(
                  color: fTheme.colors.mutedForeground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );
          },
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      return MiuixSmallTitle(
        label,
        insideMargin: const EdgeInsets.only(left: 12, bottom: 8, top: 6),
      );
    }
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
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fc = FTheme.of(fCtx).colors;
            final kids = <Widget>[];
            for (var i = 0; i < rows.length; i++) {
              kids.add(rows[i]);
              if (i < rows.length - 1) {
                kids.add(
                  FDivider(
                    style: FDividerStyleDelta.delta(
                      color: fc.border,
                      padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                    ),
                  ),
                );
              }
            }
            return FCard(
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: kids,
              ),
            );
          },
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      final kids = <Widget>[];
      for (var i = 0; i < rows.length; i++) {
        kids.add(rows[i]);
        if (i < rows.length - 1) {
          kids.add(
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: MiuixHorizontalDivider(),
            ),
          );
        }
      }
      return ClipPath(
        clipper: const ShapeBorderClipper(
          shape: MiuixSquircleBorder(cornerRadius: 16),
        ),
        child: MiuixCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: kids,
          ),
        ),
      );
    }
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

  /// 左右分栏表单行（主机|端口、代理地址|代理端口）：用 Stack 铺满 1px 竖分隔线，
  /// 替代 IntrinsicHeight，避免 TextField 在真实字体（Windows Segoe UI / JetBrains Mono）
  /// 下 intrinsic 与 layout 高度差引发的 4px 底部溢出。
  Widget _splitFormRow(
    BuildContext context, {
    required Widget left,
    required Widget right,
    double rightWidth = 88,
  }) {
    final t = context.tokens;
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 1),
            SizedBox(width: rightWidth, child: right),
          ],
        ),
        Positioned(
          top: 0,
          bottom: 0,
          right: rightWidth,
          child: SizedBox(
            width: 1,
            child: ColoredBox(color: t.dividerHairline),
          ),
        ),
      ],
    );
  }

  List<_ProtocolKindSpec> _protocolKindSpecs(AppTokens t) => [
    _ProtocolKindSpec(
      id: 'ssh',
      label: 'edit.kindSsh'.tr,
      subtitle: 'edit.kindSshDesc'.tr,
      icon: AppIcons.terminalFill,
      accent: t.primary,
    ),
    _ProtocolKindSpec(
      id: 'ftp',
      label: 'edit.kindFtp'.tr,
      subtitle: 'edit.kindFtpDesc'.tr,
      icon: AppIcons.folderFill,
      accent: t.teal,
    ),
    _ProtocolKindSpec(
      id: 's3',
      label: 'edit.kindS3'.tr,
      subtitle: 'edit.kindS3Desc'.tr,
      icon: AppIcons.layersFill,
      accent: t.warning,
    ),
    _ProtocolKindSpec(
      id: 'webdav',
      label: 'edit.kindWebdav'.tr,
      subtitle: 'edit.kindWebdavDesc'.tr,
      icon: AppIcons.cloudFill,
      accent: t.teal,
    ),
    _ProtocolKindSpec(
      id: 'easytier',
      label: 'edit.kindEasyTier'.tr,
      subtitle: 'edit.kindEasyTierDesc'.tr,
      icon: AppIcons.meshFill,
      accent: t.sky,
    ),
  ];

  String _currentKindId(HostEditController c) => c.isFtp
      ? 'ftp'
      : c.isWebdav
      ? 'webdav'
      : c.isS3
      ? 's3'
      : c.isEasyTier
      ? 'easytier'
      : 'ssh';

  void _applyProtocolKind(HostEditController c, String nextKind) {
    c.errors.clear();
    c.s3TestOk.value = null;
    c.s3TestMessage.value = null;
    c.webdavTestOk.value = null;
    c.webdavTestMessage.value = null;
    c.ftpTestOk.value = null;
    c.ftpTestMessage.value = null;
    if (nextKind == 'ftp' &&
        (c.portCtrl.text.trim().isEmpty || c.portCtrl.text.trim() == '22')) {
      c.portCtrl.text = '${c.ftpSecurity.value.defaultPort}';
    } else if (nextKind == 'ssh' &&
        (c.portCtrl.text.trim() == '21' || c.portCtrl.text.trim() == '990')) {
      c.portCtrl.text = '22';
    }
    c.kind.value = nextKind;
  }

  Future<void> _pickProtocolKind(
    BuildContext context,
    HostEditController c,
  ) async {
    final t = context.tokens;
    final style = AppStyle.of(context);
    final current = _currentKindId(c);
    final specs = _protocolKindSpecs(t);
    final activeSpec = specs.firstWhere(
      (s) => s.id == current,
      orElse: () => specs.first,
    );

    final picked = await showAppSheet<String>(
      context,
      title: 'edit.kind'.tr,
      leading: AppIconTile(icon: activeSpec.icon, color: activeSpec.accent),
      child: Builder(
        builder: (sheetCtx) {
          final items = ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: specs.length,
            separatorBuilder: (_, index) {
              if (style == VisualStyle.miuix) {
                final adjacentSelected =
                    specs[index].id == current ||
                    specs[index + 1].id == current;
                if (adjacentSelected) return const SizedBox(height: 2);
                return const Padding(
                  padding: EdgeInsets.only(left: 56, right: 16),
                  child: MiuixHorizontalDivider(),
                );
              }
              return style == VisualStyle.forui
                  ? Padding(
                      padding: const EdgeInsets.only(
                        left: 56,
                        right: AppSpacing.lg,
                      ),
                      child: FDivider(
                        style: FDividerStyleDelta.delta(
                          color: t.dividerHairline,
                          padding: EdgeInsetsGeometryDelta.value(
                            EdgeInsets.zero,
                          ),
                        ),
                      ),
                    )
                  : Divider(
                      height: 1,
                      indent: 56,
                      endIndent: AppSpacing.lg,
                      color: t.dividerHairline,
                    );
            },
            itemBuilder: (_, index) {
              final spec = specs[index];
              final isSelected = spec.id == current;
              return AppListItem(
                leading: AppIconTile(
                  icon: spec.icon,
                  color: spec.accent,
                  size: 32,
                ),
                title: spec.label,
                subtitle: spec.subtitle,
                selected: isSelected,
                trailing: isSelected
                    ? AppIcon(
                        AppIcons.check,
                        size: 16,
                        color: t.primary,
                        preserveColor: true,
                      )
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(spec.id),
              );
            },
          );

          if (style == VisualStyle.forui) {
            return ForuiThemeBridge(
              child: FCard(
                clipBehavior: Clip.antiAlias,
                child: AppListCardScope(child: items),
              ),
            );
          }
          if (style == VisualStyle.miuix) {
            return ClipPath(
              clipper: const ShapeBorderClipper(
                shape: MiuixSquircleBorder(cornerRadius: 16),
              ),
              child: MiuixCard(child: items),
            );
          }
          return Material(
            color: t.card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              side: BorderSide(color: t.cardBorder),
            ),
            child: items,
          );
        },
      ),
    );
    if (picked != null && picked != current) {
      _applyProtocolKind(c, picked);
    }
  }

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
      leading: AppIconTile(icon: AppIcons.meshFill, color: t.sky),
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              AppListItem(
                title: opt.$2,
                selected: c.proxyMode.value == opt.$1,
                trailing: c.proxyMode.value == opt.$1
                    ? AppIcon(
                        AppIcons.check,
                        size: 16,
                        color: t.primary,
                        preserveColor: true,
                      )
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
      leading: AppIconTile(icon: AppIcons.meshFill, color: t.teal),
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
                        leading: AppIconTile(
                          icon: AppIcons.meshFill,
                          color: t.teal,
                          size: 30,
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
                                preserveColor: true,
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
      leading: AppIconTile(icon: AppIcons.keyFill, color: t.coral),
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
                        leading: AppIconTile(
                          icon: AppIcons.keyFill,
                          color: t.coral,
                          size: 30,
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
                                preserveColor: true,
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

  List<Widget> _buildWebdavSections(
    BuildContext context,
    HostEditController c,
  ) {
    final t = context.tokens;
    return [
      _sectionLabel(context, 'webdav.sectionConnection'.tr),
      _formCard(context, [
        _formRow(
          Obx(
            () => AppTextField(
              controller: c.hostCtrl,
              label: 'webdav.endpoint'.tr,
              required: true,
              hint: 'webdav.endpointHint'.tr,
              error: c.errors['host'],
              keyboardType: TextInputType.url,
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.webdavRootCtrl,
            label: 'webdav.root'.tr,
            hint: 'webdav.rootHint'.tr,
            borderless: true,
            monospace: true,
          ),
        ),
        _formRow(
          Obx(() {
            final auth = c.webdavAuth.value;
            final helper = switch (auth) {
              WebdavAuthMode.auto => 'webdav.authAutoHint'.tr,
              WebdavAuthMode.basic => 'webdav.authBasicHint'.tr,
              WebdavAuthMode.digest => 'webdav.authDigestHint'.tr,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'webdav.authMode'.tr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: AppSegmentedControl<WebdavAuthMode>(
                    value: auth,
                    segments: [
                      AppSegment(
                        value: WebdavAuthMode.auto,
                        label: 'webdav.authAuto'.tr,
                      ),
                      const AppSegment(
                        value: WebdavAuthMode.basic,
                        label: 'Basic',
                      ),
                      const AppSegment(
                        value: WebdavAuthMode.digest,
                        label: 'Digest',
                      ),
                    ],
                    onChanged: (v) => c.webdavAuth.value = v,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  helper,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: t.mutedForeground,
                    height: 1.4,
                  ),
                ),
              ],
            );
          }),
        ),
        Obx(
          () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _switchRow(
                context,
                label: 'webdav.allowInvalidCerts'.tr,
                value: c.webdavAllowInvalidCerts.value,
                onChanged: (v) => c.webdavAllowInvalidCerts.value = v,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 11),
                child: Text(
                  'webdav.allowInvalidCertsHint'.tr,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.webdavAllowInvalidCerts.value
                        ? t.warning
                        : t.mutedForeground,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 'webdav.sectionAuth'.tr),
      _formCard(context, [
        _formRow(
          AppTextField(
            controller: c.userCtrl,
            label: 'webdav.username'.tr,
            hint: 'webdav.usernameHint'.tr,
            borderless: true,
            monospace: true,
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.passwordCtrl,
            label: 'webdav.password'.tr,
            hint: 'webdav.passwordHint'.tr,
            secure: true,
            borderless: true,
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      Obx(
        () => AppButton(
          label: 'webdav.testConnection'.tr,
          icon: AppIcons.zap,
          variant: AppButtonVariant.secondary,
          expanded: true,
          loading: c.testingWebdav.value,
          onPressed: c.testWebdavConnection,
        ),
      ),
      Obx(() {
        final msg = c.webdavTestMessage.value;
        final ok = c.webdavTestOk.value;
        if (msg == null || ok == null) return const SizedBox.shrink();
        final fg = ok ? t.teal : t.destructive;
        final bg = ok ? t.tealSoft : t.destructiveContainer;
        final border = ok ? t.tealRing : t.destructive.withValues(alpha: 0.35);
        return Container(
          margin: const EdgeInsets.only(top: AppSpacing.sm),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: AppIcon(
                  ok ? AppIcons.circleCheck : AppIcons.circleAlert,
                  size: 15,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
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
                'webdav.interopHint'.tr,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: t.mutedForeground, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildFtpSections(BuildContext context, HostEditController c) {
    final t = context.tokens;
    return [
      _sectionLabel(context, 'ftp.sectionConnection'.tr),
      _formCard(context, [
        _formRow(
          _splitFormRow(
            context,
            left: Obx(
              () => AppTextField(
                controller: c.hostCtrl,
                label: 'ftp.endpoint'.tr,
                required: true,
                hint: 'ftp.endpointHint'.tr,
                error: c.errors['host'],
                keyboardType: TextInputType.url,
                borderless: true,
                monospace: true,
              ),
            ),
            right: AppTextField(
              controller: c.portCtrl,
              label: 'edit.port'.tr,
              error: c.errors['port'],
              keyboardType: TextInputType.number,
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          Obx(() {
            final security = c.ftpSecurity.value;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ftp.security'.tr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: AppSegmentedControl<FtpSecurity>(
                    value: security,
                    segments: [
                      AppSegment(
                        value: FtpSecurity.plain,
                        label: 'ftp.plain'.tr,
                      ),
                      AppSegment(
                        value: FtpSecurity.explicit,
                        label: 'ftp.explicit'.tr,
                      ),
                      AppSegment(
                        value: FtpSecurity.implicit,
                        label: 'ftp.implicit'.tr,
                      ),
                    ],
                    onChanged: (v) {
                      c.ftpSecurity.value = v;
                      final current = int.tryParse(c.portCtrl.text.trim());
                      if (current == null || current == 21 || current == 990) {
                        c.portCtrl.text = '${v.defaultPort}';
                      }
                    },
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'ftp.securityHint'.tr,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: t.mutedForeground,
                    height: 1.4,
                  ),
                ),
              ],
            );
          }),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 'ftp.sectionAuth'.tr),
      _formCard(context, [
        _formRow(
          AppTextField(
            controller: c.userCtrl,
            label: 'ftp.username'.tr,
            hint: 'ftp.usernameHint'.tr,
            borderless: true,
            monospace: true,
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.passwordCtrl,
            label: 'ftp.password'.tr,
            hint: 'ftp.passwordHint'.tr,
            secure: true,
            borderless: true,
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      Obx(
        () => AppButton(
          label: 'ftp.testConnection'.tr,
          icon: AppIcons.zap,
          variant: AppButtonVariant.secondary,
          expanded: true,
          loading: c.testingFtp.value,
          onPressed: c.testFtpConnection,
        ),
      ),
      Obx(() {
        final msg = c.ftpTestMessage.value;
        final ok = c.ftpTestOk.value;
        if (msg == null || ok == null) return const SizedBox.shrink();
        final fg = ok ? t.teal : t.destructive;
        final bg = ok ? t.tealSoft : t.destructiveContainer;
        return Container(
          margin: const EdgeInsets.only(top: AppSpacing.sm),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: ok ? t.tealRing : t.destructive.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(
                ok ? AppIcons.circleCheck : AppIcons.circleAlert,
                size: 15,
                color: fg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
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
                'ftp.interopHint'.tr,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: t.mutedForeground, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildS3Sections(BuildContext context, HostEditController c) {
    final t = context.tokens;
    return [
      _sectionLabel(context, 's3.sectionConnection'.tr),
      _formCard(context, [
        _formRow(
          Obx(() {
            final currentPreset = c.s3Preset.value;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      's3.preset'.tr,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: t.mutedForeground,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      currentPreset,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: t.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 6.0;
                    final pillWidth = (constraints.maxWidth - spacing * 2) / 3;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: spacing,
                      children: [
                        for (final preset in S3HostPreset.all)
                          _S3PresetPill(
                            width: pillWidth,
                            label: 's3.preset.${preset.id}'.tr,
                            selected: currentPreset == preset.id,
                            onTap: () => c.applyS3Preset(preset.id),
                          ),
                      ],
                    );
                  },
                ),
              ],
            );
          }),
        ),
        _formRow(
          Obx(
            () => AppTextField(
              controller: c.hostCtrl,
              label: 's3.endpoint'.tr,
              required: true,
              hint: 's3.endpointHint'.tr,
              error: c.errors['host'],
              keyboardType: TextInputType.url,
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          Obx(
            () => AppTextField(
              controller: c.s3BucketCtrl,
              label: 's3.bucket'.tr,
              hint: 's3.bucketHint'.tr,
              error: c.errors['s3Bucket'],
              borderless: true,
              monospace: true,
            ),
          ),
        ),
        _formRow(
          Obx(() {
            final inferred = c.inferredS3Region;
            final manualRegion = c.s3RegionText.value.trim();
            final String badgeText;
            final Color badgeFg;
            final Color badgeBg;
            if (manualRegion.isNotEmpty) {
              badgeText = 's3.regionOverride'.trParams({'r': manualRegion});
              badgeFg = t.primary;
              badgeBg = t.primaryContainer;
            } else if (inferred != null) {
              badgeText = 's3.regionInferred'.trParams({'r': inferred});
              badgeFg = t.teal;
              badgeBg = t.tealSoft;
            } else {
              badgeText = 's3.regionDefault'.tr;
              badgeFg = t.mutedForeground;
              badgeBg = t.well;
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      's3.region'.tr,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: t.mutedForeground,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: badgeFg,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                AppTextField(
                  controller: c.s3RegionCtrl,
                  hint: 's3.regionHint'.tr,
                  borderless: true,
                  monospace: true,
                ),
              ],
            );
          }),
        ),
        _formRow(
          Obx(() {
            final addr = c.s3Addressing.value;
            final helper = switch (addr) {
              S3Addressing.virtualHost => 's3.addressingVhostHint'.tr,
              S3Addressing.path => 's3.addressingPathHint'.tr,
              S3Addressing.auto => 's3.addressingAutoHint'.tr,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  's3.addressing'.tr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: AppSegmentedControl<S3Addressing>(
                    value: addr,
                    segments: [
                      AppSegment(
                        value: S3Addressing.auto,
                        label: 's3.addressingAuto'.tr,
                      ),
                      AppSegment(
                        value: S3Addressing.path,
                        label: 's3.addressingPath'.tr,
                      ),
                      AppSegment(
                        value: S3Addressing.virtualHost,
                        label: 's3.addressingVhost'.tr,
                      ),
                    ],
                    onChanged: (v) => c.s3Addressing.value = v,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  helper,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: t.mutedForeground,
                    height: 1.4,
                  ),
                ),
              ],
            );
          }),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _sectionLabel(context, 's3.sectionAuth'.tr),
      _formCard(context, [
        _formRow(
          AppTextField(
            controller: c.userCtrl,
            label: 's3.accessKey'.tr,
            hint: 's3.accessKeyHint'.tr,
            borderless: true,
            monospace: true,
          ),
        ),
        _formRow(
          AppTextField(
            controller: c.passwordCtrl,
            label: 's3.secretKey'.tr,
            hint: 's3.secretKeyHint'.tr,
            secure: true,
            borderless: true,
            monospace: true,
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      Obx(
        () => AppButton(
          label: 's3.testConnection'.tr,
          icon: AppIcons.zap,
          variant: AppButtonVariant.secondary,
          expanded: true,
          loading: c.testingS3.value,
          onPressed: c.testS3Connection,
        ),
      ),
      Obx(() {
        final msg = c.s3TestMessage.value;
        final ok = c.s3TestOk.value;
        if (msg == null || ok == null) return const SizedBox.shrink();
        final fg = ok ? t.teal : t.destructive;
        final bg = ok ? t.tealSoft : t.destructiveContainer;
        final border = ok ? t.tealRing : t.destructive.withValues(alpha: 0.35);
        return Container(
          margin: const EdgeInsets.only(top: AppSpacing.sm),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: AppIcon(
                  ok ? AppIcons.circleCheck : AppIcons.circleAlert,
                  size: 15,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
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
                's3.interopHint'.tr,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: t.mutedForeground, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    ];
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
        _splitFormRow(
          context,
          left: _formRow(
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
          right: _formRow(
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
                  AppSegment(value: 'password', label: 'edit.authPassword'.tr),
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
                        style: TextStyle(fontSize: 11.5, color: t.destructive),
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
                        AppIconTile(
                          icon: AppIcons.meshFill,
                          color: t.teal,
                          size: 32,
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
                _splitFormRow(
                  context,
                  left: _formRow(
                    AppTextField(
                      controller: c.proxyHostCtrl,
                      label: 'edit.proxyHost'.tr,
                      hint: 'edit.proxyHostHint'.tr,
                      error: c.errors['proxyHost'],
                      borderless: true,
                      monospace: true,
                    ),
                  ),
                  right: _formRow(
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
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: t.mutedForeground, height: 1.45),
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
        const SizedBox(width: AppSpacing.xs),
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
            _sectionLabel(context, 'edit.kind'.tr),
            Obx(() {
              final current = _currentKindId(c);
              final specs = _protocolKindSpecs(t);
              final active = specs.firstWhere(
                (s) => s.id == current,
                orElse: () => specs.first,
              );
              return _formCard(context, [
                _FormActionRow(
                  onTap: () => _pickProtocolKind(context, c),
                  child: Row(
                    children: [
                      AppIconTile(
                        icon: active.icon,
                        color: active.accent,
                        size: 34,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              active.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: t.foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              active.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: t.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (AppStyle.isMiuix(context))
                        MiuixDropdownArrowEndAction(
                          actionColor: MiuixTheme.of(
                            context,
                          ).colors.onSurfaceVariantActions,
                        )
                      else
                        AppIcon(
                          AppIcons.chevronDown,
                          size: 16,
                          color: t.mutedForeground,
                        ),
                    ],
                  ),
                ),
              ]);
            }),
            const SizedBox(height: AppSpacing.md),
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
            Obx(() {
              final hostsCtrl = Get.find<HostsController>();
              final groups = hostsCtrl.groups;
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
              final groupCount = current == null
                  ? 0
                  : hostsCtrl.hosts
                        .where((h) => h.groupId == current!.id)
                        .length;
              final countLabel = groupCount == 0
                  ? 'group.empty'.tr
                  : 'group.hostCount'.trParams({'count': '$groupCount'});
              return _FormActionRow(
                onTap: () => _pickGroup(context, c),
                child: Row(
                  children: [
                    AppIconTile(
                      icon: AppIcons.folderFill,
                      color: t.coral,
                      size: 34,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'edit.group'.tr,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: t.mutedForeground,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  groupLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: current != null
                                        ? t.foreground
                                        : t.mutedForeground,
                                  ),
                                ),
                              ),
                              if (current != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.well,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.full,
                                    ),
                                  ),
                                  child: Text(
                                    countLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: t.mutedForeground,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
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
              );
            }),
          ]),
          const SizedBox(height: AppSpacing.md),
          Obx(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: c.isFtp
                  ? _buildFtpSections(context, c)
                  : c.isWebdav
                  ? _buildWebdavSections(context, c)
                  : c.isS3
                  ? _buildS3Sections(context, c)
                  : c.isEasyTier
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

final class _ProtocolKindSpec {
  const _ProtocolKindSpec({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  final String id;
  final String label;
  final String subtitle;
  final String icon;
  final Color accent;
}

/// 表单卡片内满宽可点击行（协议下拉触发器、分组选择行共用）：
/// MIUIX 使用原生 MiuixPressable 弹簧悬停/按压遮罩并按 12dp 超椭圆裁剪，
/// Classic / Forui 使用 Material InkWell。
class _FormActionRow extends StatelessWidget {
  const _FormActionRow({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: child,
    );
    if (AppStyle.isMiuix(context)) {
      return MiuixPressable(
        onPressed: onTap,
        shape: const MiuixSquircleBorder(cornerRadius: 12),
        child: content,
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: content,
      ),
    );
  }
}

class _S3PresetPill extends StatelessWidget {
  const _S3PresetPill({
    required this.width,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final double width;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      width: width,
      child: Material(
        color: selected ? t.warningSoft : t.recessed,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? t.warningRing : t.cardBorder,
            width: selected ? 1.2 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? t.warning : t.foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
