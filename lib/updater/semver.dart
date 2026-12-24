/// 语义化版本号解析与比较（SemVer 2.0.0 第 11 条）。
///
/// 与桌面端 `winssh-pro/crates/winssh-updater/src/semver.rs` 及云函数
/// `compareSemver` 保持完全一致的解析和排序规则：
/// - 支持 `major.minor.patch` 及可选预发布段（如 `0.1.0-beta.1`）；
/// - 忽略前导 `v` 与 `+build` 元数据（适配 Flutter `1.0.0+1`）；
/// - 正式版高于同主次补丁号的任意预发布版；
/// - 预发布段按点拆分逐段比较：纯数字按数值比较，数字小于非数字，
///   前缀相同时段数少者更小。
library;

/// 解析后的语义化版本号。
class AppVersion implements Comparable<AppVersion> {
  const AppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.pre = const [],
  });

  final int major;
  final int minor;
  final int patch;

  /// 预发布段；为空表示正式版。
  final List<String> pre;

  /// 是否为预发布版本（如 `-dev.abc1234`、`-beta.1`）。
  bool get isPrerelease => pre.isNotEmpty;

  /// 解析 `0.0.6` / `v0.1.0-beta.1` / `1.0.0+1`。格式非法返回 `null`。
  static AppVersion? parse(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    while (trimmed.startsWith('v')) {
      trimmed = trimmed.substring(1);
    }
    // build metadata 不参与版本比较（Flutter 的 +buildNumber 也归此处）。
    final plusIndex = trimmed.indexOf('+');
    if (plusIndex >= 0) {
      trimmed = trimmed.substring(0, plusIndex);
    }

    String core;
    List<String> pre;
    final dashIndex = trimmed.indexOf('-');
    if (dashIndex >= 0) {
      core = trimmed.substring(0, dashIndex);
      final preRaw = trimmed.substring(dashIndex + 1);
      if (preRaw.isEmpty) return null;
      pre = preRaw.split('.');
      if (pre.any((segment) => segment.isEmpty)) return null;
    } else {
      core = trimmed;
      pre = const [];
    }

    final parts = core.split('.');
    if (parts.length != 3) return null;
    final major = _parseNonNegativeInt(parts[0]);
    final minor = _parseNonNegativeInt(parts[1]);
    final patch = _parseNonNegativeInt(parts[2]);
    if (major == null || minor == null || patch == null) return null;

    return AppVersion(major: major, minor: minor, patch: patch, pre: pre);
  }

  static int? _parseNonNegativeInt(String value) {
    if (value.isEmpty) return null;
    for (var i = 0; i < value.length; i++) {
      final code = value.codeUnitAt(i);
      if (code < 0x30 || code > 0x39) return null;
    }
    return int.tryParse(value);
  }

  @override
  int compareTo(AppVersion other) {
    final majorCmp = major.compareTo(other.major);
    if (majorCmp != 0) return majorCmp;
    final minorCmp = minor.compareTo(other.minor);
    if (minorCmp != 0) return minorCmp;
    final patchCmp = patch.compareTo(other.patch);
    if (patchCmp != 0) return patchCmp;

    if (pre.isEmpty && other.pre.isEmpty) return 0;
    // 正式版高于任何预发布版。
    if (pre.isEmpty) return 1;
    if (other.pre.isEmpty) return -1;

    final minLen = pre.length < other.pre.length ? pre.length : other.pre.length;
    for (var i = 0; i < minLen; i++) {
      final x = pre[i];
      final y = other.pre[i];
      if (x == y) continue;
      final numX = _parseNonNegativeInt(x);
      final numY = _parseNonNegativeInt(y);
      if (numX != null && numY != null) {
        final cmp = numX.compareTo(numY);
        if (cmp != 0) return cmp;
      } else if (numX != null) {
        // SemVer 2.0.0 §11.4.3：纯数字标识优先级低于非数字标识。
        return -1;
      } else if (numY != null) {
        return 1;
      } else {
        final cmp = x.compareTo(y);
        if (cmp != 0) return cmp;
      }
    }
    return pre.length.compareTo(other.pre.length);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;
  bool operator <(AppVersion other) => compareTo(other) < 0;
  bool operator >=(AppVersion other) => compareTo(other) >= 0;
  bool operator <=(AppVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      major == other.major &&
      minor == other.minor &&
      patch == other.patch &&
      _listEquals(pre, other.pre);

  @override
  int get hashCode => Object.hash(major, minor, patch, Object.hashAll(pre));

  @override
  String toString() {
    if (pre.isEmpty) return '$major.$minor.$patch';
    return '$major.$minor.$patch-${pre.join('.')}';
  }
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
