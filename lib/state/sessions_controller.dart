import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../domain/enums.dart';
import '../domain/models.dart';
import '../domain/s3.dart';
import '../domain/webdav.dart';
import '../engine/api.dart';
import '../features/monitor/session_monitor.dart';
import 'easytier_controller.dart';
import 'hosts_controller.dart';
import 'settings_controller.dart';

/// 会话类型：SSH 终端会话 / SFTP 复用会话 / FTP 文件浏览会话 /
/// S3 对象存储浏览会话 / WebDAV 文件浏览会话。
enum SessionKind { ssh, ftp, s3, webdav }

/// 会话条目：会话是全局对象，页面只是视图（§4.3）。
/// - SSH 会话持有持久底层连接与 2 行实时终端尾输出预览；
/// - FTP / S3 / WebDAV 会话记忆当前浏览的深层路径、排序、过滤与列表缓存，
///   离开页面或切换其他主机后可从「会话」或「主机」一键回到原目录。
class SessionEntry {
  SessionEntry({required this.host, required SshSessionApi session})
    : kind = SessionKind.ssh,
      id = session.id,
      _sshSession = session,
      state = SessionState.connecting.obs,
      createdAt = DateTime.now();

  SessionEntry.s3({
    required this.host,
    required this.id,
    String initialPath = '/',
  }) : kind = SessionKind.s3,
       _sshSession = null,
       state = SessionState.ready.obs,
       createdAt = DateTime.now() {
    s3Path.value = normalizeS3PanelPath(initialPath);
  }

  SessionEntry.webdav({
    required this.host,
    required this.id,
    String initialPath = '/',
  }) : kind = SessionKind.webdav,
       _sshSession = null,
       state = SessionState.ready.obs,
       createdAt = DateTime.now() {
    webdavPath.value = normalizeWebdavPanelPath(initialPath);
  }

  SessionEntry.ftp({
    required this.host,
    required this.id,
    String initialPath = '.',
  }) : kind = SessionKind.ftp,
       _sshSession = null,
       state = SessionState.connecting.obs,
       createdAt = DateTime.now() {
    ftpPath.value = initialPath.isEmpty ? '.' : initialPath;
  }

  final SessionKind kind;
  final String id;

  bool get isS3 => kind == SessionKind.s3;
  bool get isFtp => kind == SessionKind.ftp;
  bool get isWebdav => kind == SessionKind.webdav;
  bool get isStatelessStorage => isS3 || isFtp || isWebdav;

  /// 连接时的主机快照。会话内改主机级偏好（如终端配色）时整份替换，
  /// 并递增 [hostRevision] 通知视图（桌面端会话面板同语义：先本会话生效再落库）。
  HostRow host;
  final hostRevision = 0.obs;
  final SshSessionApi? _sshSession;
  SshSessionApi get session => _sshSession!;
  final DateTime createdAt;

  final Rx<SessionState> state;
  final reason = RxnString();
  final hostKeyChallenge = Rxn<HostKeyEvent>();
  final authChallenge = Rxn<AuthEvent>();
  final terminalTitle = RxnString();

  /// S3 持久会话状态（离开页面后依然保留深层路径与已加载目录缓存）。
  final s3Path = '/'.obs;
  final s3Entries = <S3Entry>[].obs;
  String s3SortName = 'name';
  String s3Filter = '';

  /// WebDAV 持久会话状态（离开页面后依然保留深层路径与已加载目录缓存）。
  final webdavPath = '/'.obs;
  final webdavEntries = <WebdavEntry>[].obs;
  String webdavSortName = 'name';
  String webdavFilter = '';
  final webdavDetectedAuth = Rxn<WebdavAuthMode>();

  /// FTP 会话当前目录。FTP 服务器的 home 目录不一定是 `/`，因此使用
  /// 引擎返回的真实路径作为起点。
  final ftpPath = '.'.obs;
  final ftpEntries = <RemoteEntry>[].obs;

  /// WebDAV 会话当前可读路径。
  String get webdavDisplayPath => webdavPath.value;

  /// S3 会话当前可读路径（含固定桶名或根模式路径，用于会话卡片/活跃条预览）。
  String get s3DisplayPath {
    final p = s3Path.value;
    final fixedBucket = host.s3Settings.bucket.trim();
    if (fixedBucket.isNotEmpty) {
      return p == '/' ? '/$fixedBucket' : '/$fixedBucket$p';
    }
    return p;
  }

  /// V2 会话中心迷你预览：剥离 ANSI 转义后的最近 2 行非空终端输出。
  final recentLines = <String>[].obs;

