package com.latch.latch

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                    } catch (error: RuntimeException) {
                        result.error(
                            "keep_alive_failed",
                            error.message ?: error.javaClass.simpleName,
                            null,
                        )
                    } catch (error: SecurityException) {
                        result.error(
                            "keep_alive_denied",
                            error.message ?: "foreground service permission denied",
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
        private const val NOTIFICATION_PERMISSION_REQUEST = 1001
    }
}
