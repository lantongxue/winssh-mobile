import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';

import '../ui/toast.dart';

/// 系统分享面板（OS 层，§7.0 允许的平台差异）。
Future<void> shareFile(String path, {String? text}) async {
  try {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], text: text),
    );
  } catch (_) {
    AppToast.error('share.unsupported'.tr);
  }
}
