import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../native/mock/mock_sftp.dart';
import '../../state/downloads_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/toast.dart';

/// SFTP 排序键（§5.5 P1）：目录恒在前，组内按此键排序。
enum SftpSort { name, size, time }

/// SFTP 浏览器控制器（§5.5）：原地进入目录、页内路径历史、
/// 系统返回 = 回上级目录（到根再返回才弹页）。
class SftpController extends GetxController {
  late final String sessionId;
  late final SessionEntry entry;
  SftpChannelApi? _channel;

  final path = '/'.obs;
  final entries = <RemoteEntry>[].obs;
  final loading = false.obs;
  final error = RxnString();
  final uploading = false.obs;

  /// 视图选项（§5.5 P1，[⋯] 菜单）：排序键 + 显示隐藏文件。
  /// 会话内跨目录保持，关闭页面后复位（不入库，非桌面端设置键）。
  final sort = SftpSort.name.obs;
  final showHidden = false.obs;

  /// V1 单文件上限 256MB（§3.5 桥接约束）。
  static const int maxUploadBytes = 256 * 1024 * 1024;
  static const int chunkBytes = 768 * 1024;

  SessionsController get sessions => Get.find<SessionsController>();

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments as Map;
    sessionId = args['sessionId'] as String;
    entry = sessions.byId(sessionId)!;
    _open(args['path'] as String?);
  }

  Future<void> _open(String? initialPath) async {
    loading.value = true;
    try {
      _channel = await Native.instance.sftp.open(sessionId);
      path.value = initialPath ?? await _channel!.realPath('.');
      await load();
    } catch (_) {
      error.value = 'UNKNOWN';
      loading.value = false;
    }
  }

  Future<void> load() async {
    final channel = _channel;
    if (channel == null) return;
    loading.value = true;
    error.value = null;
    try {
      entries.assignAll(await channel.list(path.value));
    } on SftpError catch (e) {
      error.value = e.code;
    } catch (_) {
      error.value = 'UNKNOWN';
    }
    loading.value = false;
  }

  /// 可见条目：过滤隐藏文件（除非开启）→ 目录恒在前 → 按排序键，
  /// 同键以名称升序兜底（稳定可预期）。供页面渲染（§5.5）。
  List<RemoteEntry> get visible {
    final list = entries
        .where((e) => showHidden.value || !e.name.startsWith('.'))
        .toList();
    list.sort((a, b) {
      final da = a.kind == RemoteEntryKind.dir;
      final db = b.kind == RemoteEntryKind.dir;
      if (da != db) return da ? -1 : 1;
      final primary = switch (sort.value) {
        SftpSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        SftpSort.size => b.size.compareTo(a.size),
        SftpSort.time => b.mtimeMs.compareTo(a.mtimeMs),
      };
      if (primary != 0) return primary;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<String> get segments =>
      path.value.split('/').where((s) => s.isNotEmpty).toList();

  String join(String name) =>
      path.value == '/' ? '/$name' : '${path.value}/$name';

  void enterDir(RemoteEntry e) {
    path.value = join(e.name);
    load();
  }

  /// 返回上级；到根目录返回 false（交由导航栈弹页）。
  bool goUp() {
    if (path.value == '/') return false;
    final idx = path.value.lastIndexOf('/');
    path.value = idx == 0 ? '/' : path.value.substring(0, idx);
    load();
    return true;
  }

  void jumpTo(int index) {
    path.value =
        index < 0 ? '/' : '/${segments.sublist(0, index + 1).join('/')}';
    load();
  }

  String? _validateName(String value, {String? original}) {
    if (value.isEmpty) return 'sftp.nameEmpty'.tr;
    if (value.contains('/')) return 'sftp.nameSlash'.tr;
    if (value != original && entries.any((e) => e.name == value)) {
      return 'sftp.nameExists'.tr;
    }
    return null;
  }

  Future<void> mkdir() async {
    final name = await showAppTextDialog(
      Get.context!,
      title: 'sftp.newDir'.tr,
      label: 'sftp.dirName'.tr,
      confirmLabel: 'common.create'.tr,
      validate: (v) => _validateName(v),
    );
    if (name == null) return;
    try {
      await _channel!.mkdir(join(name));
      await load();
      AppToast.success('sftp.dirCreated'.tr);
    } on SftpError catch (e) {
      AppToast.error(errorText(e.code));
    }
  }

  Future<void> rename(RemoteEntry e) async {
    final name = await showAppTextDialog(
      Get.context!,
      title: 'sftp.rename'.tr,
      label: 'sftp.newName'.tr,
      initialValue: e.name,
      confirmLabel: 'common.save'.tr,
      validate: (v) => _validateName(v, original: e.name),
    );
    if (name == null || name == e.name) return;
    try {
      await _channel!.rename(join(e.name), join(name));
      await load();
      AppToast.success('sftp.renamed'.tr);
    } on SftpError catch (err) {
      AppToast.error(errorText(err.code));
    }
  }

  Future<void> delete(RemoteEntry e) async {
    final isDir = e.kind == RemoteEntryKind.dir;
    final ok = await showAppConfirm(
      Get.context!,
      title: 'sftp.deleteTitle'.tr,
      message: isDir
          ? 'sftp.deleteDirMessage'.trParams({'name': e.name})
          : 'sftp.deleteFileMessage'.trParams({'name': e.name}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    try {
      if (isDir) {
        await _channel!.removeDir(join(e.name), recursive: true);
      } else {
        await _channel!.remove(join(e.name));
      }
      await load();
      AppToast.success('sftp.deleted'.tr);
    } on SftpError catch (err) {
      AppToast.error(errorText(err.code));
    }
  }

  Future<void> download(RemoteEntry e) async {
    final store = Get.find<DownloadsController>().store;
    final localPath = await store.downloadPath(entry.host.id, e.name);
    await Native.instance.transfers.download(
      sessionId,
      join(e.name),
      localPath,
    );
    AppToast.success('sftp.addedToTransfers'.tr);
  }

  void copyPath(RemoteEntry e) {
    Clipboard.setData(ClipboardData(text: join(e.name)));
    AppToast.success('common.copied'.tr);
  }

  /// 上传：系统选择器 → 768KB 分块 base64 暂存 → commit（§8.2）。
  Future<void> upload() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    uploading.value = true;
    try {
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (bytes.length > maxUploadBytes) {
          AppToast.error(
            'sftp.tooLarge'.trParams({'name': file.name}),
          );
          continue;
        }
        final remotePath = join(file.name);
        final stageId = await Native.instance.transfers.uploadStage(
          sessionId,
          remotePath,
          bytes.length,
        );
        for (var offset = 0; offset < bytes.length; offset += chunkBytes) {
          final end = (offset + chunkBytes).clamp(0, bytes.length);
          await Native.instance.transfers.uploadChunk(
            stageId,
            base64Encode(bytes.sublist(offset, end)),
          );
        }
        await Native.instance.transfers.uploadCommit(stageId);
      }
      AppToast.success('sftp.addedToTransfers'.tr);
    } catch (_) {
      AppToast.error('sftp.uploadFailed'.tr);
    } finally {
      uploading.value = false;
    }
  }

  static String errorText(String code) => switch (code) {
        'ENOENT' => 'sftp.errNotExist'.tr,
        'EACCES' => 'sftp.errPermission'.tr,
        'EEXIST' => 'sftp.errExists'.tr,
        'ENOTDIR' => 'sftp.errNotDir'.tr,
        'ENOTEMPTY' => 'sftp.errNotEmpty'.tr,
        _ => 'sftp.errUnknown'.tr,
      };

  @override
  void onClose() {
    _channel?.close();
    super.onClose();
  }
}