  /// 节流预览更新：高频终端输出期间限制至 4Hz，避免离屏会话页频繁重建。
  Timer? _previewTimer;
  final StringBuffer _previewPending = StringBuffer();
  DateTime _lastPreviewFlush = DateTime.fromMillisecondsSinceEpoch(0);

  /// 终端页是否正挂着该会话：主机密钥/认证交互由终端页内联呈现；
  /// 仅 SFTP 直连时由 SFTP 页负责弹确认/认证对话框。
  bool terminalAttached = false;
  bool shellOpened = false;
  final List<StreamSubscription<dynamic>> subscriptions = [];

  /// 懒加载的会话性能监控运行时（仅 SSH 会话持有；零观察者时零轮询）。
  SessionMonitor? _monitor;
  SessionMonitor? get monitor {
    if (isStatelessStorage) return null;
    return _monitor ??= SessionMonitor(this);
  }

  /// 当前是否已经初始化了监控实例（供列表页只读最新遥测而不主动拉起轮询）。
  SessionMonitor? get existingMonitor => _monitor;

  void dispose() {
    _monitor?.dispose();
    _monitor = null;
    _previewTimer?.cancel();
    _previewTimer = null;
    _previewPending.clear();
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
  }
}

/// 全局会话表：返回只离开页面不断开；显式断开/关闭才结束连接（§4.3）。
class SessionsController extends GetxController with WidgetsBindingObserver {
  final entries = <SessionEntry>[].obs;
  final readyEntries = <SessionEntry>[].obs;
  final liveEntries = <SessionEntry>[].obs;
  final inactiveEntries = <SessionEntry>[].obs;

  final Map<String, SessionEntry> _entryById = {};
  final Map<String, Worker> _stateWorkers = {};
  final Map<String, RxBool> _hostActivitySignals = {};
  Set<String> _readyHostIds = const {};
  int _s3Seq = 0;
  int _webdavSeq = 0;
  int _ftpSeq = 0;

  SessionEntry? byId(String id) => _entryById[id];

  String? hostIdOfSession(String sessionId) => byId(sessionId)?.host.id;

  int get activeCount => readyEntries.length;

  /// 查找指定主机当前处于 ready 状态的活跃会话（供主机列表标识、快捷 SFTP 与 S3 会话复用）。
  SessionEntry? activeSessionForHost(String hostId) {
    for (final e in readyEntries) {
      if (e.host.id == hostId) {
        return e;
      }
    }
    return null;
  }

  bool hasActiveSessionForHost(String hostId) {
    final signal = _hostActivitySignals.putIfAbsent(hostId, () => false.obs);
    return signal.value;
  }

  void _registerEntry(SessionEntry entry) {
    _entryById[entry.id] = entry;
    _stateWorkers[entry.id] = ever<SessionState>(
      entry.state,
      (_) => _rebuildEntryIndexes(),
    );
    _rebuildEntryIndexes();
  }

  void _unregisterEntry(SessionEntry entry) {
    _stateWorkers.remove(entry.id)?.dispose();
    _entryById.remove(entry.id);
    _rebuildEntryIndexes();
  }

  void _rebuildEntryIndexes() {
    final ready = <SessionEntry>[];
    final live = <SessionEntry>[];
    final inactive = <SessionEntry>[];
    final nextReadyHostIds = <String>{};

    for (final entry in entries) {
      final state = entry.state.value;
      if (state == SessionState.ready) {
        ready.add(entry);
        nextReadyHostIds.add(entry.host.id);
      }
      if (state == SessionState.disconnected || state == SessionState.failed) {
        inactive.add(entry);
      } else {
        live.add(entry);
      }
    }

    for (final hostId in {..._readyHostIds, ...nextReadyHostIds}) {
      final signal = _hostActivitySignals.putIfAbsent(hostId, () => false.obs);
      final isActive = nextReadyHostIds.contains(hostId);
      if (signal.value != isActive) signal.value = isActive;
    }
    _readyHostIds = nextReadyHostIds;
    _replaceEntriesIfChanged(readyEntries, ready);
    _replaceEntriesIfChanged(liveEntries, live);
    _replaceEntriesIfChanged(inactiveEntries, inactive);
  }

