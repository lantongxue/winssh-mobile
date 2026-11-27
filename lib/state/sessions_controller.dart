import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../native/api.dart';
import 'hosts_controller.dart';
import 'settings_controller.dart';

/// 会话条目：会话是全局对象，页面只是视图（§4.3）。
class SessionEntry {
  SessionEntry({
    required this.host,
    required this.session,
  }) : createdAt = DateTime.now();

  final HostRow host;
  final SshSessionApi session;
  final DateTime createdAt;

  final state = SessionState.connecting.obs;
  final reason = RxnString();
  final hostKeyChallenge = Rxn<HostKeyEvent>();
  final authChallenge = Rxn<AuthEvent>();
  final interactiveChallenge = Rxn<InteractiveEvent>();
  final terminalTitle = RxnString();

  String get id => session.id;
  bool autoAuthTried = false;
  bool shellOpened = false;
  final List<StreamSubscription<dynamic>> subscriptions = [];

  void dispose() {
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
    final session = await Native.instance.ssh.connect(
      ConnectOptions(
        host: host.hostname,
        port: host.port,
        username: host.user,
        keepaliveSecs: settings.keepaliveSecs.value,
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
          entry.interactiveChallenge.value = null;
          Get.find<HostsController>().recordConnect(entry.host.id);
        }
        if (change.state == SessionState.connecting) {
          entry.autoAuthTried = false;
          entry.shellOpened = false;
        }
      }),
      s.onHostKey.listen((e) => entry.hostKeyChallenge.value = e),
      s.onAuth.listen((e) {
        entry.authChallenge.value = e;
        _maybeAutoAuth(entry, e);
      }),
      s.onInteractive.listen((e) => entry.interactiveChallenge.value = e),
      s.onExit.listen((_) {
        entry.state.value = SessionState.disconnected;
        entry.reason.value = 'exit';
      }),
    ]);
  }

  /// profile 有保存凭据 → 自动尝试；失败后不再自动重试（§5.3）。
  void _maybeAutoAuth(SessionEntry entry, AuthEvent event) {
    if (entry.autoAuthTried || event.failure != null) return;
    final host = entry.host;
    if (host.promptEveryTime) return;
    if (host.authMethod == 'password' && host.password.isNotEmpty) {
      entry.autoAuthTried = true;
      entry.session.authPassword(host.password);
    } else if (host.authMethod == 'key' && host.keyContent.isNotEmpty) {
      entry.autoAuthTried = true;
      entry.session.authKey(
        host.keyContent,
        passphrase: host.keyPassphrase.isEmpty ? null : host.keyPassphrase,
      );
    }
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

  Future<void> submitInteractive(SessionEntry entry, List<String> answers) =>
      entry.session.respondInteractive(answers);

  Future<void> reconnect(SessionEntry entry) {
    entry.autoAuthTried = false;
    return entry.session.reconnect();
  }

  void disconnect(SessionEntry entry) => entry.session.disconnect();

  void close(SessionEntry entry) {
    entry.dispose();
    entry.session.dispose();
    entries.remove(entry);
  }
}