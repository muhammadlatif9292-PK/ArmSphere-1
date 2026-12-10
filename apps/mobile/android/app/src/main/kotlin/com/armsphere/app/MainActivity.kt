package com.armsphere.app

import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.armsphere.app/biometric_keystore"
        private const val CNIC_OCR_CHANNEL_NAME = "com.armsphere.app/cnic_ocr"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS_PREFIX = "armsphere_applock_v1_"
        private const val AES_TRANSFORMATION = "AES/GCM/NoPadding"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEnrollmentDetectionSupported" -> {
                        result.success(isEnrollmentDetectionSupported())
                    }
                    "provisionEnrollmentKey" -> {
                        val userId = call.argument<String>("userId")?.trim().orEmpty()
                        if (userId.isEmpty()) {
                            result.success("error:missing_user_id")
                        } else {
                            result.success(provisionEnrollmentKey(userId))
                        }
                    }
                    "verifyEnrollmentKey" -> {
                        val userId = call.argument<String>("userId")?.trim().orEmpty()
                        if (userId.isEmpty()) {
                            result.success("error:missing_user_id")
                        } else {
                            result.success(verifyEnrollmentKey(userId))
                        }
                    }
                    "deleteEnrollmentKey" -> {
                        val userId = call.argument<String>("userId")?.trim().orEmpty()
                        if (userId.isEmpty()) {
                            result.success(false)
                        } else {
                            result.success(deleteEnrollmentKey(userId))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CNIC_OCR_CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "recognizeTextFromFile" -> {
                        val imagePath = call.argument<String>("imagePath")?.trim().orEmpty()
                        recognizeTextFromFile(imagePath, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Runs on-device ML Kit text recognition on a locally captured CNIC photo.
     * OCR extracts candidate text purely to pre-fill form fields; it never
     * authenticates a government record.
     */
    private fun recognizeTextFromFile(imagePath: String, result: MethodChannel.Result) {
        if (imagePath.isEmpty()) {
            result.error("INVALID_PATH", "Image path is required for OCR.", null)
            return
        }

        val imageFile = File(imagePath)
        if (!imageFile.exists() || !imageFile.isFile || !imageFile.canRead()) {
            result.error("FILE_NOT_FOUND", "Captured image file could not be read.", null)
            return
        }

        try {
            val inputImage = InputImage.fromFilePath(applicationContext, Uri.fromFile(imageFile))
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)

            recognizer.process(inputImage)
                .addOnSuccessListener { visionText ->
                    result.success(visionText.text)
                }
                .addOnFailureListener { exc ->
                    result.error(
                        "OCR_FAILED",
                        exc.localizedMessage ?: "On-device text recognition failed.",
                        null
                    )
                }
                .addOnCompleteListener {
                    try {
                        recognizer.close()
                    } catch (_: Exception) {
                        // Ignore close errors after result delivery
                    }
                }
        } catch (exc: Exception) {
            result.error(
                "OCR_INIT_ERROR",
                exc.localizedMessage ?: "Could not load image for OCR.",
                null
            )
        }
    }

    private fun isEnrollmentDetectionSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return false
        }
        return try {
            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE)
            keyStore.load(null)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun aliasForUser(userId: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(userId.toByteArray(Charsets.UTF_8))
        val hex = digest.joinToString("") { "%02x".format(it) }.take(32)
        return "$KEY_ALIAS_PREFIX$hex"
    }

    /**
     * Creates a strong-biometric-bound AES-256/GCM key in AndroidKeyStore that is
     * permanently invalidated by the OS whenever the device's enrolled biometric set
     * changes (fingerprint/face added or removed).
     */
    private fun provisionEnrollmentKey(userId: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return "unsupported"
        }
        return try {
            val alias = aliasForUser(userId)
            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE)
            keyStore.load(null)
            if (keyStore.containsAlias(alias)) {
                keyStore.deleteEntry(alias)
            }

            val keyGenerator = KeyGenerator.getInstance(
                KeyProperties.KEY_ALGORITHM_AES,
                ANDROID_KEYSTORE
            )

            val builder = KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setUserAuthenticationParameters(
                    0,
                    KeyProperties.AUTH_BIOMETRIC_STRONG
                )
            } else {
                @Suppress("DEPRECATION")
                builder.setUserAuthenticationValidityDurationSeconds(-1)
            }

            keyGenerator.init(builder.build())
            keyGenerator.generateKey()
            "valid"
        } catch (e: IllegalStateException) {
            // Occurs when no strong biometrics are currently enrolled on the device
            "unsupported"
        } catch (e: Exception) {
            "error:${e.javaClass.simpleName}"
        }
    }

    /**
     * Checks whether the account's Keystore key is still valid or has been permanently
     * invalidated by a change in the device's enrolled biometric credentials.
     *
     * Initializing a Cipher with an invalidated AndroidKeyStore key immediately throws
     * KeyPermanentlyInvalidatedException without leaking key material.
     */
    private fun verifyEnrollmentKey(userId: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return "unsupported"
        }
        return try {
            val alias = aliasForUser(userId)
            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE)
            keyStore.load(null)
            if (!keyStore.containsAlias(alias)) {
                return "missing"
            }
            val secretKey = keyStore.getKey(alias, null) as? SecretKey ?: return "missing"
            val cipher = Cipher.getInstance(AES_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, secretKey)
            "valid"
        } catch (_: KeyPermanentlyInvalidatedException) {
            "invalidated"
        } catch (e: Exception) {
            "error:${e.javaClass.simpleName}"
        }
    }

    private fun deleteEnrollmentKey(userId: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            return false
        }
        return try {
            val alias = aliasForUser(userId)
            val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE)
            keyStore.load(null)
            if (keyStore.containsAlias(alias)) {
                keyStore.deleteEntry(alias)
            }
            true
        } catch (_: Exception) {
            false
        }
    }
}
