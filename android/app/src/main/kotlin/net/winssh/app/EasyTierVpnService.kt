package net.winssh.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import java.net.Inet4Address
import java.net.InetAddress

/**
 * EasyTier Android TUN 模式 VpnService。
 *
 * 负责创建系统虚拟网卡接口并将 `ParcelFileDescriptor.fd` 借给 Rust `easytier_ffi`
 * （上游 `easytier` 显式配置了 `close_fd_on_drop(false)`，由本服务独占 fd 生命周期并在断开时关闭），
 * 同时以低干扰前台服务保活，并通过 `addDisallowedApplication(packageName)`
 * 防止 EasyTier 自身底层的 UDP/TCP 隧道流量回环进 TUN。
 */
class EasyTierVpnService : VpnService() {

    private var tunInterface: ParcelFileDescriptor? = null

    @Volatile
    var currentNetworkName: String? = null
        private set

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        notifyReady(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            stopTunnel()
            return START_NOT_STICKY
        }
        val label = intent.getStringExtra(EXTRA_NETWORK_NAME).orEmpty()
        currentNetworkName = label.ifEmpty { "EasyTier" }
        ensureForeground(currentNetworkName ?: "EasyTier")
        activeInstance = this
        notifyReady(this)
        return START_NOT_STICKY
    }

    override fun onRevoke() {
        Log.i(TAG, "VPN permission revoked by system")
        stopTunnel()
        super.onRevoke()
    }

    override fun onDestroy() {
        closeTunInterface()
        clearForegroundNotification()
        if (activeInstance === this) {
            activeInstance = null
        }
        currentInstanceId = null
        currentNetworkName = null
        isRunning = false
        super.onDestroy()
    }

    /**
     * 建立或重建 TUN 虚拟网卡，直接返回 `tunInterface.fd` 供 Rust `et_set_tun_fd` 借用。
     *
     * 注意：绝不能在此处 `dup().detachFd()`。上游 `easytier` 在 `create_dev_for_mobile` 中设置了
     * `config.close_fd_on_drop(false)`，Rust 停止实例时不会 `close(tun_fd)`；若传入未追踪的 dup fd，
     * 会导致进程内永久残留一个指向 `/dev/tun` 的打开 fd，Android 系统会因此一直维持 VPN 连接
     * 与通知栏 VPN 图标不消失。
     */
    @Synchronized
    fun establishTunnel(
        instanceId: String,
        networkName: String,
        ipv4Cidr: String,
        proxyRoutes: List<String>,
        mtu: Int,
    ): Int {
        val displayName = networkName.ifEmpty { currentNetworkName ?: instanceId }
        currentNetworkName = displayName
        ensureForeground(displayName)

        val (addr, prefixLen) = parseIpv4Cidr(ipv4Cidr)
            ?: throw IllegalArgumentException("无效的虚拟 IPv4 地址: $ipv4Cidr")

        val builder = Builder()
            .setSession("WinSSH EasyTier · $displayName")
            .setBlocking(false)
            .setMtu(mtu.coerceIn(576, 1500))
            .addAddress(addr, prefixLen)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        // 路由：虚拟子网本身 + 远端/本地代理子网 CIDR
        val subnetBase = maskIpv4(addr, prefixLen)
        builder.addRoute(subnetBase, prefixLen)

        for (rawRoute in proxyRoutes) {
            val parsed = parseIpv4Cidr(rawRoute) ?: continue
            val routeBase = maskIpv4(parsed.first, parsed.second)
            try {
                builder.addRoute(routeBase, parsed.second)
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "Skipping invalid route $rawRoute: ${e.message}")
            }
        }

        // 排除自身包名，避免 EasyTier 自身底层连接回环进 TUN 接口。
        try {
            builder.addDisallowedApplication(packageName)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to disallow self package: ${e.message}")
        }

        val newPfd = builder.establish()
            ?: throw IllegalStateException("系统未能建立 VPN 接口（权限可能已被回收）")

        val oldPfd = tunInterface
        tunInterface = newPfd
        try {
            oldPfd?.close()
        } catch (_: Exception) {
        }

        currentInstanceId = instanceId
        isRunning = true

        return newPfd.fd
    }

    @Synchronized
    fun stopTunnel() {
        closeTunInterface()
        if (activeInstance === this) {
            activeInstance = null
        }
        currentInstanceId = null
        currentNetworkName = null
        isRunning = false
        clearForegroundNotification()
        stopSelf()
    }

    private fun clearForegroundNotification() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        try {
            getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    private fun closeTunInterface() {
        try {
            tunInterface?.close()
        } catch (_: Exception) {
        }
        tunInterface = null
    }

    private fun ensureForeground(networkName: String) {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager != null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "EasyTier VPN",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "WinSSH EasyTier 组网虚拟网卡后台保活通知"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(this, 0, it, pendingFlags)
        }

        val notificationBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = notificationBuilder
            .setContentTitle("WinSSH EasyTier")
            .setContentText("已连接虚拟网络：$networkName")
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .apply {
                if (contentIntent != null) setContentIntent(contentIntent)
            }
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        private const val TAG = "EasyTierVpnService"
        private const val CHANNEL_ID = "winssh_easytier_vpn"
        private const val NOTIFICATION_ID = 41080
        const val ACTION_START = "net.winssh.app.EASYTIER_VPN_START"
        const val ACTION_STOP = "net.winssh.app.EASYTIER_VPN_STOP"
        const val EXTRA_NETWORK_NAME = "network_name"

        @Volatile
        var activeInstance: EasyTierVpnService? = null

        @Volatile
        var currentInstanceId: String? = null

        @Volatile
        var isRunning: Boolean = false

        private val mainHandler = Handler(Looper.getMainLooper())
        private val readyLock = Any()
        private val pendingReadyCallbacks = mutableListOf<(EasyTierVpnService) -> Unit>()

        fun whenReady(callback: (EasyTierVpnService) -> Unit) {
            val existing = activeInstance
            if (existing != null) {
                mainHandler.post { callback(existing) }
                return
            }
            synchronized(readyLock) {
                val again = activeInstance
                if (again != null) {
                    mainHandler.post { callback(again) }
                } else {
                    pendingReadyCallbacks.add(callback)
                }
            }
        }

        private fun notifyReady(service: EasyTierVpnService) {
            val callbacks: List<(EasyTierVpnService) -> Unit>
            synchronized(readyLock) {
                callbacks = pendingReadyCallbacks.toList()
                pendingReadyCallbacks.clear()
            }
            for (cb in callbacks) {
                mainHandler.post { cb(service) }
            }
        }

        fun clearPendingReadyCallbacks() {
            synchronized(readyLock) {
                pendingReadyCallbacks.clear()
            }
        }

        private fun parseIpv4Cidr(raw: String): Pair<String, Int>? {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return null
            val parts = trimmed.split("/")
            val ip = parts[0].trim()
            val prefix = if (parts.size >= 2) parts[1].trim().toIntOrNull() else 24
            if (prefix == null || prefix < 0 || prefix > 32) return null
            val parsed = try {
                InetAddress.getByName(ip)
            } catch (_: Exception) {
                null
            }
            if (parsed !is Inet4Address) return null
            return Pair(parsed.hostAddress ?: return null, prefix)
        }

        private fun maskIpv4(ip: String, prefixLen: Int): String {
            val bytes = InetAddress.getByName(ip).address
            var value = ((bytes[0].toInt() and 0xFF) shl 24) or
                ((bytes[1].toInt() and 0xFF) shl 16) or
                ((bytes[2].toInt() and 0xFF) shl 8) or
                (bytes[3].toInt() and 0xFF)
            val mask = if (prefixLen == 0) 0 else (-1 shl (32 - prefixLen))
            value = value and mask
            return "${(value ushr 24) and 0xFF}.${(value ushr 16) and 0xFF}.${(value ushr 8) and 0xFF}.${value and 0xFF}"
        }
    }
}
