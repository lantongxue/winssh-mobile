package net.winssh.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Flutter MethodChannel (`net.winssh.app/app_updater`) 的 Android 原生实现。
 *
 * 提供三项能力：
 * - `getAppInfo`：读取真实 `versionName`、`versionCode` 与 `Build.SUPPORTED_ABIS`；
 * - `installApk`：检查并申请 `REQUEST_INSTALL_PACKAGES`，经 `UpdateFileProvider`
 *   授权 `content://` URI 拉起系统包安装器；
 * - `openUrl`：用系统浏览器打开外部发布页。
 */
class AppUpdaterPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    private data class PendingInstall(
        val file: File,
        val result: MethodChannel.Result,
    )

    private var pendingInstall: PendingInstall? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getAppInfo" -> handleGetAppInfo(result)
            "installApk" -> handleInstallApk(call, result)
            "openUrl" -> handleOpenUrl(call, result)
            else -> result.notImplemented()
        }
    }

    private fun handleGetAppInfo(result: MethodChannel.Result) {
        try {
            val pm = activity.packageManager
            val packageName = activity.packageName
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(packageName, 0)
            }
            val versionName = info.versionName?.trim().orEmpty().ifEmpty { "1.0.0" }
            val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode.toString()
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toString()
            }
            val abis = Build.SUPPORTED_ABIS.filter { it.isNotBlank() }
            val primaryArch = mapAbiToArch(abis.firstOrNull())
            result.success(
                mapOf(
                    "version" to versionName,
                    "buildNumber" to buildNumber,
                    "os" to "android",
                    "arch" to primaryArch,
                    "supportedAbis" to abis,
                ),
            )
        } catch (e: Exception) {
            result.error("APP_INFO_FAILED", e.message ?: "无法读取应用版本信息", null)
        }
    }

    private fun handleInstallApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")?.trim().orEmpty()
        if (path.isEmpty()) {
            result.success(mapOf("status" to "failed", "message" to "APK 路径为空"))
            return
        }
        val file = File(path)
        if (!file.isFile) {
            result.success(mapOf("status" to "failed", "message" to "安装包文件不存在"))
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            pendingInstall?.result?.success(
                mapOf("status" to "permission_denied", "message" to "已有新的安装请求"),
            )
            pendingInstall = PendingInstall(file = file, result = result)
            try {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}"),
                )
                @Suppress("DEPRECATION")
                activity.startActivityForResult(settingsIntent, INSTALL_PERMISSION_REQUEST_CODE)
            } catch (e: Exception) {
                pendingInstall = null
                result.success(
                    mapOf(
                        "status" to "failed",
                        "message" to (e.message ?: "无法打开安装权限设置页"),
                    ),
                )
            }
            return
        }

        launchApkInstaller(file, result)
    }

    fun onActivityResult(requestCode: Int, @Suppress("UNUSED_PARAMETER") resultCode: Int): Boolean {
        if (requestCode != INSTALL_PERMISSION_REQUEST_CODE) return false
        val pending = pendingInstall ?: return true
        pendingInstall = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            pending.result.success(
                mapOf(
                    "status" to "permission_denied",
                    "message" to "未授予安装未知应用权限",
                ),
            )
            return true
        }
        launchApkInstaller(pending.file, pending.result)
        return true
    }

    private fun launchApkInstaller(file: File, result: MethodChannel.Result) {
        try {
            val authority = "${activity.packageName}.update_provider"
            val contentUri = FileProvider.getUriForFile(activity, authority, file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, APK_MIME_TYPE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(intent)
            result.success(mapOf("status" to "launched"))
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "status" to "failed",
                    "message" to (e.message ?: "拉起系统安装器失败"),
                ),
            )
        }
    }

    private fun handleOpenUrl(call: MethodCall, result: MethodChannel.Result) {
        val rawUrl = call.argument<String>("url")?.trim().orEmpty()
        val uri = Uri.parse(rawUrl)
        val scheme = uri.scheme?.lowercase()
        if (scheme != "https" && scheme != "http") {
            result.success(false)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun mapAbiToArch(abi: String?): String = when (abi?.lowercase()) {
        "arm64-v8a" -> "arm64"
        "armeabi-v7a", "armeabi" -> "armv7"
        "x86_64" -> "x64"
        "x86" -> "x86"
        else -> "arm64"
    }

    fun dispose() {
        pendingInstall = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL_NAME = "net.winssh.app/app_updater"
        private const val APK_MIME_TYPE = "application/vnd.android.package-archive"
        private const val INSTALL_PERMISSION_REQUEST_CODE = 41082
    }
}
