import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';

import '../ui/toast.dart';

/// 当前平台是否支持在系统文件管理器中定位并打开本地目录（桌面端）。
bool get supportsRevealInFolder =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

/// 系统分享面板（OS 层，§7.0 允许的平台差异；通过文件句柄零拷贝分享大文件）。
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

/// 在系统文件管理器中打开目录或选中目标文件（Windows Explorer / macOS Finder / Linux）。
Future<void> revealInFolder(String path) async {
  if (path.trim().isEmpty) return;
  if (!supportsRevealInFolder) {
    await copyFilePath(path);
    return;
  }
  try {
    final isDir = await FileSystemEntity.isDirectory(path);
    final fileExists = !isDir && await File(path).exists();
    final dirPath = isDir ? path : File(path).parent.path;

    if (Platform.isWindows) {
      if (fileExists) {
        final normalized = path.replaceAll('/', '\\');
        await Process.run('explorer.exe', ['/select,$normalized']);
      } else {
        final normalized = dirPath.replaceAll('/', '\\');
        await Process.run('explorer.exe', [normalized]);
      }
      return;
    }
    if (Platform.isMacOS) {
      if (fileExists) {
        await Process.run('open', ['-R', path]);
      } else {
        await Process.run('open', [dirPath]);
      }
      return;
    }
    if (Platform.isLinux) {
      await Process.run('xdg-open', [dirPath]);
      return;
    }
  } catch (_) {
    await copyFilePath(path);
  }
}

/// 复制本地路径到剪贴板并给出反馈。
Future<void> copyFilePath(String path) async {
  await Clipboard.setData(ClipboardData(text: path));
  AppToast.success('transfers.pathCopied'.tr);
}
