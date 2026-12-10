package net.winssh.app

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter MethodChannel (`net.winssh.app/easytier_vpn`) 的 Android 原生实现。
 */
class EasyTierVpnPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())

    private data class PendingStart(
        val instanceId: String,
        val networkName: String,
        val ipv4: String,
        val proxyNetworks: List<String>,
        val mtu: Int,
        val result: MethodChannel.Result,
    )

    private var pendingStart: PendingStart? = null
    private var cancelActiveLaunch: (() -> Unit)? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startTun" -> handleStartTun(call, result)
            "stopTun" -> handleStopTun(result)
            "getTunStatus" -> handleGetTunStatus(result)
            "updateTunRoutes" -> handleUpdateTunRoutes(call, result)
            else -> result.notImplemented()
        }
    }

    private fun handleStartTun(call: MethodCall, result: MethodChannel.Result) {
        val instanceId = call.argument<String>("instanceId")?.trim().orEmpty()
        val networkName = call.argument<String>("networkName")?.trim().orEmpty()
        val ipv4 = call.argument<String>("ipv4")?.trim().orEmpty()
        val proxyNetworks = call.argument<List<String>>("proxyNetworks") ?: emptyList()
        val mtu = call.argument<Int>("mtu") ?: 1380

        if (instanceId.isEmpty()) {
            result.error("INVALID_ARGS", "instanceId 不能为空", null)
            return
        }

        val request = PendingStart(
            instanceId = instanceId,
            networkName = networkName,
            ipv4 = ipv4.ifEmpty { "10.144.144.254/24" },
            proxyNetworks = proxyNetworks,
            mtu = mtu,
            result = result,
        )

        val prepareIntent = VpnService.prepare(activity)
        if (prepareIntent != null) {
            pendingStart?.result?.error("CANCELLED", "已有新的 VPN 启动请求", null)
            pendingStart = request
            @Suppress("DEPRECATION")
            activity.startActivityForResult(prepareIntent, VPN_PERMISSION_REQUEST_CODE)
            return
        }

        launchVpnService(request)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != VPN_PERMISSION_REQUEST_CODE) return false
        val pending = pendingStart ?: return true
        pendingStart = null
        if (resultCode != Activity.RESULT_OK) {
            pending.result.success(
                mapOf(
                    "started" to false,
                    "message" to "用户取消了系统 VPN 授权",
                ),
            )
            return true
        }
        launchVpnService(pending)
        return true
    }

    private fun launchVpnService(request: PendingStart) {
        cancelActiveLaunch?.invoke()
        cancelActiveLaunch = null

        val serviceIntent = Intent(activity, EasyTierVpnService::class.java).apply {
            action = EasyTierVpnService.ACTION_START
            putExtra(EasyTierVpnService.EXTRA_NETWORK_NAME, request.networkName)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.startForegroundService(serviceIntent)
        } else {
            activity.startService(serviceIntent)
        }

        var completed = false
        val timeoutRunnable = Runnable {
            if (!completed) {
                completed = true
                cancelActiveLaunch = null
                request.result.error("VPN_TIMEOUT", "等待 Android VpnService 启动超时", null)
            }
        }
        cancelActiveLaunch = {
            if (!completed) {
                completed = true
                mainHandler.removeCallbacks(timeoutRunnable)
                request.result.success(
                    mapOf(
                        "started" to false,
                        "message" to "VPN 启动已被取消",
                    ),
                )
            }
        }
        mainHandler.postDelayed(timeoutRunnable, 6000L)

        EasyTierVpnService.whenReady { service ->
            if (completed) return@whenReady
            completed = true
            cancelActiveLaunch = null
            mainHandler.removeCallbacks(timeoutRunnable)
            try {
                val fd = service.establishTunnel(
                    instanceId = request.instanceId,
                    networkName = request.networkName,
                    ipv4Cidr = request.ipv4,
                    proxyRoutes = request.proxyNetworks,
                    mtu = request.mtu,
                )
                request.result.success(
                    mapOf(
                        "started" to true,
                        "tunFd" to fd,
                        "ipv4" to request.ipv4,
                    ),
                )
            } catch (e: Exception) {
                service.stopTunnel()
                request.result.error("VPN_ESTABLISH_FAILED", e.message ?: "创建 TUN 接口失败", null)
            }
        }
    }

    private fun handleUpdateTunRoutes(call: MethodCall, result: MethodChannel.Result) {
        val service = EasyTierVpnService.activeInstance
        if (service == null || !EasyTierVpnService.isRunning) {
            result.success(mapOf("started" to false, "message" to "VPN 服务未运行"))
            return
        }
        val instanceId = call.argument<String>("instanceId")?.trim()
            ?: EasyTierVpnService.currentInstanceId
            ?: ""
        val ipv4 = call.argument<String>("ipv4")?.trim().orEmpty()
        val routes = call.argument<List<String>>("routes") ?: emptyList()
        val mtu = call.argument<Int>("mtu") ?: 1380

        try {
            val fd = service.establishTunnel(
                instanceId = instanceId,
                networkName = service.currentNetworkName ?: instanceId,
                ipv4Cidr = ipv4,
                proxyRoutes = routes,
                mtu = mtu,
            )
            result.success(
                mapOf(
                    "started" to true,
                    "tunFd" to fd,
                    "ipv4" to ipv4,
                ),
            )
        } catch (e: Exception) {
            result.error("VPN_UPDATE_FAILED", e.message ?: "更新 TUN 路由失败", null)
        }
    }

    private fun handleStopTun(result: MethodChannel.Result) {
        pendingStart?.let { pending ->
            pendingStart = null
            pending.result.success(
                mapOf(
                    "started" to false,
                    "message" to "VPN 启动已被取消",
                ),
            )
        }
        cancelActiveLaunch?.invoke()
        cancelActiveLaunch = null
        EasyTierVpnService.clearPendingReadyCallbacks()
        EasyTierVpnService.activeInstance?.stopTunnel()
        val stopIntent = Intent(activity, EasyTierVpnService::class.java).apply {
            action = EasyTierVpnService.ACTION_STOP
        }
        try {
            activity.stopService(stopIntent)
        } catch (_: Exception) {
        }
        result.success(true)
    }

    private fun handleGetTunStatus(result: MethodChannel.Result) {
        result.success(
            mapOf(
                "running" to EasyTierVpnService.isRunning,
                "activeInstanceId" to EasyTierVpnService.currentInstanceId,
            ),
        )
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL_NAME = "net.winssh.app/easytier_vpn"
        private const val VPN_PERMISSION_REQUEST_CODE = 41081
    }
}