  static void _replaceEntriesIfChanged(
    RxList<SessionEntry> target,
    List<SessionEntry> next,
  ) {
    if (target.length == next.length) {
      var same = true;
      for (var i = 0; i < target.length; i++) {
        if (!identical(target[i], next[i])) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    target.assignAll(next);
  }

  /// 打开或复用一台 S3 主机的会话：
  /// - [createNew] 为 false（默认）时优先复用该主机最近的活跃 S3 会话，保留当前深层路径；
  /// - 传入非空 [initialPath] 时同步定位到目标路径；
  /// - [createNew] 为 true 时另起一条独立 S3 会话，方便同时停留多个深路径。
  SessionEntry openS3(
    HostRow host, {
    String? initialPath,
    bool createNew = false,
  }) {
    if (!createNew) {
      for (var i = entries.length - 1; i >= 0; i--) {
        final e = entries[i];
        if (e.isS3 &&
            e.host.id == host.id &&
            e.state.value == SessionState.ready) {
          e.host = host;
          e.hostRevision.value++;
          if (initialPath != null && initialPath.isNotEmpty) {
            final normalized = normalizeS3PanelPath(initialPath);
            if (e.s3Path.value != normalized) {
              e.s3Path.value = normalized;
              e.s3Entries.clear();
            }
          }
          return e;
        }
      }
    }
    final entry = SessionEntry.s3(
      host: host,
      id: 's3_sess_${++_s3Seq}_${host.id}',
      initialPath: initialPath ?? '/',
    );
    entries.add(entry);
    _registerEntry(entry);
    return entry;
  }

  /// 打开或复用一台 WebDAV 主机的会话：
  /// - [createNew] 为 false（默认）时优先复用该主机最近的活跃 WebDAV 会话，保留当前深层路径；
  /// - 传入非空 [initialPath] 时同步定位到目标路径；未传时默认落在该主机配置的根目录；
  /// - [createNew] 为 true 时另起一条独立 WebDAV 会话，方便同时停留多个深路径。
  SessionEntry openWebdav(
    HostRow host, {
    String? initialPath,
    bool createNew = false,
  }) {
    if (!createNew) {
      for (var i = entries.length - 1; i >= 0; i--) {
        final e = entries[i];
        if (e.isWebdav &&
            e.host.id == host.id &&
            e.state.value == SessionState.ready) {
          e.host = host;
          e.hostRevision.value++;
          if (initialPath != null && initialPath.isNotEmpty) {
            final normalized = normalizeWebdavPanelPath(initialPath);
            if (e.webdavPath.value != normalized) {
              e.webdavPath.value = normalized;
              e.webdavEntries.clear();
            }
          }
          return e;
        }
      }
    }
    var startPath = initialPath;
    if (startPath == null || startPath.isEmpty) {
      try {
        final parsed = parseWebdavEndpoint(host.hostname);
        startPath = webdavHomeWithin(parsed.mount, host.webdavSettings.root);
      } catch (_) {
        startPath = normalizeWebdavPanelPath(host.webdavSettings.root);
      }
    }
    final entry = SessionEntry.webdav(
      host: host,
      id: 'webdav_sess_${++_webdavSeq}_${host.id}',
      initialPath: startPath,
    );
    entries.add(entry);
    _registerEntry(entry);
    return entry;
  }

  /// 打开或复用一台 FTP/FTPS 主机的浏览会话。
  SessionEntry openFtp(HostRow host, {bool createNew = false}) {
    if (!createNew) {
      for (var i = entries.length - 1; i >= 0; i--) {
        final e = entries[i];
        if (e.isFtp &&
            e.host.id == host.id &&
            (e.state.value == SessionState.ready ||
                e.state.value == SessionState.connecting ||
                e.state.value == SessionState.failed)) {
          _syncFtpHost(e, host);
          return e;
        }
      }
    }
    final entry = SessionEntry.ftp(
      host: host,
      id: 'ftp_sess_${++_ftpSeq}_${host.id}',
    );
    entries.add(entry);
    _registerEntry(entry);
    return entry;
  }

  /// 主机配置更新后同步刷新关联存储会话的主机快照。
  void syncHostSnapshot(HostRow host) {
    for (final e in entries) {
      if (e.host.id != host.id) continue;
      if (e.isFtp) {
        _syncFtpHost(e, host);
      } else if (e.isStatelessStorage) {
        e.host = host;
        e.hostRevision.value++;
      }
    }
  }

  void _syncFtpHost(SessionEntry entry, HostRow host) {
    final changed = !_sameFtpConnection(entry.host, host);
    entry.host = host;
    entry.hostRevision.value++;
    if (!changed) {
      unawaited(_refreshFtpHostSnapshot(entry));
      return;
    }
    Engine.instance.ftp.close(entry.id);
    if (entry.state.value == SessionState.ready ||
        entry.state.value == SessionState.connecting ||
        entry.state.value == SessionState.failed) {
      entry.state.value = SessionState.connecting;
      unawaited(_reconnectFtp(entry));
    }
  }

  Future<void> _refreshFtpHostSnapshot(SessionEntry entry) async {
    try {
      await Engine.instance.ftp.open(entry.id, entry.host);
    } catch (_) {
      // A display-only edit should not make an otherwise healthy session fail.
    }
  }

  Future<void> _reconnectFtp(SessionEntry entry) async {
    try {
      await Engine.instance.ftp.open(entry.id, entry.host);
      if (!entries.contains(entry)) {
        Engine.instance.ftp.close(entry.id);
        return;
      }
      entry.reason.value = null;
      entry.state.value = SessionState.ready;
    } on EngineException catch (e) {
      if (entries.contains(entry)) {
        entry.reason.value = e.message;
        entry.state.value = SessionState.failed;
      }
    } catch (e) {
      if (entries.contains(entry)) {
        entry.reason.value = '$e';
        entry.state.value = SessionState.failed;
      }
    }
  }

  static bool _sameFtpConnection(HostRow a, HostRow b) =>
      a.hostname.trim() == b.hostname.trim() &&
      a.port == b.port &&
      a.user.trim() == b.user.trim() &&
      a.password == b.password &&
      a.ftpSettings.security == b.ftpSettings.security;

  /// 主机被删除时关闭其关联的 S3 会话，避免会话中心残留悬空条目。
  void closeS3ForHost(String hostId) {
    final toClose = entries
        .where((e) => e.isS3 && e.host.id == hostId)
        .toList();
    for (final e in toClose) {
      close(e);
    }
  }

  /// 主机被删除时关闭其关联的 WebDAV 会话。
  void closeWebdavForHost(String hostId) {
    final toClose = entries
        .where((e) => e.isWebdav && e.host.id == hostId)
        .toList();
    for (final e in toClose) {
      close(e);
    }
  }

  /// 主机被删除时关闭其关联 FTP 会话。
  void closeFtpForHost(String hostId) {
    final toClose = entries
        .where((e) => e.isFtp && e.host.id == hostId)
        .toList();
    for (final e in toClose) {
      close(e);
    }
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final worker in _stateWorkers.values) {
      worker.dispose();
    }
    _stateWorkers.clear();
    _entryById.clear();
    for (final e in entries) {
      e.dispose();
      if (e.isFtp) Engine.instance.ftp.close(e.id);
      if (!e.isStatelessStorage) e.session.dispose();
    }
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final e in entries) {
      e.existingMonitor?.onAppLifecycleChanged(state);
    }
    // 回前台立即探活（§5.4）；死链 → disconnected，页面横幅 + 重连。
    // FTP / S3 / WebDAV 走文件浏览器会话，不参与 SSH 探活。
    if (state == AppLifecycleState.resumed) {
      for (final e in entries) {
        if (!e.isStatelessStorage && e.state.value == SessionState.ready) {
          e.session.probe().then((alive) {
            if (!alive && e.state.value == SessionState.ready) {
              e.state.value = SessionState.disconnected;
              e.reason.value = 'probe';
            }
          });
        }
      }
    }
  }

