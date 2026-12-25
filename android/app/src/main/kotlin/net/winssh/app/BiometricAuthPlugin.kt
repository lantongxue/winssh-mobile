package net.winssh.app

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Flutter MethodChannel (`net.winssh.app/biometric_auth`) 的 Android 原生实现。
 *
 * 直接调用 Android 框架 `BiometricPrompt` / `BiometricManager`（API 28+），
 * 无需切换 `FlutterFragmentActivity` 或引入 AppCompat 主题依赖：
 * - `checkAvailability`：检测硬件能力（指纹 / 面容 / 虹膜）与系统是否已录入生物特征；
 * - `authenticate`：拉起系统生物识别弹窗（仅生物识别，取消后回到 WinSSH 自身启动密码页）。
 */
class BiometricAuthPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private var activeCancellation: CancellationSignal? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkAvailability" -> handleCheckAvailability(result)
            "authenticate" -> handleAuthenticate(call, result)
            else -> result.notImplemented()
        }
    }

    private fun handleCheckAvailability(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success(
                mapOf(
                    "supported" to false,
                    "enrolled" to false,
                    "kinds" to emptyList<String>(),
                ),
            )
            return
        }

        val kinds = detectBiometricKinds()
        var supported = kinds.isNotEmpty()
        var enrolled = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val manager = activity.getSystemService(BiometricManager::class.java)
            if (manager != null) {
                val status = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    manager.canAuthenticate(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.BIOMETRIC_WEAK,
                    )
                } else {
                    @Suppress("DEPRECATION")
                    manager.canAuthenticate()
                }
                when (status) {
                    BiometricManager.BIOMETRIC_SUCCESS -> {
                        supported = true
                        enrolled = true
                    }
                    BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> {
                        supported = true
                        enrolled = false
                    }
                    else -> {
                        supported = false
                        enrolled = false
                    }
                }
            }
        } else {
            val keyguard = activity.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            enrolled = supported && (keyguard?.isDeviceSecure == true)
        }

        result.success(
            mapOf(
                "supported" to supported,
                "enrolled" to enrolled,
                "kinds" to kinds,
            ),
        )
    }

    private fun handleAuthenticate(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success(mapOf("status" to "not_available"))
            return
        }

        val title = call.argument<String>("title")?.trim().orEmpty().ifEmpty { "WinSSH" }
        val subtitle = call.argument<String>("subtitle")?.trim().orEmpty()
        val cancelLabel = call.argument<String>("cancelLabel")?.trim().orEmpty().ifEmpty { "Cancel" }

        activity.runOnUiThread {
            if (activity.isFinishing || activity.isDestroyed) {
                result.success(mapOf("status" to "error", "message" to "Activity unavailable"))
                return@runOnUiThread
            }

            activeCancellation?.cancel()
            val cancellationSignal = CancellationSignal()
            activeCancellation = cancellationSignal

            val replied = AtomicBoolean(false)
            fun finish(status: String, message: String? = null) {
                if (!replied.compareAndSet(false, true)) return
                if (activeCancellation === cancellationSignal) {
                    activeCancellation = null
                }
                val payload = mutableMapOf<String, Any>("status" to status)
                if (!message.isNullOrBlank()) {
                    payload["message"] = message
                }
                result.success(payload)
            }

            try {
                val builder = BiometricPrompt.Builder(activity)
                    .setTitle(title)
                    .setNegativeButton(cancelLabel, activity.mainExecutor) { _, _ ->
                        finish("canceled")
                    }
                if (subtitle.isNotEmpty()) {
                    builder.setSubtitle(subtitle)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.BIOMETRIC_WEAK,
                    )
                }

                val callback = object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                        finish("success")
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        val message = errString?.toString()
                        val mapped = when (errorCode) {
                            BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                            BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                            -> "canceled"

                            BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT,
                            BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT,
                            -> "lockout"

                            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS -> "not_enrolled"

                            BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
                            BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE,
                            BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL,
                            -> "not_available"

                            else -> "error"
                        }
                        finish(mapped, message)
                    }

                    override fun onAuthenticationFailed() {
                        // 系统弹窗仍保持打开允许继续重试；最终成功/取消/锁定由回调统一收敛。
                    }
                }

                builder.build().authenticate(cancellationSignal, activity.mainExecutor, callback)
            } catch (e: Exception) {
                finish("error", e.message)
            }
        }
    }

    private fun detectBiometricKinds(): List<String> {
        val pm = activity.packageManager
        val kinds = mutableListOf<String>()
        if (pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)) {
            kinds.add("fingerprint")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            if (pm.hasSystemFeature(PackageManager.FEATURE_FACE)) {
                kinds.add("face")
            }
            if (pm.hasSystemFeature(PackageManager.FEATURE_IRIS)) {
                kinds.add("iris")
            }
        }
        return kinds
    }

    fun dispose() {
        activeCancellation?.cancel()
        activeCancellation = null
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL_NAME = "net.winssh.app/biometric_auth"
    }
}
