import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/downloads_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/toast.dart';
import '../sessions/hostkey_dialog.dart';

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
  final showHidden = true.obs;

  /// 多选模式（§5.5 P1）：工具栏「选择」进入，勾选 → 批量下载/删除。
  final selecting = false.obs;
  final selected = <String>{}.obs;

  /// 上传分块 768KB（§8.2）：约束 base64 暂存消息大小。
  static const int chunkBytes = 768 * 1024;

  late final Worker _hostKeyWorker;
  late final Worker _authWorker;
  late final Worker _stateWorker;
  StreamSubscription<TransferProgress>? _transferSub;
  bool _hostKeyPromptOpen = false;
  bool _authPromptOpen = false;

  /// 首个 SFTP 通道是否已建立过（重连后按当前目录重新打开）。
  bool _openedOnce = false;
  bool _opening = false;
  bool _wasReady = false;

  SessionsController get sessions => Get.find<SessionsController>();

  /// 终端页未挂载时（「仅 SFTP」直连），主机密钥/认证交互由本页负责。
  bool get _ownsSessionPrompts => !entry.terminalAttached;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments as Map;
    sessionId = args['sessionId'] as String;
    entry = sessions.byId(sessionId)!;
    _hostKeyWorker = ever(entry.hostKeyChallenge, (e) {
      if (e == null) {
        _hostKeyPromptOpen = false;
        return;
      }
      if (_ownsSessionPrompts) _promptHostKey();
    });
    _authWorker = ever(entry.authChallenge, (e) {
      if (e == null) return;
      if (_ownsSessionPrompts) _promptAuth(e);
    });
    // 认证/断线重连完成后（重新）打开 SFTP 通道：首连时 UI 刚提交的凭据
    // 会触发内部重连，旧连接上的 open 必然失败，必须等 ready 再开。
    _wasReady = entry.state.value == SessionState.ready;
    _stateWorker = ever(entry.state, (state) {
      final wasReady = _wasReady;
      _wasReady = state == SessionState.ready;
      if (state == SessionState.ready && !wasReady && !_opening) {
        _open(null, keepPath: _openedOnce);
      }
    });
    // 上传完成即刷新列表（§5.5）；仅目标目录为当前目录时刷新，避免无效请求。
    _transferSub = Engine.instance.transfers.onProgress.listen((p) {
      if (p.sessionId != sessionId ||
          p.direction != TransferDirection.up ||
          p.state != TransferState.done) {
        return;
      }
      final idx = p.remotePath.lastIndexOf('/');
      final dir = idx <= 0 ? '/' : p.remotePath.substring(0, idx);
      if (dir == path.value) load();
    });
    // 挑战可能早于本页首帧到达（本地服务器握手快），延到帧后补弹。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed) return;
      if (!_ownsSessionPrompts) return;
      if (entry.hostKeyChallenge.value != null) _promptHostKey();
      final auth = entry.authChallenge.value;
      if (auth != null) _promptAuth(auth);
    });
    _open(args['path'] as String?);
  }

  void _promptHostKey() {
    if (_hostKeyPromptOpen || !_ownsSessionPrompts) return;
    if (entry.hostKeyChallenge.value == null) return;
    _hostKeyPromptOpen = true;
    showHostKeyDialog(entry);
  }

  bool get _hasSavedCreds =>
      !entry.host.promptEveryTime &&
      ((entry.host.authMethod == 'password' &&
              entry.host.password.isNotEmpty) ||
          (entry.host.authMethod == 'key' &&
              entry.host.keyContent.isNotEmpty));

  void _promptAuth(AuthEvent event) {
    if (_authPromptOpen || !_ownsSessionPrompts) return;
    // 已存凭据的首轮认证由引擎自动完成，失败后才弹卡片（§5.3）。
    if (event.failure == null && _hasSavedCreds) return;
    _authPromptOpen = true;
    _askAuth(event);
  }

  Future<void> _askAuth(AuthEvent event) async {
    final keyAuth =
        entry.host.authMethod == 'key' && entry.host.keyContent.isNotEmpty;
    final ctx = Get.context;
    if (ctx == null) {
      _authPromptOpen = false;
      return;
    }
    final value = await showAppTextDialog(
      ctx,
      title: 'session.authRequired'.tr,
      label: keyAuth ? 'edit.passphrase'.tr : 'edit.password'.tr,
      hint: keyAuth ? 'edit.passphraseHint'.tr : null,
      confirmLabel: 'session.connect'.tr,
      secure: true,
      initialError: event.failure,
      trim: false,
    );
    _authPromptOpen = false;
    if (isClosed) return;
    if (value == null) {
      // 取消：断开连接，让等待中的 SFTP 打开尽早失败退出。
      sessions.disconnect(entry);
      return;
    }
    if (keyAuth) {
      await sessions.submitPassphrase(entry, value);
    } else {
      await sessions.submitPassword(entry, value);
    }
  }

  Future<void> _open(String? initialPath, {bool keepPath = false}) async {
    if (_opening) return;
    _opening = true;
    loading.value = true;
    error.value = null;
    try {
      final old = _channel;
      _channel = null;
      old?.close();
      final channel = await Engine.instance.sftp.open(sessionId);
      if (isClosed) {
        channel.close();
        return;
      }
      _channel = channel;
      var target = initialPath;
      if (target == null && keepPath) {
        // 重连后尽量留在原目录；目录已不存在则回到 home。
        try {
          target = await channel.realPath(path.value);
        } on SftpError {
          target = null;
        }
      }
      path.value = target ?? await channel.realPath('.');
      _openedOnce = true;
      await load();
    } catch (_) {
      error.value = 'UNKNOWN';
      loading.value = false;
    } finally {
      _opening = false;
    }
  }

  Future<void> load() async {
    final channel = _channel;
    if (channel == null || isClosed) return;
    loading.value = true;
    error.value = null;
    try {
      entries.assignAll(await channel.list(path.value));
      selected.removeWhere((n) => !entries.any((e) => e.name == n));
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

  bool isSelected(String name) => selected.contains(name);

  void toggleSelect(String name) {
    if (!selected.remove(name)) selected.add(name);
  }

  void enterSelect() => selecting.value = true;

  void exitSelect() {
    selecting.value = false;
    selected.clear();
  }

  /// 全选/取消全选：可见项全选；已全选则清空。
  void toggleSelectAll() {
    final names = visible.map((e) => e.name).toSet();
    if (names.isNotEmpty && names.every(selected.contains)) {
      selected.clear();
    } else {
      selected.assignAll(names);
    }
  }

  /// 所选中的文件数（目录/链接不计入批量下载）。
  int get selectedFileCount => visible
      .where((e) => selected.contains(e.name) && e.kind == RemoteEntryKind.file)
      .length;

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
    path.value = index < 0
        ? '/'
        : '/${segments.sublist(0, index + 1).join('/')}';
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
    await Engine.instance.transfers.download(
      sessionId,
      join(e.name),
      localPath,
    );
    AppToast.success('sftp.addedToTransfers'.tr);
  }

  /// 批量下载：仅所选文件（目录/链接跳过），逐个入传输队列。
  Future<void> batchDownload() async {
    final files = visible
        .where(
          (e) => selected.contains(e.name) && e.kind == RemoteEntryKind.file,
        )
        .toList();
    if (files.isEmpty) return;
    final store = Get.find<DownloadsController>().store;
    for (final e in files) {
      final localPath = await store.downloadPath(entry.host.id, e.name);
      await Engine.instance.transfers.download(
        sessionId,
        join(e.name),
        localPath,
      );
    }
    AppToast.success('sftp.addedToTransfers'.tr);
    exitSelect();
  }

  /// 批量删除：所选文件/目录（目录递归），强确认；逐项尽力删除。
  Future<void> batchDelete() async {
    final items = visible.where((e) => selected.contains(e.name)).toList();
    if (items.isEmpty) return;
    final ok = await showAppConfirm(
      Get.context!,
      title: 'sftp.deleteTitle'.tr,
      message: 'sftp.batchDeleteMessage'.trParams({'count': '${items.length}'}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    var failed = 0;
    for (final e in items) {
      try {
        if (e.kind == RemoteEntryKind.dir) {
          await _channel!.removeDir(join(e.name), recursive: true);
        } else {
          await _channel!.remove(join(e.name));
        }
      } on SftpError {
        failed++;
      }
    }
    exitSelect();
    await load();
    if (failed > 0) {
      AppToast.error('sftp.batchDeleteFailed'.trParams({'n': '$failed'}));
    } else {
      AppToast.success('sftp.deleted'.tr);
    }
  }

  void copyPath(RemoteEntry e) {
    Clipboard.setData(ClipboardData(text: join(e.name)));
    AppToast.success('common.copied'.tr);
  }

  /// 上传：系统选择器 → 逐文件流式暂存 → commit（§8.2）。
  Future<void> upload() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    uploading.value = true;
    try {
      for (final file in files) {
        await uploadFile(
          file.name,
          await file.length() ?? 0,
          file.readAsByteStream(),
        );
      }
      AppToast.success('sftp.addedToTransfers'.tr);
    } catch (_) {
      AppToast.error('sftp.uploadFailed'.tr);
    } finally {
      uploading.value = false;
    }
  }

  /// 单文件上传：流式读按 768KB 分块 base64 暂存 → commit。
  /// 不限单文件大小：流式读 + 流式写暂存，整文件不进内存。
  Future<void> uploadFile(
    String name,
    int size,
    Stream<Uint8List> bytes,
  ) async {
    final stageId = await Engine.instance.transfers.uploadStage(
      sessionId,
      join(name),
      size,
    );
    final buf = BytesBuilder();
    await for (final part in bytes) {
      buf.add(part);
      while (buf.length >= chunkBytes) {
        final all = buf.takeBytes();
        await Engine.instance.transfers.uploadChunk(
          stageId,
          base64Encode(all.sublist(0, chunkBytes)),
        );
        buf.add(all.sublist(chunkBytes));
      }
    }
    if (buf.length > 0) {
      await Engine.instance.transfers.uploadChunk(
        stageId,
        base64Encode(buf.takeBytes()),
      );
    }
    await Engine.instance.transfers.uploadCommit(stageId);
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
    _hostKeyWorker.dispose();
    _authWorker.dispose();
    _stateWorker.dispose();
    _transferSub?.cancel();
    _channel?.close();
    super.onClose();
  }
}