  Future<SessionEntry> connect(HostRow host) async {
    final settings = Get.find<SettingsController>();
    ProxyConfig? socks5Proxy;
    if (Get.isRegistered<EasyTierController>() &&
        Get.isRegistered<HostsController>()) {
      socks5Proxy = await Get.find<EasyTierController>().resolveSshProxy(
        host,
        Get.find<HostsController>().hosts,
      );
    }
    // 已保存凭据随连接快照进引擎（§6.3：「每次询问」= 不传任何凭据）。
    final prompt = host.promptEveryTime;
    final useKey = host.authMethod == 'key';
    final session = await Engine.instance.ssh.connect(
      ConnectOptions(
        host: host.hostname,
        port: host.port,
        username: host.user,
        keepaliveSecs: settings.keepaliveSecs.value,
        password: !prompt && !useKey ? host.password : '',
        privateKeyPem: !prompt && useKey ? host.keyContent : '',
        privateKeyPassphrase: !prompt && useKey ? host.keyPassphrase : '',
        socks5Proxy: socks5Proxy,
      ),
    );
    final entry = SessionEntry(host: host, session: session);
    _wire(entry);
    entries.add(entry);
    _registerEntry(entry);
    return entry;
  }

  void _wire(SessionEntry entry) {
    final s = entry.session;
    entry.subscriptions.addAll([
      s.onState.listen((change) {
        entry.state.value = change.state;
        entry.reason.value = change.reason;
        if (change.state == SessionState.ready) {
          entry.hostKeyChallenge.value = null;
          entry.authChallenge.value = null;
          Get.find<HostsController>().recordConnect(entry.host.id);
        }
        if (change.state == SessionState.connecting) {
          entry.shellOpened = false;
        }
      }),
      s.onHostKey.listen((e) => entry.hostKeyChallenge.value = e),
      s.onAuth.listen((e) => entry.authChallenge.value = e),
      s.onData.listen((chunk) => _appendPreview(entry, chunk)),
      s.onExit.listen((_) {
        entry.state.value = SessionState.disconnected;
        entry.reason.value = 'exit';
      }),
    ]);
  }

