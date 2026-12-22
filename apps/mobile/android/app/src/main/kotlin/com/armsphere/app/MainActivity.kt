package com.armsphere.app

import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.core.content.FileProvider
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.armsphere.app/biometric_keystore"
        private const val CNIC_OCR_CHANNEL_NAME = "com.armsphere.app/cnic_ocr"
        private const val SHARE_CARDS_CHANNEL_NAME = "com.armsphere.mobile/share_cards"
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CARDS_CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveCardImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName")?.trim().orEmpty()
                        saveCardImageToGallery(bytes, fileName, result)
                    }
                    "shareCardImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName")?.trim().orEmpty()
                        val text = call.argument<String>("text")?.trim().orEmpty()
                        val subject = call.argument<String>("subject")?.trim()
                        shareCardImage(bytes, fileName, text, subject, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun sanitizeCardFileName(rawName: String): String {
        val base = rawName.substringAfterLast('/').substringAfterLast('\\')
            .replace("..", "")
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .trim('_', '.', ' ')
        val stem = if (base.isEmpty()) "armsphere_card_${System.currentTimeMillis()}" else base
        return if (stem.lowercase().endsWith(".png")) stem else "$stem.png"
    }

    /**
     * Saves a PNG share card to `Pictures/ArmSphere` using Android 10-15 Scoped Storage
     * MediaStore (`RELATIVE_PATH` + `IS_PENDING`), with a legacy public-pictures fallback
     * for Android 9 and below.
     */
    private fun saveCardImageToGallery(
        bytes: ByteArray?,
        rawFileName: String,
        result: MethodChannel.Result
    ) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_IMAGE", "Card image bytes are empty.", null)
            return
        }

        val safeName = sanitizeCardFileName(rawFileName)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = applicationContext.contentResolver
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(
                        MediaStore.Images.Media.RELATIVE_PATH,
                        "${Environment.DIRECTORY_PICTURES}/ArmSphere"
                    )
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }

                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                if (uri == null) {
                    result.error("SAVE_FAILED", "Could not allocate gallery entry.", null)
                    return
                }

                try {
                    val out = resolver.openOutputStream(uri)
                    if (out == null) {
                        resolver.delete(uri, null, null)
                        result.error("SAVE_FAILED", "Could not open gallery stream.", null)
                        return
                    }
                    out.use { stream ->
                        stream.write(bytes)
                        stream.flush()
                    }
                    val finishValues = ContentValues().apply {
                        put(MediaStore.Images.Media.IS_PENDING, 0)
                    }
                    resolver.update(uri, finishValues, null, null)
                    result.success(true)
                } catch (exc: Exception) {
                    resolver.delete(uri, null, null)
                    result.error(
                        "SAVE_FAILED",
                        exc.localizedMessage ?: "Failed to write card image to gallery.",
                        null
                    )
                }
            } else {
                @Suppress("DEPRECATION")
                val picturesRoot = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_PICTURES
                )
                val targetDir = File(picturesRoot, "ArmSphere")
                if (!targetDir.exists() && !targetDir.mkdirs()) {
                    result.error("SAVE_FAILED", "Could not create Pictures/ArmSphere folder.", null)
                    return
                }
                val outFile = File(targetDir, safeName)
                val dirCanonical = targetDir.canonicalPath
                val fileCanonical = outFile.canonicalPath
                if (!fileCanonical.startsWith("$dirCanonical${File.separator}")) {
                    result.error("INVALID_FILENAME", "Invalid destination file path.", null)
                    return
                }
                FileOutputStream(outFile).use { stream ->
                    stream.write(bytes)
                    stream.flush()
                }
                MediaScannerConnection.scanFile(
                    applicationContext,
                    arrayOf(outFile.absolutePath),
                    arrayOf("image/png"),
                    null
                )
                result.success(true)
            }
        } catch (exc: Exception) {
            result.error(
                "SAVE_FAILED",
                exc.localizedMessage ?: "Could not save card image to gallery.",
                null
            )
        }
    }

    /**
     * Writes a PNG share card to `cacheDir/shared_cards/` (mapped by `@xml/share_file_paths`)
     * and launches the native Android share sheet with temporary read permission.
     */
    private fun shareCardImage(
        bytes: ByteArray?,
        rawFileName: String,
        text: String,
        subject: String?,
        result: MethodChannel.Result
    ) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_IMAGE", "Card image bytes are empty.", null)
            return
        }

        val safeName = sanitizeCardFileName(rawFileName)
        try {
            val shareDir = File(applicationContext.cacheDir, "shared_cards")
            if (!shareDir.exists() && !shareDir.mkdirs()) {
                result.error("SHARE_FAILED", "Could not prepare share cache directory.", null)
                return
            }
            val targetFile = File(shareDir, safeName)
            val dirCanonical = shareDir.canonicalPath
            val fileCanonical = targetFile.canonicalPath
            if (!fileCanonical.startsWith("$dirCanonical${File.separator}")) {
                result.error("INVALID_FILENAME", "Invalid share file path.", null)
                return
            }
            FileOutputStream(targetFile).use { stream ->
                stream.write(bytes)
                stream.flush()
            }

            val contentUri = FileProvider.getUriForFile(
                applicationContext,
                "${applicationContext.packageName}.fileprovider",
                targetFile
            )

            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, contentUri)
                if (text.isNotEmpty()) {
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                if (!subject.isNullOrEmpty()) {
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(shareIntent, subject ?: "Share ArmSphere Card")
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(chooser)
            result.success(true)
        } catch (exc: Exception) {
            result.error(
                "SHARE_FAILED",
                exc.localizedMessage ?: "Could not open native share sheet.",
                null
            )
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
