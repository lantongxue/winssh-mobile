import 'package:get/get.dart';

import '../features/easytier/easytier_console_page.dart';
import '../features/hosts/host_edit_page.dart';
import '../features/hosts/hosts_page.dart';
import '../features/lock/app_lock_settings_page.dart';
import '../features/lock/app_lock_setup_page.dart';
import '../features/monitor/monitor_page.dart';
import '../features/s3/s3_page.dart';
import '../features/sessions/sessions_page.dart';
import '../features/settings/about_page.dart';
import '../features/settings/backup_sync_page.dart';
import '../features/settings/downloads_page.dart';
import '../features/settings/keys_page.dart';
import '../features/settings/known_hosts_page.dart';
import '../features/settings/settings_page.dart';
import '../features/sftp/sftp_page.dart';
import '../features/terminal/terminal_page.dart';
import '../features/transfers/transfers_page.dart';
import '../features/webdav/webdav_page.dart';
import '../routes.dart';
import '../ui/gallery.dart';
import 'welcome_page.dart';

/// 主机 tab 栈：hosts → host-edit / session / s3 → sftp → transfers → downloads / backup（空态恢复）。
List<GetPage> hostTabPages() => [
  GetPage(name: Routes.hosts, page: () => const HostsPage()),
  _hostEditPage(),
  GetPage(name: Routes.easytier, page: () => const EasyTierConsolePage()),
  GetPage(name: Routes.s3, page: () => const S3Page()),
  GetPage(name: Routes.webdav, page: () => const WebdavPage()),
  _sessionPage(),
  _monitorPage(),
  _sftpPage(),
  _ftpPage(),
  _transfersPage(),
  GetPage(name: Routes.downloads, page: () => const DownloadsPage()),
  // 保留旧路径作为兼容别名，但不再提供本地导出/导入页。
  GetPage(name: Routes.backup, page: () => const BackupSyncPage()),
  GetPage(name: Routes.backupSync, page: () => const BackupSyncPage()),
];

/// 会话 tab 栈：sessions → session / s3 → sftp / host-edit → transfers → downloads。
List<GetPage> sessionTabPages() => [
  GetPage(name: Routes.sessions, page: () => const SessionsPage()),
  GetPage(name: Routes.s3, page: () => const S3Page()),
  GetPage(name: Routes.webdav, page: () => const WebdavPage()),
  _hostEditPage(),
  _sessionPage(),
  _monitorPage(),
  _sftpPage(),
  _ftpPage(),
  _transfersPage(),
  GetPage(name: Routes.downloads, page: () => const DownloadsPage()),
];

/// 设置 tab 栈：settings → 各子页。
List<GetPage> settingsTabPages() => [
  GetPage(name: Routes.settings, page: () => const SettingsPage()),
  GetPage(name: Routes.appLock, page: () => const AppLockSettingsPage()),
  GetPage(name: Routes.appLockSetup, page: () => const AppLockSetupPage()),
  GetPage(name: Routes.knownHosts, page: () => const KnownHostsPage()),
  GetPage(name: Routes.keys, page: () => const KeysPage()),
  // 保留旧路径作为兼容别名，但不再提供本地导出/导入页。
  GetPage(name: Routes.backup, page: () => const BackupSyncPage()),
  GetPage(name: Routes.backupSync, page: () => const BackupSyncPage()),
  GetPage(name: Routes.downloads, page: () => const DownloadsPage()),
  GetPage(name: Routes.about, page: () => const AboutPage()),
  GetPage(name: Routes.gallery, page: () => const GalleryPage()),
];

/// 常规壳内容栏栈（§4.1）。
List<GetPage> contentPages() => [
  GetPage(name: Routes.welcome, page: () => const WelcomePage()),
  GetPage(name: Routes.easytier, page: () => const EasyTierConsolePage()),
  GetPage(name: Routes.s3, page: () => const S3Page()),
  GetPage(name: Routes.webdav, page: () => const WebdavPage()),
  _sessionPage(),
  _monitorPage(),
  _sftpPage(),
  _ftpPage(),
  _hostEditPage(),
  _transfersPage(),
  GetPage(name: Routes.sessions, page: () => const SessionsPage()),
  GetPage(name: Routes.settings, page: () => const SettingsPage()),
  GetPage(name: Routes.appLock, page: () => const AppLockSettingsPage()),
  GetPage(name: Routes.appLockSetup, page: () => const AppLockSetupPage()),
  GetPage(name: Routes.knownHosts, page: () => const KnownHostsPage()),
  GetPage(name: Routes.keys, page: () => const KeysPage()),
  // 保留旧路径作为兼容别名，但不再提供本地导出/导入页。
  GetPage(name: Routes.backup, page: () => const BackupSyncPage()),
  GetPage(name: Routes.backupSync, page: () => const BackupSyncPage()),
  GetPage(name: Routes.downloads, page: () => const DownloadsPage()),
  GetPage(name: Routes.about, page: () => const AboutPage()),
  GetPage(name: Routes.gallery, page: () => const GalleryPage()),
];

GetPage _hostEditPage() => GetPage(
  name: Routes.hostEdit,
  page: () => const HostEditPage(),
  binding: BindingsBuilder(() {
    Get.lazyPut(() => HostEditController());
  }),
);

GetPage _sessionPage() => GetPage(
  name: Routes.session,
  page: () => const TerminalPage(),
  binding: BindingsBuilder(() {
    Get.lazyPut(() => TerminalController());
  }),
);

GetPage _monitorPage() =>
    GetPage(name: Routes.monitor, page: () => const MonitorPage());

GetPage _sftpPage() => GetPage(
  name: Routes.sftp,
  page: () => const SftpPage(),
  binding: BindingsBuilder(() {
    Get.lazyPut(() => SftpController());
  }),
);

GetPage _transfersPage() =>
    GetPage(name: Routes.transfers, page: () => const TransfersPage());

GetPage _ftpPage() => GetPage(
  name: Routes.ftp,
  page: () => SftpPage(controllerTag: _ftpControllerTag()),
  binding: BindingsBuilder(() {
    Get.lazyPut(() => SftpController(), tag: _ftpControllerTag());
  }),
);

String _ftpControllerTag() {
  final args = Get.arguments;
  final sessionId = args is Map ? args['sessionId'] : null;
  return sessionId is String && sessionId.isNotEmpty
      ? 'ftp:$sessionId'
      : 'ftp:route';
}
