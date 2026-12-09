package com.example.campusconnect

import android.app.Activity
import android.content.Intent
import android.net.Uri
import java.io.ByteArrayOutputStream

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Android-only secure session persistence without adding a third-party plugin. */
class MainActivity : FlutterActivity() {
    private var imageResult: MethodChannel.Result? = null
    private val channelName = "campusconnect/secure_token"
    private val keyAlias = "campusconnect_session_aes_v1"
    private val preferences by lazy {
        getSharedPreferences("campusconnect_encrypted_session", MODE_PRIVATE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "campusconnect/images")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") {
                    result.notImplemented()
                } else if (imageResult != null) {
                    result.error("BUSY", "An image selection is already open", null)
                } else {
                    try {
                        imageResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/jpeg", "image/png"))
                        }
                        startActivityForResult(intent, 812)
                    } catch (_: Exception) {
                        imageResult = null
                        result.error("PICKER", "Could not open image picker", null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "campusconnect/contact")
            .setMethodCallHandler { call, result ->
                if (call.method != "dial") {
                    result.notImplemented()
                } else {
                    val number = call.argument<String>("number")?.trim()
                    if (number.isNullOrEmpty()) {
                        result.error("INVALID_NUMBER", "A shared contact number is required", null)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null))
                            if (intent.resolveActivity(packageManager) == null) {
                                result.error("NO_DIALER", "No phone dialer is available", null)
                            } else {
                                startActivity(intent)
                                result.success(null)
                            }
                        } catch (_: Exception) {
                            result.error("DIALER", "Could not open the phone dialer", null)
                        }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "read" -> result.success(readToken())
                        "readAccounts" -> result.success(readEncrypted("accounts"))
                        "writeAccounts" -> {
                            val data = call.argument<String>("data")
                            require(!data.isNullOrEmpty())
                            check(preferences.edit()
                                .putString("accounts", encrypt(data))
                                .remove("blob")
                                .remove("portal")
                                .commit())
                            result.success(null)
                        }
                        "readPortal" -> result.success(preferences.getString("portal", null))
                        "writePortal" -> {
                            val portal = call.argument<String>("portal")
                            if (portal !in setOf("student", "clubAdmin", "studentAffairs")) {
                                result.error("INVALID_PORTAL", "Invalid portal", null)
                            } else {
                                preferences.edit().putString("portal", portal).apply()
                                result.success(null)
                            }
                        }
                        "write" -> {
                            val token = call.argument<String>("token")
                            if (token.isNullOrEmpty()) {
                                result.error("INVALID_TOKEN", "Token must not be empty", null)
                            } else {
                                writeToken(token)
                                result.success(null)
                            }
                        }
                        "delete" -> {
                            check(preferences.edit().remove("blob").remove("portal")
                                .remove("accounts").commit())
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("STORAGE_UNAVAILABLE", "Android secure storage failed", null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 812) return
        val result = imageResult ?: return
        imageResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val output = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val length = input.read(buffer)
                    if (length < 0) break
                    if (output.size() + length > 512 * 1024) {
                        result.error("SIZE", "Choose an image up to 512 KiB", null)
                        return
                    }
                    output.write(buffer, 0, length)
                }
                output.toByteArray()
            } ?: throw IllegalStateException("Image unavailable")
            result.success(bytes)
        } catch (_: Exception) {
            result.error("READ", "Could not read selected image", null)
        }
    }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(keyAlias, null)
        if (existing is SecretKey) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            keyAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun writeToken(token: String) {
        check(preferences.edit().putString("blob", encrypt(token)).commit())
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(cipher.iv + encrypted, Base64.NO_WRAP)
    }

    private fun readToken(): String? = readEncrypted("blob")

    private fun readEncrypted(field: String): String? {
        val packed = preferences.getString(field, null) ?: return null
        return try {
            val bytes = Base64.decode(packed, Base64.DEFAULT)
            if (bytes.size <= 12) throw IllegalArgumentException("Invalid encrypted data")
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
            String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8)
        } catch (_: Exception) {
            // Android KeyStore keys cannot be restored from a different device.
            check(preferences.edit().remove(field).commit())
            null
        }
    }
}
