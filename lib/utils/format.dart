import 'package:get/get.dart';
import 'package:intl/intl.dart';

/// 展示格式化工具（字节 / 时间 / 权限），双端同一口径。
abstract final class Fmt {
  /// 字节数 → 人话（B / KB / MB / GB，1 位小数）。
  static String bytes(num size) {
    if (size < 1024) return '$size B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = size.toDouble();
    var unit = -1;
    do {
      value /= 1024;
      unit++;
    } while (value >= 1024 && unit < units.length - 1);
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
  }

  /// 剩余秒数 → 人话。
  static String eta(int seconds) {
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) return '${seconds ~/ 60}m ${seconds % 60}s';
    return '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m';
  }

  /// 相对时间（列表行弱文本）。
  static String relativeTime(DateTime time) {
    final local = time.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);
    if (diff.inSeconds < 60) return 'time.justNow'.tr;
    if (diff.inMinutes < 60) {
      return 'time.minutesAgo'.trParams({'n': '${diff.inMinutes}'});
    }
    if (diff.inHours < 24 && now.day == local.day) {
      return 'time.hoursAgo'.trParams({'n': '${diff.inHours}'});
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (yesterday.day == local.day &&
        yesterday.month == local.month &&
        yesterday.year == local.year) {
      return 'time.yesterdayAt'.trParams({'t': _hm(local)});
    }
    if (diff.inDays < 7) {
      return 'time.daysAgo'.trParams({'n': '${diff.inDays}'});
    }
    return _date(local);
  }

  static String dateTime(DateTime time) {
    final local = time.toLocal();
    return '${_date(local)} ${_hm(local)}';
  }

  static final Map<String, DateFormat> _hmCache = {};
  static final Map<String, DateFormat> _dateCache = {};

  static String _locale() =>
      Get.locale?.languageCode == 'zh' ? 'zh_CN' : 'en_US';

  static String _hm(DateTime t) {
    final loc = _locale();
    final fmt = _hmCache[loc] ??= DateFormat.Hm(loc);
    return fmt.format(t);
  }

  static String _date(DateTime t) {
    final loc = _locale();
    final fmt = _dateCache[loc] ??= DateFormat.MMMd(loc);
    return fmt.format(t);
  }

  /// Unix mode → `rwxr-xr-x` 形式（含类型位）。
  static String mode(int mode, {bool isDir = false, bool isLink = false}) {
    final type = isLink
        ? 'l'
        : isDir
        ? 'd'
        : '-';
    String triplet(int shift) {
      final v = (mode >> shift) & 7;
      return '${v & 4 != 0 ? 'r' : '-'}${v & 2 != 0 ? 'w' : '-'}${v & 1 != 0 ? 'x' : '-'}';
    }

    return '$type${triplet(6)}${triplet(3)}${triplet(0)}';
  }

  /// Unix mode → 八进制（如 0644）。
  static String modeOctal(int mode) =>
      (mode & 0xFFF).toRadixString(8).padLeft(4, '0');
}
