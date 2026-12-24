package net.winssh.app

import androidx.core.content.FileProvider

/**
 * 专用于自动更新 APK 安装的 FileProvider 子类。
 *
 * 独立子类 + 独立 authority (`${applicationId}.update_provider`) 避免与
 * `share_plus` 等三方插件自带的 FileProvider 产生 Manifest 合并冲突。
 */
class UpdateFileProvider : FileProvider()
