package org.purplenoodlesoop.island.island_tunnel

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

class Sites(private val context: Context) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val links = HashMap<Network, LinkProperties>()
    private var sink: EventChannel.EventSink? = null
    private var watching: ConnectivityManager.NetworkCallback? = null
    private var carrying: ConnectivityManager.NetworkCallback? = null
    private var best: Network? = null
    private var reported: List<String>? = null
    private val report = Runnable { publish() }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        close()
        sink = events
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return
        val callback =
            object : ConnectivityManager.NetworkCallback() {
                override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) {
                    main.post {
                        if (watching === this) {
                            links[network] = properties
                            changed()
                        }
                    }
                }

                override fun onLost(network: Network) {
                    main.post {
                        if (watching === this) {
                            links.remove(network)
                            changed()
                        }
                    }
                }
            }
        val request = NetworkRequest.Builder().removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build()
        watching = callback
        runCatching { connectivity.registerNetworkCallback(request, callback) }.onFailure {
            watching = null
            IslandLog.record("follow", "watching the network failed: ${Island.describe(it)}", true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val leading =
                object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) {
                        main.post {
                            if (carrying === this) {
                                best = network
                                changed()
                            }
                        }
                    }

                    override fun onLost(network: Network) {
                        main.post {
                            if (carrying === this && best == network) {
                                best = null
                                changed()
                            }
                        }
                    }
                }
            val outside =
                NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                    .build()
            carrying = leading
            runCatching { connectivity.registerBestMatchingNetworkCallback(outside, leading, main) }.onFailure {
                carrying = null
                IslandLog.record("follow", "watching the default network failed: ${Island.describe(it)}", true)
            }
        }
    }

    override fun onCancel(arguments: Any?) = close()

    fun close() {
        main.removeCallbacks(report)
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        listOfNotNull(watching, carrying).forEach { callback ->
            runCatching { connectivity?.unregisterNetworkCallback(callback) }
        }
        watching = null
        carrying = null
        best = null
        sink = null
        reported = null
        links.clear()
    }

    private fun changed() {
        main.removeCallbacks(report)
        main.postDelayed(report, SETTLE)
    }

    private fun publish() {
        val used = best?.let { network -> links[network]?.let { mapOf(network to it) } } ?: links
        val now =
            used.entries
                .flatMap { (network, properties) -> properties.linkAddresses.map { it.address to network.networkHandle } }
                .filter { (address, _) -> !address.isLoopbackAddress && !address.isLinkLocalAddress }
                .mapNotNull { (address, network) -> address.hostAddress?.substringBefore('%')?.let { "$it net$network" } }
                .distinct()
                .sorted()
        if (now == reported) return
        reported = now
        sink?.success(now)
    }

    private companion object {
        const val SETTLE = 300L
    }
}
