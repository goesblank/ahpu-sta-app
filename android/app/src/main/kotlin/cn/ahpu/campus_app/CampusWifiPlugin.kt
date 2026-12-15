package cn.ahpu.campus_app

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CopyOnWriteArraySet

/**
 * 校园网一键认证所需的 Android Wi-Fi 网络状态查询与进程路由临时绑定插件。
 *
 * 手机同时开启移动数据时，Android 默认会把未认证（Captive Portal）Wi-Fi 上的进程流量
 * 切到蜂窝网络；认证期间通过 [ConnectivityManager.bindProcessToNetwork] 临时绑定到当前
 * Wi-Fi，使连通性探测与内嵌 WebView 直达校园网网关，完成后立即解绑恢复默认路由。
 */
class CampusWifiPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var appContext: Context
    private lateinit var channel: MethodChannel
    private var connectivityManager: ConnectivityManager? = null
    private val wifiNetworks = CopyOnWriteArraySet<Network>()
    private var wifiCallback: ConnectivityManager.NetworkCallback? = null
    private var processBound = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
        connectivityManager = appContext.getSystemService(ConnectivityManager::class.java)
        registerWifiMonitor()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        unbindInternal()
        unregisterWifiMonitor()
        connectivityManager = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getWifiStatus" -> result.success(readWifiStatus())
            "bindToWifi" -> result.success(bindToWifiInternal())
            "unbindNetwork" -> {
                unbindInternal()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun registerWifiMonitor() {
        val cm = connectivityManager ?: return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                wifiNetworks.add(network)
            }

            override fun onLost(network: Network) {
                wifiNetworks.remove(network)
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        try {
            cm.registerNetworkCallback(request, callback)
            wifiCallback = callback
        } catch (_: SecurityException) {
            // 权限受限时在调用点回退 activeNetwork 检查。
        } catch (_: RuntimeException) {
            // 系统回调配额不足时忽略监听，仍可使用当前活跃网络。
        }
    }

    private fun unregisterWifiMonitor() {
        val cm = connectivityManager
        val cb = wifiCallback
        wifiCallback = null
        wifiNetworks.clear()
        if (cm != null && cb != null) {
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
                // 已解绑时忽略。
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun findBestWifiNetwork(): Pair<Network, NetworkCapabilities>? {
        val cm = connectivityManager ?: return null
        val candidates = LinkedHashSet<Network>()
        cm.activeNetwork?.let { candidates.add(it) }
        candidates.addAll(wifiNetworks)
        try {
            cm.allNetworks.forEach { candidates.add(it) }
        } catch (_: SecurityException) {
            // 权限受限时仅检查活跃网络与已回调 Wi-Fi。
        } catch (_: RuntimeException) {
            // 兼容部分机型系统异常。
        }

        var fallback: Pair<Network, NetworkCapabilities>? = null
        for (network in candidates) {
            val caps = try {
                cm.getNetworkCapabilities(network)
            } catch (_: SecurityException) {
                null
            } ?: continue
            if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)) {
                return network to caps
            }
            if (fallback == null) {
                fallback = network to caps
            }
        }
        return fallback
    }

    private fun readWifiStatus(): Map<String, Any> {
        val match = findBestWifiNetwork()
        if (match == null) {
            return mapOf(
                "connected" to false,
                "captivePortal" to false,
                "validated" to false,
                "bound" to processBound,
            )
        }
        val (_, caps) = match
        return mapOf(
            "connected" to true,
            "captivePortal" to caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
            "validated" to caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            "bound" to processBound,
        )
    }

    private fun bindToWifiInternal(): Map<String, Any> {
        val cm = connectivityManager
        val match = findBestWifiNetwork()
        if (cm == null || match == null) {
            return mapOf(
                "bound" to false,
                "connected" to false,
                "captivePortal" to false,
                "validated" to false,
            )
        }
        val (network, caps) = match
        val ok = try {
            cm.bindProcessToNetwork(network)
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
        processBound = ok
        return mapOf(
            "bound" to ok,
            "connected" to true,
            "captivePortal" to caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
            "validated" to caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
        )
    }

    private fun unbindInternal() {
        val cm = connectivityManager
        if (cm != null && processBound) {
            try {
                cm.bindProcessToNetwork(null)
            } catch (_: Exception) {
                // 忽略解绑异常。
            }
        }
        processBound = false
    }

    companion object {
        const val CHANNEL_NAME = "ahpu/campus_wifi"
    }
}
