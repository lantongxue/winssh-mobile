import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../domain/models.dart';
import '../engine/api.dart';
import 'easytier_controller.dart';
import 'hosts_controller.dart';
import 'settings_controller.dart';

/// 会话条目：会话是全局对象，页面只是视图（§4.3）。
class SessionEntry {
  SessionEntry({required this.host, required this.session})
    : createdAt = DateTime.now();

  /// 连接时的主机快照。会话内改主机级偏好（如终端配色）时整份替换，
  /// 并递增 [hostRevision] 通知视图（桌面端会话面板同语义：先本会话生效再落库）。
  HostRow host;
  final hostRevision = 0.obs;
  final SshSessionApi session;
  final DateTime createdAt;

  final state = SessionState.connecting.obs;
  final reason = RxnString();
  final hostKeyChallenge = Rxn<HostKeyEvent>();
  final authChallenge = Rxn<AuthEvent>();
  final terminalTitle = RxnString();

  /// V2 会话中心迷你预览：剥离 ANSI 转义后的最近 2 行非空终端输出。
  final recentLines = <String>[].obs;

  /// 节流预览更新：高频终端输出期间限制至 4Hz，避免离屏会话页频繁重建。
  Timer? _previewTimer;
  final StringBuffer _previewPending = StringBuffer();
  DateTime _lastPreviewFlush = DateTime.fromMillisecondsSinceEpoch(0);

  String get id => session.id;

  /// 终端页是否正挂着该会话：主机密钥/认证交互由终端页内联呈现；
  /// 仅 SFTP 直连时由 SFTP 页负责弹确认/认证对话框。
  bool terminalAttached = false;
  bool shellOpened = false;
  final List<StreamSubscription<dynamic>> subscriptions = [];

  void dispose() {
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

  SessionEntry? byId(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  String? hostIdOfSession(String sessionId) => byId(sessionId)?.host.id;

  int get activeCount =>
      entries.where((e) => e.state.value == SessionState.ready).length;

  /// 查找指定主机当前处于 ready 状态的活跃会话（供主机列表洋红标识与快捷 SFTP 复用）。
  SessionEntry? activeSessionForHost(String hostId) {
    for (final e in entries) {
      if (e.host.id == hostId && e.state.value == SessionState.ready) {
        return e;
      }
    }
    return null;
  }

  bool hasActiveSessionForHost(String hostId) =>
      activeSessionForHost(hostId) != null;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final e in entries) {
      e.dispose();
      e.session.dispose();
    }
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 回前台立即探活（§5.4）；死链 → disconnected，页面横幅 + 重连。
    if (state == AppLifecycleState.resumed) {
      for (final e in entries) {
        if (e.state.value == SessionState.ready) {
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
      entry._previewTimer ??= Timer(
        _previewThrottle - elapsed,
        () {
          entry._previewTimer = null;
          _flushPreview(entry, DateTime.now());
        },
      );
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

  Future<void> reconnect(SessionEntry entry) => entry.session.reconnect();

  void disconnect(SessionEntry entry) => entry.session.disconnect();

  void close(SessionEntry entry) {
    entry.dispose();
    entry.session.dispose();
    entries.remove(entry);
  }
}