  static final RegExp _ansiEscape = RegExp(
    r'\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])',
  );
  static const Duration _previewThrottle = Duration(milliseconds: 250);
  static const int _previewTailLimit = 512;

  void _appendPreview(SessionEntry entry, String chunk) {
    if (chunk.isEmpty) return;
    // 仅保留尾部片段，避免大块终端输出（cat/build log）把正则拖慢。
    if (chunk.length > _previewTailLimit) {
      entry._previewPending.clear();
      entry._previewPending.write(
        chunk.substring(chunk.length - _previewTailLimit),
      );
    } else {
      entry._previewPending.write(chunk);
      if (entry._previewPending.length > _previewTailLimit * 2) {
        final s = entry._previewPending.toString();
        entry._previewPending
          ..clear()
          ..write(s.substring(s.length - _previewTailLimit));
      }
    }
    final now = DateTime.now();
    final elapsed = now.difference(entry._lastPreviewFlush);
    if (elapsed >= _previewThrottle) {
      entry._previewTimer?.cancel();
      entry._previewTimer = null;
      _flushPreview(entry, now);
    } else {
      entry._previewTimer ??= Timer(_previewThrottle - elapsed, () {
        entry._previewTimer = null;
        _flushPreview(entry, DateTime.now());
      });
    }
  }

  void _flushPreview(SessionEntry entry, DateTime now) {
    entry._lastPreviewFlush = now;
    if (entry._previewPending.isEmpty) return;
    final raw = entry._previewPending.toString();
    entry._previewPending.clear();
    final cleaned = raw.replaceAll(_ansiEscape, '').replaceAll('\r', '\n');
    final lines = cleaned
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    final combined = [...entry.recentLines, ...lines];
    final tail = combined.length > 2
        ? combined.sublist(combined.length - 2)
        : combined;
    entry.recentLines.assignAll(tail);
  }

  Future<void> respondHostKey(SessionEntry entry, bool trust) {
    entry.hostKeyChallenge.value = null;
    return entry.session.respondHostKey(trust);
  }

  Future<void> submitPassword(
    SessionEntry entry,
    String password, {
    bool save = false,
  }) async {
    if (save) {
      final updated = entry.host.copyWith(
        password: password,
        promptEveryTime: false,
        authMethod: 'password',
      );
      await Get.find<HostsController>().updateHost(updated);
    }
    await entry.session.authPassword(password);
  }

  /// 私钥口令重试（认证卡片在 key 主机上输入的是口令而非密码）。
  Future<void> submitPassphrase(
    SessionEntry entry,
    String passphrase, {
    bool save = false,
  }) async {
    if (save) {
      final updated = entry.host.copyWith(keyPassphrase: passphrase);
      await Get.find<HostsController>().updateHost(updated);
    }
    await entry.session.authKey(
      entry.host.keyContent,
      passphrase: passphrase.isEmpty ? null : passphrase,
    );
  }

  Future<void> reconnect(SessionEntry entry) async {
    if (entry.isFtp) {
      try {
        await Engine.instance.ftp.open(entry.id, entry.host);
        entry.reason.value = null;
        entry.state.value = SessionState.ready;
      } on EngineException catch (e) {
        entry.reason.value = e.message;
        entry.state.value = SessionState.failed;
      } catch (e) {
        entry.reason.value = '$e';
        entry.state.value = SessionState.failed;
      }
      return;
    }
    if (entry.isStatelessStorage) return;
    await entry.session.reconnect();
  }

  void disconnect(SessionEntry entry) {
    if (entry.isStatelessStorage) {
      close(entry);
      return;
    }
    entry.session.disconnect();
  }

  void close(SessionEntry entry) {
    entry.dispose();
    if (entry.isFtp) Engine.instance.ftp.close(entry.id);
    if (!entry.isStatelessStorage) entry.session.dispose();
    entries.remove(entry);
    _unregisterEntry(entry);
  }
}
