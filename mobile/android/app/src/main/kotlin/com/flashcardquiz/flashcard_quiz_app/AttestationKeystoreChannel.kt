package com.flashcardquiz.flashcard_quiz_app

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityServiceException
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/**
 * Native Android-only security bridge for Phase 3:
 * - Non-exportable EC P-256 (`secp256r1`) keypair in `AndroidKeyStore`
 * - `SHA256withECDSA` Proof-of-Possession signing
 * - Runtime hardware security-level verification via `KeyInfo.getSecurityLevel()` (API >= 31)
 *   and `KeyInfo.isInsideSecureHardware()` (API 24..30)
 * - Official Google Play Integrity API token requests
 */
class AttestationKeystoreChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.flashcardquiz.flashcard_quiz_app/attestation_keystore"
        const val DEFAULT_KEY_ALIAS = "flashcard_gateway_install_ec_p256"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ensureKeyPair" -> {
                val alias = call.argument<String>("alias")?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_KEY_ALIAS
                try {
                    result.success(ensureKeyPair(alias))
                } catch (e: Exception) {
                    result.error("KEYSTORE_ERROR", e.message ?: "Failed to ensure EC keypair", null)
                }
            }
            "getKeySecurityInfo" -> {
                val alias = call.argument<String>("alias")?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_KEY_ALIAS
                try {
                    result.success(inspectKeySecurityInfo(alias, strongBoxAttempted = false))
                } catch (e: Exception) {
                    result.error("KEYSTORE_INSPECT_ERROR", e.message ?: "Failed to inspect key", null)
                }
            }
            "signPayload" -> {
                val payload = call.argument<String>("payload")
                val alias = call.argument<String>("alias")?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_KEY_ALIAS
                if (payload == null) {
                    result.error("INVALID_ARGUMENTS", "payload is required", null)
                    return
                }
                try {
                    result.success(signPayload(alias, payload))
                } catch (e: Exception) {
                    result.error("KEYSTORE_SIGN_ERROR", e.message ?: "Failed to sign payload", null)
                }
            }
            "verifySignatureLocal" -> {
                val payload = call.argument<String>("payload")
                val signatureB64 = call.argument<String>("signatureBase64")
                val alias = call.argument<String>("alias")?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_KEY_ALIAS
                if (payload == null || signatureB64 == null) {
                    result.error("INVALID_ARGUMENTS", "payload and signatureBase64 are required", null)
                    return
                }
                try {
                    result.success(verifySignatureLocal(alias, payload, signatureB64))
                } catch (e: Exception) {
                    result.error("KEYSTORE_VERIFY_ERROR", e.message ?: "Failed to verify signature", null)
                }
            }
            "requestPlayIntegrityToken" -> {
                val nonce = call.argument<String>("nonce")
                val cloudProjectNumber = call.argument<Number>("cloudProjectNumber")?.toLong()
                if (nonce.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENTS", "nonce is required", null)
                    return
                }
                requestPlayIntegrityToken(nonce, cloudProjectNumber, result)
            }
            "deleteKeyPair" -> {
                val alias = call.argument<String>("alias")?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_KEY_ALIAS
                try {
                    val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
                    if (ks.containsAlias(alias)) {
                        ks.deleteEntry(alias)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("KEYSTORE_DELETE_ERROR", e.message ?: "Failed to delete key", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun ensureKeyPair(alias: String): Map<String, Any?> {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        var strongBoxAttempted = false

        if (!ks.containsAlias(alias)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                strongBoxAttempted = true
                try {
                    generateEcP256KeyPair(alias, requestStrongBox = true)
                } catch (_: StrongBoxUnavailableException) {
                    generateEcP256KeyPair(alias, requestStrongBox = false)
                } catch (e: Exception) {
                    // Some OEMs throw ProviderException wrapping StrongBoxUnavailableException
                    if (e.cause is StrongBoxUnavailableException ||
                        e.message?.contains("StrongBox", ignoreCase = true) == true
                    ) {
                        generateEcP256KeyPair(alias, requestStrongBox = false)
                    } else {
                        throw e
                    }
                }
            } else {
                generateEcP256KeyPair(alias, requestStrongBox = false)
            }
        }

        return inspectKeySecurityInfo(alias, strongBoxAttempted = strongBoxAttempted)
    }

    private fun generateEcP256KeyPair(alias: String, requestStrongBox: Boolean) {
        val kpg = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_EC,
            ANDROID_KEYSTORE,
        )
        val builder = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)

        if (requestStrongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            builder.setIsStrongBoxBacked(true)
        }

        kpg.initialize(builder.build())
        kpg.generateKeyPair()
    }

    @Suppress("DEPRECATION")
    private fun inspectKeySecurityInfo(
        alias: String,
        strongBoxAttempted: Boolean,
    ): Map<String, Any?> {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (!ks.containsAlias(alias)) {
            return mapOf(
                "exists" to false,
                "alias" to alias,
                "keySecurityLevel" to "unknown",
                "isInsideSecureHardware" to false,
                "privateKeyExportable" to false,
                "androidApiLevel" to Build.VERSION.SDK_INT,
            )
        }

        val privateKey = ks.getKey(alias, null) as PrivateKey
        val cert = ks.getCertificate(alias)
        val publicKeyEncoded = cert.publicKey.encoded
        val publicKeySpkiB64 = Base64.encodeToString(publicKeyEncoded, Base64.NO_WRAP)
        val pubKeySha256 = MessageDigest.getInstance("SHA-256")
            .digest(publicKeySpkiB64.toByteArray(StandardCharsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

        val keyFactory = KeyFactory.getInstance(privateKey.algorithm, ANDROID_KEYSTORE)
        val keyInfo = keyFactory.getKeySpec(privateKey, KeyInfo::class.java)

        val securityLevel: String
        val isHardwareBacked: Boolean
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            when (keyInfo.securityLevel) {
                KeyProperties.SECURITY_LEVEL_STRONGBOX -> {
                    securityLevel = "strongbox"
                    isHardwareBacked = true
                }
                KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT,
                KeyProperties.SECURITY_LEVEL_UNKNOWN_SECURE -> {
                    securityLevel = "tee"
                    isHardwareBacked = true
                }
                KeyProperties.SECURITY_LEVEL_SOFTWARE -> {
                    securityLevel = "software"
                    isHardwareBacked = false
                }
                else -> {
                    securityLevel = "unknown"
                    isHardwareBacked = false
                }
            }
        } else {
            isHardwareBacked = keyInfo.isInsideSecureHardware
            securityLevel = if (isHardwareBacked) "tee" else "software"
        }

        // Private keys inside AndroidKeyStore always return null for encoded material (non-exportable).
        val privateKeyExportable = privateKey.encoded != null

        return mapOf(
            "exists" to true,
            "alias" to alias,
            "algorithm" to privateKey.algorithm,
            "keySize" to keyInfo.keySize,
            "keySecurityLevel" to securityLevel,
            "isInsideSecureHardware" to isHardwareBacked,
            "privateKeyExportable" to privateKeyExportable,
            "strongBoxAttempted" to strongBoxAttempted,
            "androidApiLevel" to Build.VERSION.SDK_INT,
            "publicKeySpkiBase64" to publicKeySpkiB64,
            "publicKeySha256" to pubKeySha256,
        )
    }

    private fun signPayload(alias: String, payloadUtf8: String): String {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val privateKey = ks.getKey(alias, null) as? PrivateKey
            ?: throw IllegalStateException("Key alias '$alias' not found in AndroidKeyStore")
        val signature = Signature.getInstance("SHA256withECDSA")
        signature.initSign(privateKey)
        signature.update(payloadUtf8.toByteArray(StandardCharsets.UTF_8))
        val signedBytes = signature.sign()
        return Base64.encodeToString(signedBytes, Base64.NO_WRAP)
    }

    private fun verifySignatureLocal(
        alias: String,
        payloadUtf8: String,
        signatureBase64: String,
    ): Boolean {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val cert = ks.getCertificate(alias) ?: return false
        val sigBytes = Base64.decode(signatureBase64, Base64.DEFAULT)
        val verifier = Signature.getInstance("SHA256withECDSA")
        verifier.initVerify(cert.publicKey)
        verifier.update(payloadUtf8.toByteArray(StandardCharsets.UTF_8))
        return verifier.verify(sigBytes)
    }

    private fun requestPlayIntegrityToken(
        nonce: String,
        cloudProjectNumber: Long?,
        result: MethodChannel.Result,
    ) {
        try {
            val integrityManager = IntegrityManagerFactory.create(context)
            val requestBuilder = IntegrityTokenRequest.builder().setNonce(nonce)
            if (cloudProjectNumber != null && cloudProjectNumber > 0L) {
                requestBuilder.setCloudProjectNumber(cloudProjectNumber)
            }
            integrityManager.requestIntegrityToken(requestBuilder.build())
                .addOnSuccessListener { response ->
                    result.success(
                        mapOf(
                            "ok" to true,
                            "token" to response.token(),
                        ),
                    )
                }
                .addOnFailureListener { ex ->
                    val code = if (ex is IntegrityServiceException) {
                        ex.errorCode
                    } else {
                        -1
                    }
                    result.success(
                        mapOf(
                            "ok" to false,
                            "errorCode" to code,
                            "errorMessage" to (ex.message ?: "Play Integrity request failed"),
                        ),
                    )
                }
        } catch (e: Exception) {
            result.success(
                mapOf(
                    "ok" to false,
                    "errorCode" to -1,
                    "errorMessage" to (e.message ?: "Play Integrity initialization error"),
                ),
            )
        }
    }
}
