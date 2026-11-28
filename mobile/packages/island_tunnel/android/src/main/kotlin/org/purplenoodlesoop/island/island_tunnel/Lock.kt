package org.purplenoodlesoop.island.island_tunnel

import android.app.KeyguardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.UserNotAuthenticatedException
import android.system.Os
import android.system.OsConstants
import androidx.biometric.BiometricManager
import io.flutter.plugin.common.MethodChannel
import org.bouncycastle.crypto.generators.Ed25519KeyPairGenerator
import org.bouncycastle.crypto.generators.MLDSAKeyPairGenerator
import org.bouncycastle.crypto.params.Ed25519KeyGenerationParameters
import org.bouncycastle.crypto.params.Ed25519PrivateKeyParameters
import org.bouncycastle.crypto.params.Ed25519PublicKeyParameters
import org.bouncycastle.crypto.params.MLDSAKeyGenerationParameters
import org.bouncycastle.crypto.params.MLDSAParameters
import org.bouncycastle.crypto.params.MLDSAPrivateKeyParameters
import org.bouncycastle.crypto.params.MLDSAPublicKeyParameters
import org.bouncycastle.crypto.params.ParametersWithRandom
import org.bouncycastle.crypto.signers.Ed25519Signer
import org.bouncycastle.crypto.signers.MLDSASigner
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

