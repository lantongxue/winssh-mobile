/// 路由表（design-v1.md §4.2）。紧凑壳三 tab 各持导航栈（GetX 嵌套导航），
/// 常规壳内容栏单栈；页面在栈内保持挂载与状态。
abstract final class Routes {
  static const String root = '/';
  static const String welcome = '/welcome';

  static const String hosts = '/hosts';
  static const String hostEdit = '/hosts/edit';
  static const String easytier = '/easytier';
  static const String s3 = '/s3';
  static const String webdav = '/webdav';

  static const String sessions = '/sessions';
  static const String session = '/session';
  static const String monitor = '/monitor';
  static const String sftp = '/sftp';
  static const String ftp = '/ftp';
  static const String transfers = '/transfers';

  static const String settings = '/settings';
  static const String appLock = '/settings/app-lock';
  static const String appLockSetup = '/settings/app-lock/setup';
  static const String knownHosts = '/settings/known-hosts';
  static const String keys = '/settings/keys';
  static const String backup = '/settings/backup';
  static const String backupSync = '/settings/backup/sync';
  static const String downloads = '/settings/downloads';
  static const String about = '/settings/about';

  static const String gallery = '/gallery';
}

/// 嵌套导航器 id：1 主机 / 2 会话 / 3 设置 / 10 常规壳内容栏。
abstract final class NavIds {
  static const int hosts = 1;
  static const int sessions = 2;
  static const int settings = 3;
  static const int content = 10;
}
