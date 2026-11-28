package org.purplenoodlesoop.island.island_tunnel

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.fragment.app.FragmentActivity
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import com.wireguard.config.InetNetwork
import com.wireguard.config.Interface
import com.wireguard.config.Peer
import com.wireguard.crypto.Key
import com.wireguard.crypto.KeyPair
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import org.bouncycastle.crypto.generators.MLKEMKeyPairGenerator
import org.bouncycastle.crypto.kems.MLKEMExtractor
import org.bouncycastle.crypto.kems.MLKEMGenerator
import org.bouncycastle.crypto.params.MLKEMKeyGenerationParameters
import org.bouncycastle.crypto.params.MLKEMParameters
import org.bouncycastle.crypto.params.MLKEMPrivateKeyParameters
import org.bouncycastle.crypto.params.MLKEMPublicKeyParameters
import org.bouncycastle.math.ec.rfc7748.X25519
import java.io.File
import java.io.IOException
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class IslandTunnelPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: ActivityPluginBinding? = null
    private var permission: MethodChannel.Result? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        Island.attach(context)
        Lock.attach(context)
        channel = MethodChannel(binding.binaryMessenger, "island/tunnel")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "keyPair" -> {
                val pair = KeyPair()
                result.success(mapOf("private" to pair.privateKey.toBase64(), "public" to pair.publicKey.toBase64()))
            }
            "publicKey" -> result.success(KeyPair(Key.fromBase64(call.arguments as String)).publicKey.toBase64())
            "x25519" -> x25519(call, result)
            "kemKeyPair" -> result.success(Island.kemKeyPair())
            "kemDecapsulate" -> kemDecapsulate(call, result)
            "kemEncapsulate" -> kemEncapsulate(call, result)
            "lockPublic" -> Lock.work(result, main) { Lock.public() }
            "lockCreate" -> Lock.work(result, main) { Lock.create() }
            "lockSign" -> lockSign(call, result)
            "lockVerify" -> lockVerify(call, result)
            "lockPublicFromSeeds" -> lockPublicFromSeeds(call, result)
            "lockSignWithSeeds" -> lockSignWithSeeds(call, result)
            "copySecret" -> copySecret(call, result)
            "prepare" -> prepare(result)
            "apply" -> apply(call, result)
            "down" -> Island.work(result, main) { Island.down() }
            "handshakes" -> Island.work(result, main) { Island.handshakes() }
            "running" -> Island.work(result, main) { Island.running() }
            else -> result.notImplemented()
        }
    }

    private fun apply(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments
        val text = arguments as? String ?: (arguments as? Map<*, *>)?.get("config") as? String
        val edge = (arguments as? Map<*, *>)?.get("edge") as? String
        if (text == null) return result.error("tunnel", "apply needs a config", null)
        Island.work(result, main) { Island.apply(text, edge) }
    }

    private fun x25519(call: MethodCall, result: MethodChannel.Result) {
        val own = call.argument<String>("private")?.let { runCatching { Base64.decode(it, Base64.NO_WRAP) }.getOrNull() }
        val peer = call.argument<String>("peer")?.let { runCatching { Base64.decode(it, Base64.NO_WRAP) }.getOrNull() }
        val agreed = ByteArray(X25519.POINT_SIZE)
        try {
            if (own != null && peer != null && own.size == X25519.SCALAR_SIZE && peer.size == X25519.POINT_SIZE && X25519.calculateAgreement(own, 0, peer, 0, agreed, 0)) {
                result.success(agreed)
            } else {
                result.error("tunnel", "not a pair of WireGuard keys", null)
            }
        } finally {
            own?.fill(0)
            agreed.fill(0)
        }
    }

    private fun kemDecapsulate(call: MethodCall, result: MethodChannel.Result) {
        val handle = call.argument<Number>("handle")?.toLong()
        val ciphertext = call.argument<ByteArray>("ciphertext")
        val secret = if (handle == null || ciphertext == null) null else Island.kemDecapsulate(handle, ciphertext)
        if (secret == null) result.error("kem", "no such key, or a malformed ciphertext", null) else result.success(secret)
    }

    private fun kemEncapsulate(call: MethodCall, result: MethodChannel.Result) {
        val key = call.arguments as? ByteArray
        val sealed = if (key == null) null else Island.kemEncapsulate(key)
        if (sealed == null) result.error("kem", "not a ${Island.KEM_PUBLIC}-byte ML-KEM-768 encapsulation key", null) else result.success(sealed)
    }

    private fun lockSign(call: MethodCall, result: MethodChannel.Result) {
        val message = call.argument<ByteArray>("message")
        val reason = call.argument<String>("reason")
        when {
            message == null -> result.error("lock", "no message to sign", null)
            !Lock.exists() -> result.error("nolock", "this device has no lock key", null)
            activity?.activity !is FragmentActivity -> result.error("cancelled", "no screen to ask on", null)
            !Lock.confirmable() -> result.error("nolock", "the device has no strong biometric enrolled", null)
            else -> {
                val reply = Lock.claim(result) ?: return result.error("cancelled", "another confirmation is open", null)
                Lock.step(main, { Lock.begin() }) { prepared ->
                    prepared.fold({ pending -> confirm(pending, message, reason, reply) }, reply::fail)
                }
            }
        }
    }

    private fun confirm(pending: Lock.Pending, message: ByteArray, reason: String?, reply: Lock.Reply) {
        prompt(reason, BiometricPrompt.CryptoObject(pending.cipher), reply) { outcome ->
            val cipher = outcome.cryptoObject?.cipher
            if (cipher == null) {
                reply.fail(Lock.Failure("cancelled", "the confirmation did not unlock the key"))
            } else {
                Lock.step(main, { Lock.sign(pending, cipher, message, false) }) { signed ->
                    signed.fold(reply::success) { failure ->
                        if (failure !is Lock.Stale) {
                            reply.fail(failure)
                        } else {
                            prompt(reason, null, reply) {
                                Lock.step(main, { Lock.sign(pending, cipher, message, true) }) { again -> again.fold(reply::success, reply::fail) }
                            }
                        }
                    }
                }
            }
        }
    }

    private fun prompt(
        reason: String?,
        crypto: BiometricPrompt.CryptoObject?,
        reply: Lock.Reply,
        next: (BiometricPrompt.AuthenticationResult) -> Unit,
    ) {
        val host = activity?.activity as? FragmentActivity ?: return reply.fail(Lock.Failure("cancelled", "no screen to ask on"))
        val callback =
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(outcome: BiometricPrompt.AuthenticationResult) {
                    next(outcome)
                }

                override fun onAuthenticationError(code: Int, text: CharSequence) {
                    reply.fail(Lock.Failure("cancelled", text.toString()))
                }
            }
        val info =
            BiometricPrompt.PromptInfo.Builder()
                .setTitle("island")
                .setSubtitle(reason)
                .setAllowedAuthenticators(Lock.authenticators)
                .apply { if (Lock.authenticators and BiometricManager.Authenticators.DEVICE_CREDENTIAL == 0) setNegativeButtonText("Cancel") }
                .build()
        runCatching {
            val biometric = BiometricPrompt(host, { main.post(it) }, callback)
            if (crypto == null) biometric.authenticate(info) else biometric.authenticate(info, crypto)
        }.onFailure { reply.fail(Lock.Failure("cancelled", it.message ?: "the confirmation could not open")) }
    }

    private fun lockPublicFromSeeds(call: MethodCall, result: MethodChannel.Result) {
        val seeds = call.arguments as? ByteArray ?: return result.error("lock", "no seeds", null)
        Lock.work(result, main) {
            try {
                Lock.publicFrom(seeds)
            } finally {
                seeds.fill(0)
            }
        }
    }

    private fun lockSignWithSeeds(call: MethodCall, result: MethodChannel.Result) {
        val seeds = call.argument<ByteArray>("seeds") ?: return result.error("lock", "no seeds", null)
        val message = call.argument<ByteArray>("message")
        if (message == null) {
            seeds.fill(0)
            return result.error("lock", "no message to sign", null)
        }
        Lock.work(result, main) {
            try {
                Lock.signWithSeeds(seeds, message)
            } finally {
                seeds.fill(0)
            }
        }
    }

    private fun copySecret(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text") ?: return result.error("clipboard", "nothing to copy", null)
        val seconds = call.argument<Number>("seconds")?.toLong() ?: 60L
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        val clip = ClipData.newPlainText(SECRET_LABEL, text)
        clip.description.extras =
            PersistableBundle().apply {
                putBoolean(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE",
                    true,
                )
            }
        clipboard.setPrimaryClip(clip)
        main.postDelayed(
            {
                runCatching {
                    val label = runCatching { clipboard.primaryClipDescription?.label }.getOrNull()
                    if (label == null || label == SECRET_LABEL) clipboard.clearPrimaryClip()
                }
            },
            seconds * 1000,
        )
        result.success(null)
    }

    private fun lockVerify(call: MethodCall, result: MethodChannel.Result) {
        val ed25519Public = call.argument<ByteArray>("ed25519Public")
        val mlDsaPublic = call.argument<ByteArray>("mlDsaPublic")
        val message = call.argument<ByteArray>("message")
        val ed25519Signature = call.argument<ByteArray>("ed25519Signature")
        val mlDsaSignature = call.argument<ByteArray>("mlDsaSignature")
        if (ed25519Public == null || mlDsaPublic == null || message == null || ed25519Signature == null || mlDsaSignature == null) {
            result.success(false)
            return
        }
        Lock.work(result, main) { Lock.verify(ed25519Public, mlDsaPublic, message, ed25519Signature, mlDsaSignature) }
    }

    private fun prepare(result: MethodChannel.Result) {
        val intent = VpnService.prepare(context)
        val current = activity?.activity
        when {
            intent == null -> result.success(true)
            current == null -> result.success(false)
            else -> {
                permission = result
                current.startActivityForResult(intent, REQUEST)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        permission?.success(resultCode == Activity.RESULT_OK)
        permission = null
        return true
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity?.removeActivityResultListener(this)
        activity = null
    }

    private companion object {
        const val REQUEST = 47110
        const val SECRET_LABEL = "island recovery phrase"
    }
}

object Island : Tunnel {
    private var backend: GoBackend? = null
    private lateinit var saved: Sealed
    private lateinit var sockets: File
    private lateinit var edgeFile: File
    private var running: Config? = null
    private val executor = Executors.newSingleThreadExecutor()
    private val random = SecureRandom()
    private val kemHandles = AtomicLong()
    private val kemKeys = ConcurrentHashMap<Long, Kem>()
    private const val KEM_LIFETIME = 120_000L
    private const val UAPI_TIMEOUT = 5000
    private val ZERO_KEY = "0".repeat(64)
    const val KEM_PUBLIC = 1184

    override fun getName() = "island"

    override fun onStateChange(newState: Tunnel.State) = Unit

    fun attach(context: Context) {
        if (backend != null) return
        saved = Sealed(File(context.noBackupFilesDir, "island.conf"), "island.tunnel.wrap")
        sockets = File(context.cacheDir, "wireguard")
        edgeFile = File(context.noBackupFilesDir, "island.edge")
        backend = GoBackend(context)
        val plain = File(context.filesDir, "island.conf")
        executor.execute {
            if (plain.exists()) runCatching { saved.write(plain.readBytes()) }.onSuccess { plain.delete() }
        }
        GoBackend.setAlwaysOnCallback { executor.execute { runCatching { saved.read()?.let { apply(String(it), keptEdge()) } } } }
    }

    fun apply(text: String, edge: String?) {
        require(!edge.isNullOrEmpty()) { "the tunnel does not start without the edge's address" }
        val config = Config.parse(text.byteInputStream())
        filterEdge(edge)
        val previous = running
        if (previous == null || !reconfigure(previous, config)) {
            running = null
            backend!!.setState(this, Tunnel.State.UP, config)
        }
        running = config
        saved.write(text.toByteArray())
        keepEdge(edge)
    }

    fun down() {
        running = null
        backend!!.setState(this, Tunnel.State.DOWN, null)
        saved.delete()
        keepEdge(null)
        filterEdge(null)
    }

    @JvmStatic
    private external fun wgSetEdge(edge: String): Int

    private fun filterEdge(edge: String?) {
        require(wgSetEdge(edge.orEmpty()) == 0) { "the edge's address $edge is not an IPv4 address" }
    }

    private fun keptEdge(): String? = runCatching { edgeFile.readText() }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }

    private fun keepEdge(edge: String?) {
        if (edge.isNullOrEmpty()) {
            edgeFile.delete()
            return
        }
        val temporary = File(edgeFile.parentFile, "${edgeFile.name}.new")
        temporary.writeText(edge)
        if (!temporary.renameTo(edgeFile)) throw IOException("could not store ${edgeFile.name}")
    }

    fun running(): String? =
        if (backend!!.getState(this) == Tunnel.State.UP) {
            runCatching { saved.read() }.getOrNull()?.let { text ->
                MessageDigest.getInstance("SHA-256").digest(text).joinToString("") { "%02x".format(it) }
            }
        } else {
            null
        }

    fun handshakes(): Map<String, Long> {
        val statistics = backend!!.getStatistics(this)
        return statistics.peers().associate { key -> key.toBase64() to (statistics.peer(key)?.latestHandshakeEpochMillis ?: 0L) }
    }

    private class Kem(val key: MLKEMPrivateKeyParameters, val born: Long)

    fun kemKeyPair(): Map<String, Any> {
        val now = SystemClock.elapsedRealtime()
        kemKeys.forEach { (handle, kem) -> if (now - kem.born >= KEM_LIFETIME && kemKeys.remove(handle, kem)) kem.key.destroy() }
        val generator = MLKEMKeyPairGenerator()
        generator.init(MLKEMKeyGenerationParameters(random, MLKEMParameters.ml_kem_768))
        val pair = generator.generateKeyPair()
        val handle = kemHandles.incrementAndGet()
        kemKeys[handle] = Kem(pair.private as MLKEMPrivateKeyParameters, now)
        return mapOf("handle" to handle, "public" to (pair.public as MLKEMPublicKeyParameters).encoded)
    }

    fun kemDecapsulate(handle: Long, ciphertext: ByteArray): ByteArray? {
        val kem = kemKeys.remove(handle) ?: return null
        try {
            val extractor = MLKEMExtractor(kem.key)
            if (ciphertext.size != extractor.encapsulationLength) return null
            return runCatching { extractor.extractSecret(ciphertext) }.getOrNull()
        } finally {
            kem.key.destroy()
        }
    }

    fun kemEncapsulate(key: ByteArray): Map<String, ByteArray>? {
        if (key.size != KEM_PUBLIC) return null
        val public = runCatching { MLKEMPublicKeyParameters(MLKEMParameters.ml_kem_768, key) }.getOrNull() ?: return null
        val sealed = runCatching { MLKEMGenerator(random).generateEncapsulated(public) }.getOrNull() ?: return null
        return mapOf("ciphertext" to sealed.encapsulation, "secret" to sealed.secret)
    }

    fun work(result: MethodChannel.Result, main: Handler, action: () -> Any?) {
        executor.execute {
            val outcome = runCatching(action)
            main.post {
                outcome.fold({ result.success(if (it == Unit) null else it) }, { result.error("tunnel", it.message, null) })
            }
        }
    }

    private fun reconfigure(previous: Config, config: Config): Boolean =
        backend!!.getState(this) == Tunnel.State.UP &&
            shape(previous.`interface`) == shape(config.`interface`) &&
            routes(previous) == routes(config) &&
            runCatching { uapiSet(peerChanges(previous, config)) }.getOrDefault(false)

    private fun shape(face: Interface): List<Any> =
        listOf(
            face.keyPair.privateKey,
            face.addresses,
            face.dnsServers,
            face.dnsSearchDomains,
            face.excludedApplications,
            face.includedApplications,
            face.listenPort,
            face.mtu,
        )

    private fun routes(config: Config): Pair<Set<InetNetwork>, Boolean> {
        val networks = config.peers.flatMap { it.allowedIps }.toSet()
        return networks to (config.peers.size == 1 && networks.any { it.mask == 0 })
    }

    private fun peerChanges(previous: Config, config: Config): String {
        val wanted = config.peers.map { it.publicKey }.toSet()
        val request = StringBuilder("set=1\n")
        config.peers.forEach { request.append(peerLines(it)) }
        previous.peers.filter { it.publicKey !in wanted }.forEach { request.append("public_key=${it.publicKey.toHex()}\nremove=true\n") }
        return request.append('\n').toString()
    }

    private fun peerLines(peer: Peer): String {
        val lines = StringBuilder()
        lines.append("public_key=${peer.publicKey.toHex()}\n")
        lines.append("preshared_key=${peer.preSharedKey.map { it.toHex() }.orElse(ZERO_KEY)}\n")
        peer.endpoint.ifPresent { endpoint ->
            val resolved = endpoint.resolved.orElseThrow { IllegalStateException("${endpoint.host} does not resolve") }
            lines.append("endpoint=$resolved\n")
        }
        lines.append("persistent_keepalive_interval=${peer.persistentKeepalive.orElse(0)}\n")
        lines.append("replace_allowed_ips=true\n")
        peer.allowedIps.forEach { lines.append("allowed_ip=$it\n") }
        return lines.toString()
    }

    private fun uapiSet(request: String): Boolean {
        val candidates = sockets.listFiles { file -> file.name.endsWith(".sock") }.orEmpty().sortedByDescending { it.lastModified() }
        for (socket in candidates) {
            val connection = LocalSocket()
            val connected = runCatching { connection.connect(LocalSocketAddress(socket.path, LocalSocketAddress.Namespace.FILESYSTEM)) }.isSuccess
            if (!connected) {
                connection.close()
                continue
            }
            return connection.use {
                it.soTimeout = UAPI_TIMEOUT
                it.outputStream.write(request.toByteArray())
                it.outputStream.flush()
                val reply = it.inputStream.bufferedReader().lineSequence().takeWhile { line -> line.isNotEmpty() }.toList()
                reply.contains("errno=0")
            }
        }
        return false
    }
}

class Sealed(private val file: File, private val alias: String) {
    fun write(bytes: ByteArray) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val temporary = File(file.parentFile, "${file.name}.new")
        temporary.writeBytes(cipher.iv + cipher.doFinal(bytes))
        if (!temporary.renameTo(file)) throw IOException("could not store ${file.name}")
    }

    fun read(): ByteArray? {
        if (!file.exists()) return null
        val key = store().getKey(alias, null) as? SecretKey ?: return null
        val sealed = file.readBytes()
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, sealed, 0, IV_BYTES))
        return cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }

    fun delete() = file.delete()

    private fun store(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(): SecretKey {
        (store().getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(KEY_BITS)
                .build(),
        )
        return generator.generateKey()
    }

    private companion object {
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val TAG_BITS = 128
        const val IV_BYTES = 12
        const val KEY_BITS = 256
    }
}
