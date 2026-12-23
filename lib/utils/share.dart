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

/// 通过系统分享面板分享文本/链接（如 S3 预签名外链）。
Future<void> shareText(String text, {String? subject}) async {
  try {
    await SharePlus.instance.share(
      ShareParams(text: text, subject: subject),
    );
  } catch (_) {
    AppToast.error('share.unsupported'.tr);
  }
}