object Lock {
    private const val ALIAS = "island.lock.seal"
    private const val LEGACY_ALIAS = "island.lock.wrap"
    private const val FORMAT: Byte = 2
    private const val LEGACY_FORMAT: Byte = 1
    private const val SEED = 32
    private const val WRAP_BITS = 3072
    private const val CLAIM_MILLIS = 300_000L
    private const val TRANSFORMATION = "RSA/ECB/OAEPWithSHA-256AndMGF1Padding"
    const val ED25519_PUBLIC = 32
    const val ML_DSA_PUBLIC = 1952
    const val ED25519_SIGNATURE = 64
    const val ML_DSA_SIGNATURE = 3309
    private val executor = Executors.newSingleThreadExecutor()
    private val random = SecureRandom()
    private val oaep = OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT)
    private val busy = AtomicLong()
    private lateinit var context: Context
    private lateinit var file: File
    private lateinit var keyguard: KeyguardManager

    class Failure(val code: String, message: String) : Exception(message)

    class Stale : Exception("the confirmation expired before the old lock key opened")

    internal class Stored(
        val format: Byte,
        val ed25519: ByteArray,
        val mlDsa: ByteArray,
        val wrapped: ByteArray,
        val bytes: ByteArray,
    )

    class Pending internal constructor(
        val cipher: Cipher,
        internal val stored: Stored,
        internal val fresh: PublicKey?,
    )

    class Reply(private val result: MethodChannel.Result, private val token: Long) {
        private val open = AtomicBoolean(true)

        fun success(value: Any?) {
            if (open.compareAndSet(true, false)) {
                busy.compareAndSet(token, 0)
                result.success(value)
            }
        }

        fun fail(error: Throwable) {
            if (open.compareAndSet(true, false)) {
                busy.compareAndSet(token, 0)
                result.error((error as? Failure)?.code ?: "lock", error.message, null)
            }
        }
    }

    val authenticators: Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        } else {
            BiometricManager.Authenticators.BIOMETRIC_STRONG
        }

    fun attach(context: Context) {
        this.context = context.applicationContext
        file = File(context.noBackupFilesDir, "lock.key")
        keyguard = context.getSystemService(KeyguardManager::class.java)
    }

    fun exists(): Boolean = file.exists()

    fun confirmable(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ||
            BiometricManager.from(context).canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS

    fun claim(result: MethodChannel.Result): Reply? {
        val now = SystemClock.elapsedRealtime().coerceAtLeast(1)
        val held = busy.get()
        if (held != 0L && now - held < CLAIM_MILLIS) return null
        return if (busy.compareAndSet(held, now)) Reply(result, now) else null
    }

    fun work(result: MethodChannel.Result, main: Handler, action: () -> Any?) {
        executor.execute {
            val outcome = runCatching(action)
            main.post {
                outcome.fold(
                    { result.success(it) },
                    { result.error((it as? Failure)?.code ?: "lock", it.message, null) },
                )
            }
        }
    }

    fun <T> step(main: Handler, action: () -> T, done: (Result<T>) -> Unit) {
        executor.execute {
            val outcome = runCatching(action)
            main.post { done(outcome) }
        }
    }

    fun public(): Map<String, ByteArray>? = stored()?.let { mapOf("ed25519" to it.ed25519, "mlDsa" to it.mlDsa) }

    fun create(): Map<String, ByteArray> {
        public()?.let { return it }
        if (!keyguard.isDeviceSecure) throw Failure("nolock", "the device has no screen lock")
        if (!confirmable()) throw Failure("nolock", "the device has no strong biometric enrolled")
        val ed25519 = Ed25519KeyPairGenerator().apply { init(Ed25519KeyGenerationParameters(random)) }.generateKeyPair()
        val mlDsa =
            MLDSAKeyPairGenerator().apply { init(MLDSAKeyGenerationParameters(random, MLDSAParameters.ml_dsa_65)) }.generateKeyPair()
        val ed25519Private = ed25519.private as Ed25519PrivateKeyParameters
        val mlDsaPrivate = mlDsa.private as MLDSAPrivateKeyParameters
        val ed25519Public = (ed25519.public as Ed25519PublicKeyParameters).encoded
        val mlDsaPublic = (mlDsa.public as MLDSAPublicKeyParameters).encoded
        val seeds = ed25519Private.encoded + mlDsaPrivate.seed
        val wrapped =
            try {
                encrypt(generate(), seeds)
            } finally {
                seeds.fill(0)
                mlDsaPrivate.destroy()
            }
        persist(byteArrayOf(FORMAT) + ed25519Public + mlDsaPublic + wrapped)
        return mapOf("ed25519" to ed25519Public, "mlDsa" to mlDsaPublic)
    }

    fun begin(): Pending {
        val stored = stored() ?: throw Failure("nolock", "this device has no lock key")
        if (stored.format == FORMAT) return Pending(decrypting(ALIAS) { forget(FORMAT) }, stored, null)
        val fresh = generate()
        return Pending(decrypting(ALIAS) { throw Failure("lock", "could not prepare the new wrapping key") }, stored, fresh)
    }

    fun sign(pending: Pending, cipher: Cipher, message: ByteArray, retried: Boolean): Map<String, ByteArray> {
        val fresh = pending.fresh
        val seeds = if (fresh == null) cipher.doFinal(pending.stored.wrapped) else migrate(pending.stored, fresh, cipher, retried)
        try {
            check(seeds, pending.stored)
            if (fresh == null) runCatching { dropLegacy() }
            return signWith(seeds, message)
        } finally {
            seeds.fill(0)
        }
    }

    fun publicFrom(seeds: ByteArray): Map<String, ByteArray> {
        if (seeds.size != 2 * SEED) throw Failure("lock", "the seeds are not ${2 * SEED} bytes")
        val mlDsaSeed = seeds.copyOfRange(SEED, 2 * SEED)
        val mlDsa = MLDSAPrivateKeyParameters(MLDSAParameters.ml_dsa_65, mlDsaSeed)
        try {
            return mapOf(
                "ed25519" to Ed25519PrivateKeyParameters(seeds, 0).generatePublicKey().encoded,
                "mlDsa" to mlDsa.publicKeyParameters.encoded,
            )
        } finally {
            mlDsa.destroy()
            mlDsaSeed.fill(0)
        }
    }

    fun signWithSeeds(seeds: ByteArray, message: ByteArray): Map<String, ByteArray> {
        if (seeds.size != 2 * SEED) throw Failure("lock", "the seeds are not ${2 * SEED} bytes")
        return signWith(seeds, message)
    }

    fun verify(
        ed25519Public: ByteArray,
        mlDsaPublic: ByteArray,
        message: ByteArray,
        ed25519Signature: ByteArray,
        mlDsaSignature: ByteArray,
    ): Boolean =
        runCatching {
            ed25519Public.size == ED25519_PUBLIC &&
                mlDsaPublic.size == ML_DSA_PUBLIC &&
                ed25519Signature.size == ED25519_SIGNATURE &&
                mlDsaSignature.size == ML_DSA_SIGNATURE &&
                Ed25519Signer().run {
                    init(false, Ed25519PublicKeyParameters(ed25519Public, 0))
                    update(message, 0, message.size)
                    verifySignature(ed25519Signature)
                } &&
                MLDSASigner().run {
                    init(false, MLDSAPublicKeyParameters(MLDSAParameters.ml_dsa_65, mlDsaPublic))
                    update(message, 0, message.size)
                    verifySignature(mlDsaSignature)
                }
        }.getOrDefault(false)

    private fun migrate(stored: Stored, fresh: PublicKey, cipher: Cipher, retried: Boolean): ByteArray {
        val seeds = legacySeeds(stored, retried)
        try {
            check(seeds, stored)
            val wrapped = encrypt(fresh, seeds)
            val proof = cipher.doFinal(wrapped)
            try {
                check(proof, stored)
                if (!proof.contentEquals(seeds)) throw Failure("lock", "the re-wrapped lock key does not match")
            } finally {
                proof.fill(0)
            }
            val current = file.readBytes()
            if (!current.contentEquals(stored.bytes)) throw Failure("lock", "the lock key changed during the confirmation")
            if (keyStore().getCertificate(ALIAS)?.publicKey?.encoded?.contentEquals(fresh.encoded) != true) {
                throw Failure("lock", "the new wrapping key changed during the confirmation")
            }
            val next = byteArrayOf(FORMAT) + stored.ed25519 + stored.mlDsa + wrapped
            persist(next)
            val back = runCatching { file.readBytes() }.getOrNull()
            if (back == null || !back.contentEquals(next)) {
                runCatching { persist(current) }
                throw Failure("lock", "could not store the re-wrapped lock key")
            }
            runCatching { keyStore().deleteEntry(LEGACY_ALIAS) }
            return seeds
        } catch (failure: Throwable) {
            seeds.fill(0)
            throw failure
        }
    }

    private fun legacySeeds(stored: Stored, retried: Boolean): ByteArray {
        val key =
            keyStore().getKey(LEGACY_ALIAS, null) as? PrivateKey
                ?: throw Failure("lost", "the lock key's wrapping key is gone")
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, oaep)
        } catch (gone: KeyPermanentlyInvalidatedException) {
            forget(LEGACY_FORMAT)
            throw Failure("lost", "the screen lock was removed, which destroyed the lock key")
        } catch (stale: UserNotAuthenticatedException) {
            if (retried) throw Failure("cancelled", "the confirmation expired") else throw Stale()
        }
        return cipher.doFinal(stored.wrapped)
    }

    private fun check(seeds: ByteArray, stored: Stored) {
        if (seeds.size != 2 * SEED) throw Failure("lost", "the lock key is damaged")
        val mlDsa = MLDSAPrivateKeyParameters(MLDSAParameters.ml_dsa_65, seeds.copyOfRange(SEED, 2 * SEED))
        try {
            if (!Ed25519PrivateKeyParameters(seeds, 0).generatePublicKey().encoded.contentEquals(stored.ed25519) ||
                !mlDsa.publicKeyParameters.encoded.contentEquals(stored.mlDsa)
            ) {
                throw Failure("lost", "the lock key is damaged")
            }
        } finally {
            mlDsa.destroy()
        }
    }

    private fun signWith(seeds: ByteArray, message: ByteArray): Map<String, ByteArray> {
        val ed25519 = Ed25519PrivateKeyParameters(seeds, 0)
        val mlDsaSeed = seeds.copyOfRange(SEED, 2 * SEED)
        val mlDsa = MLDSAPrivateKeyParameters(MLDSAParameters.ml_dsa_65, mlDsaSeed)
        try {
            val ed25519Signature =
                Ed25519Signer().run {
                    init(true, ed25519)
                    update(message, 0, message.size)
                    generateSignature()
                }
            val mlDsaSignature =
                MLDSASigner().run {
                    init(true, ParametersWithRandom(mlDsa, random))
                    update(message, 0, message.size)
                    generateSignature()
                }
            return mapOf("ed25519" to ed25519Signature, "mlDsa" to mlDsaSignature)
        } finally {
            mlDsa.destroy()
            mlDsaSeed.fill(0)
        }
    }

    private fun stored(): Stored? {
        if (!file.exists()) return null
        val bytes = file.readBytes()
        val head = 1 + ED25519_PUBLIC + ML_DSA_PUBLIC
        if (bytes.size <= head) return null
        val alias =
            when (bytes[0]) {
                FORMAT -> ALIAS
                LEGACY_FORMAT -> LEGACY_ALIAS
                else -> return null
            }
        if (!keyStore().containsAlias(alias)) return null
        return Stored(
            bytes[0],
            bytes.copyOfRange(1, 1 + ED25519_PUBLIC),
            bytes.copyOfRange(1 + ED25519_PUBLIC, head),
            bytes.copyOfRange(head, bytes.size),
            bytes,
        )
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    @Suppress("DEPRECATION")
    private fun generate(): PublicKey {
        val store = keyStore()
        if (store.containsAlias(ALIAS)) store.deleteEntry(ALIAS)
        val spec =
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(WRAP_BITS)
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            spec.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL)
        } else {
            spec.setUserAuthenticationValidityDurationSeconds(-1)
        }
        val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore")
        generator.initialize(spec.build())
        return KeyFactory.getInstance(KeyProperties.KEY_ALGORITHM_RSA)
            .generatePublic(X509EncodedKeySpec(generator.generateKeyPair().public.encoded))
    }

    private fun encrypt(public: PublicKey, seeds: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, public, oaep)
        return cipher.doFinal(seeds)
    }

    private fun decrypting(alias: String, invalidated: () -> Unit): Cipher {
        val key = keyStore().getKey(alias, null) as? PrivateKey ?: throw Failure("lost", "the lock key's wrapping key is gone")
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, oaep)
        } catch (gone: KeyPermanentlyInvalidatedException) {
            invalidated()
            throw Failure("lost", "the screen lock was removed, which destroyed the lock key")
        } catch (stale: UserNotAuthenticatedException) {
            throw Failure("cancelled", "the confirmation expired")
        }
        return cipher
    }

    private fun persist(bytes: ByteArray) {
        val temporary = File(file.parentFile, "${file.name}.new")
        try {
            FileOutputStream(temporary).use {
                it.write(bytes)
                it.fd.sync()
            }
            if (!temporary.renameTo(file)) throw IOException("could not store the lock key")
        } finally {
            temporary.delete()
        }
        val directory = Os.open(file.parent, OsConstants.O_RDONLY, 0)
        try {
            Os.fsync(directory)
        } finally {
            Os.close(directory)
        }
    }

    private fun dropLegacy() {
        val store = keyStore()
        if (store.containsAlias(LEGACY_ALIAS) && stored()?.format == FORMAT) store.deleteEntry(LEGACY_ALIAS)
    }

    private fun forget(format: Byte) {
        if (runCatching { file.readBytes().firstOrNull() }.getOrNull() != format) return
        file.delete()
        runCatching { keyStore().deleteEntry(ALIAS) }
        runCatching { keyStore().deleteEntry(LEGACY_ALIAS) }
    }
}
