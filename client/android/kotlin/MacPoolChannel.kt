package com.carriez.flutter_hbb

// MacPool Remote: the calls the MacPool home (Dart, lib/macpool/host/android_*.dart) makes on the
// app's method channel "mChannel". MainActivity hands every call to handle() first (one line the
// rebrand adds, next to upstream's documentPicker.handle()); calls with other names go on to
// upstream's handler unchanged.
//
// Secret store: the bearer token and the machines' connection details, one file per key under
// <no_backup>/macpool-secrets/, each encrypted with AES-256-GCM under a key that lives in the
// Android Keystore (alias KEY_ALIAS, no user authentication, so the app can read its sign-in at
// start). The key never leaves the Keystore; on devices with a TEE or secure element the Keystore
// keeps it in hardware. File format: 1 byte format version, 12 bytes IV, ciphertext with the
// 16-byte tag; the key name is the GCM associated data, so a file cannot be renamed into another
// key. Android 5.1 (API 22, the app's minSdk) has no Keystore AES: "available" is then false and
// the Dart side keeps secrets in memory only.
//
// Nothing here logs a key name's value, a secret or an exception message.

import android.app.Activity
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

object MacPoolChannel {
    private const val KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "io.macpool.remote.secrets.v1"
    private const val SECRETS_DIR = "macpool-secrets"
    private const val FORMAT: Byte = 1
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128
    private const val ERROR = "macpool_secret"

    // Same rule as the Dart side: the state layer's fixed names, no path characters
    private val keyName = Regex("^[A-Za-z0-9_-][A-Za-z0-9._-]*$")

    // One worker: Keystore operations can take a while, and calls run in the order they came
    private val worker = Executors.newSingleThreadExecutor()
    private val mainThread = Handler(Looper.getMainLooper())

    private class SecretException(val code: String) : Exception(code)

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result): Boolean {
        val context = activity.applicationContext
        when (call.method) {
            "macpool_move_task_to_back" -> result.success(activity.moveTaskToBack(true))
            "macpool_device_name" -> result.success(deviceName(context))
            "macpool_secret_available" -> result.success(keystoreAvailable())
            "macpool_secret_read" -> {
                val key = call.argument<String>("key")
                inBackground(result) { read(context, checkKey(key)) }
            }
            "macpool_secret_write" -> {
                val key = call.argument<String>("key")
                val value = call.argument<String>("value")
                inBackground(result) {
                    write(context, checkKey(key), value ?: throw SecretException("bad_value"))
                    null
                }
            }
            "macpool_secret_delete" -> {
                val key = call.argument<String>("key")
                inBackground(result) {
                    delete(context, checkKey(key))
                    null
                }
            }
            else -> return false
        }
        return true
    }

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                mainThread.post { result.success(value) }
            } catch (e: SecretException) {
                mainThread.post { result.error(ERROR, e.code, null) }
            } catch (e: Exception) {
                // The class name only: messages of crypto exceptions are not shown anywhere
                val kind = e.javaClass.simpleName
                mainThread.post { result.error(ERROR, kind, null) }
            }
        }
    }

    /** The name the customer gave the phone (Settings > About), else maker and model. */
    private fun deviceName(context: Context): String {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
                val name = Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
                if (!name.isNullOrBlank()) return name.trim()
            }
        } catch (e: Exception) {
            // Not readable on this device: maker and model below
        }
        val maker = Build.MANUFACTURER?.trim().orEmpty()
        val model = Build.MODEL?.trim().orEmpty()
        return if (maker.isNotEmpty() && !model.startsWith(maker, ignoreCase = true)) {
            "${maker.replaceFirstChar { it.uppercase() }} $model".trim()
        } else {
            model
        }
    }

    private fun keystoreAvailable(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M

    private fun checkKey(key: String?): String {
        if (key == null || !keyName.matches(key)) throw SecretException("bad_key")
        return key
    }

    private fun fileOf(context: Context, key: String): File =
        File(File(context.noBackupFilesDir, SECRETS_DIR), "$key.secret")

    private fun read(context: Context, key: String): String? {
        if (!keystoreAvailable()) throw SecretException("unavailable")
        val file = fileOf(context, key)
        if (!file.isFile) return null
        val sealed = file.readBytes()
        if (sealed.size <= 1 + IV_BYTES || sealed[0] != FORMAT) throw SecretException("bad_file")
        val plain = decrypt(key, sealed)
        try {
            return String(plain, StandardCharsets.UTF_8)
        } finally {
            plain.fill(0)
        }
    }

    private fun write(context: Context, key: String, value: String) {
        if (!keystoreAvailable()) throw SecretException("unavailable")
        val plain = value.toByteArray(StandardCharsets.UTF_8)
        val sealed = try {
            encrypt(key, plain)
        } finally {
            plain.fill(0)
        }
        val file = fileOf(context, key)
        val dir = file.parentFile!!
        if (!dir.isDirectory && !dir.mkdirs()) throw SecretException("no_directory")
        // Through a temporary file and a rename: a crash leaves the old or the new content
        val tmp = File(dir, "${file.name}.tmp")
        FileOutputStream(tmp).use { out ->
            out.write(sealed)
            out.fd.sync()
        }
        if (!tmp.renameTo(file)) {
            tmp.delete()
            throw SecretException("rename_failed")
        }
    }

    private fun delete(context: Context, key: String) {
        val file = fileOf(context, key)
        if (file.exists() && !file.delete()) throw SecretException("delete_failed")
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun secretKey(create: Boolean): SecretKey? {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        if (!create) return null
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }

    private fun encrypt(key: String, plain: ByteArray): ByteArray {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) throw SecretException("unavailable")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val secret = secretKey(create = true) ?: throw SecretException("no_key")
        cipher.init(Cipher.ENCRYPT_MODE, secret)
        cipher.updateAAD(key.toByteArray(StandardCharsets.UTF_8))
        val iv = cipher.iv
        if (iv.size != IV_BYTES) throw SecretException("bad_iv")
        val body = cipher.doFinal(plain)
        return byteArrayOf(FORMAT) + iv + body
    }

    private fun decrypt(key: String, sealed: ByteArray): ByteArray {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) throw SecretException("unavailable")
        // No key (e.g. the app data came from elsewhere): nothing this app can read
        val secret = secretKey(create = false) ?: throw SecretException("no_key")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            secret,
            GCMParameterSpec(TAG_BITS, sealed, 1, IV_BYTES)
        )
        cipher.updateAAD(key.toByteArray(StandardCharsets.UTF_8))
        return cipher.doFinal(sealed, 1 + IV_BYTES, sealed.size - 1 - IV_BYTES)
    }
}
