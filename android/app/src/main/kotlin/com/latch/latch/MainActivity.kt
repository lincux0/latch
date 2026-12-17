package com.latch.latch

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    private var notificationPermissionRequested = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Keep screenshots and screen recording available across the whole app.
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            KEEP_ALIVE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setActive" -> {
                    val active = call.arguments as? Boolean ?: false
                    val intent = Intent(this, ConnectionKeepAliveService::class.java)
                    try {
                        if (active) {
                            requestNotificationPermissionIfNeeded()
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                        } else {
                            stopService(intent)
                        }
                        result.success(null)
                    } catch (error: SecurityException) {
                        result.error(
                            "keep_alive_denied",
                            error.message ?: "foreground service permission denied",
                            null,
                        )
                    } catch (error: RuntimeException) {
                        result.error(
                            "keep_alive_failed",
                            error.message ?: error.javaClass.simpleName,
                            null,
                        )
                    }
                }
                "getStatus" -> {
                    val prefs = getSharedPreferences(
                        ConnectionKeepAliveService.PREFS_NAME,
                        MODE_PRIVATE,
                    )
                    result.success(
                        mapOf(
                            "running" to ConnectionKeepAliveService.isRunning,
                            "timedOut" to prefs.getBoolean(
                                ConnectionKeepAliveService.KEY_TIMED_OUT,
                                false,
                            ),
                        ),
                    )
                }
                "clearTimeout" -> {
                    getSharedPreferences(
                        ConnectionKeepAliveService.PREFS_NAME,
                        MODE_PRIVATE,
                    ).edit().remove(ConnectionKeepAliveService.KEY_TIMED_OUT).apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_UPDATER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getCacheDir" -> result.success(cacheDir.absolutePath)
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("invalid_url", "URL is required", null)
                        return@setMethodCallHandler
                    }
                    val uri = Uri.parse(url)
                    if (uri.scheme != "https" && uri.scheme != "http") {
                        result.error("invalid_url", "Only http/https URLs are supported", null)
                        return@setMethodCallHandler
                    }
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(null)
                    } catch (error: Exception) {
                        result.error(
                            "open_url_failed",
                            error.message ?: error.javaClass.simpleName,
                            null,
                        )
                    }
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    val expectedSha256 = call.argument<String>("sha256")?.trim()
                    if (path.isNullOrBlank()) {
                        result.error("invalid_apk", "APK path is required", null)
                        return@setMethodCallHandler
                    }
                    if (expectedSha256.isNullOrBlank() ||
                        !SHA256_HEX_REGEX.matches(expectedSha256)
                    ) {
                        result.error(
                            "invalid_checksum",
                            "Valid APK SHA-256 is required",
                            null,
                        )
                        return@setMethodCallHandler
                    }
                    val apk = File(path)
                    if (!apk.exists() || !apk.isFile) {
                        result.error("invalid_apk", "APK file not found", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val actual = try {
                            sha256Hex(apk)
                        } catch (error: Exception) {
                            runOnUiThread {
                                result.error(
                                    "checksum_failed",
                                    error.message ?: error.javaClass.simpleName,
                                    null,
                                )
                            }
                            return@Thread
                        }
                        if (!actual.equals(expectedSha256, ignoreCase = true)) {
                            apk.delete()
                            runOnUiThread {
                                result.error(
                                    "checksum_mismatch",
                                    "APK SHA-256 mismatch",
                                    null,
                                )
                            }
                            return@Thread
                        }
                        runOnUiThread {
                            if (isFinishing || isDestroyed) {
                                result.error("install_cancelled", "Activity closed", null)
                                return@runOnUiThread
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                try {
                                    startActivity(
                                        Intent(
                                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:$packageName"),
                                        ),
                                    )
                                    result.success("permission_required")
                                } catch (error: Exception) {
                                    result.error(
                                        "install_permission_failed",
                                        error.message ?: error.javaClass.simpleName,
                                        null,
                                    )
                                }
                                return@runOnUiThread
                            }
                            try {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    apk,
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive",
                                    )
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success("started")
                            } catch (error: Exception) {
                                result.error(
                                    "install_failed",
                                    error.message ?: error.javaClass.simpleName,
                                    null,
                                )
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SCREEN_SECURITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    val enabled = call.arguments as? Boolean ?: false
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(8192)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) {
                    break
                }
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { byte -> "%02x".format(byte) }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return
        }
        if (notificationPermissionRequested) {
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        notificationPermissionRequested = true
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST,
        )
    }

    companion object {
        private const val KEEP_ALIVE_CHANNEL = "com.latch.latch/keep_alive"
        private const val APP_UPDATER_CHANNEL = "com.latch.latch/app_updater"
        private const val SCREEN_SECURITY_CHANNEL = "com.latch.latch/screen_security"
        private const val NOTIFICATION_PERMISSION_REQUEST = 1001
        private val SHA256_HEX_REGEX = Regex("^[0-9a-fA-F]{64}$")
    }
}
