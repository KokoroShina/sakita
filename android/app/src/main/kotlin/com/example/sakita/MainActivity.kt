package com.example.sakita

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "com.example.sakita/notifications_method"
        private const val EVENT_CHANNEL = "com.example.sakita/notifications_events"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isNotificationAccessGranted" -> {
                        result.success(isNotificationServiceEnabled())
                    }

                    "isListenerConnected" -> {
                        result.success(SakitaNotificationListenerService.isConnected)
                    }

                    "requestNotificationRebind" -> {
                        val ok = SakitaNotificationListenerService.requestServiceRebind(
                            applicationContext,
                        )
                        result.success(ok)
                    }

                    "getNotificationDiagnostics" -> {
                        result.success(
                            SakitaNotificationListenerService.getDiagnosticLogs(
                                applicationContext,
                            ),
                        )
                    }

                    "clearNotificationDiagnostics" -> {
                        SakitaNotificationListenerService.clearDiagnosticLogs(
                            applicationContext,
                        )
                        result.success(true)
                    }

                    "flushPendingNotifications" -> {
                        val flushed = SakitaNotificationListenerService.flushPendingEvents(
                            applicationContext,
                        )
                        result.success(flushed)
                    }

                    "openNotificationAccessSettings" -> {
                        openNotificationListenerSettings()
                        result.success(true)
                    }

                    "isIgnoringBatteryOptimizations" -> {
                        result.success(checkIgnoringBatteryOptimizations())
                    }

                    "requestIgnoreBatteryOptimizations" -> {
                        openIgnoreBatteryOptimizationsSettings()
                        result.success(true)
                    }

                    "getDeviceManufacturer" -> {
                        result.success(
                            mapOf(
                                "manufacturer" to (Build.MANUFACTURER ?: ""),
                                "brand" to (Build.BRAND ?: ""),
                                "model" to (Build.MODEL ?: ""),
                            ),
                        )
                    }

                    "setWhitelistedPackages" -> {
                        val packagesArg = call.argument<List<*>>("packages")
                            ?: (call.arguments as? List<*>)
                        val packages = packagesArg
                            ?.filterIsInstance<String>()
                            ?.map { it.trim() }
                            ?.filter { it.isNotEmpty() }
                            ?: emptyList()
                        SakitaNotificationListenerService.saveWhitelistedPackages(
                            applicationContext,
                            packages,
                        )
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        SakitaNotificationListenerService.setEventSink(applicationContext, events)
                    }

                    override fun onCancel(arguments: Any?) {
                        SakitaNotificationListenerService.setEventSink(applicationContext, null)
                    }
                },
            )
    }

    override fun onResume() {
        super.onResume()
        if (isNotificationServiceEnabled() && !SakitaNotificationListenerService.isConnected) {
            SakitaNotificationListenerService.requestServiceRebind(applicationContext)
        }
        SakitaNotificationListenerService.flushPendingEvents(applicationContext)
    }

    override fun onDestroy() {
        SakitaNotificationListenerService.setEventSink(applicationContext, null)
        super.onDestroy()
    }

    private fun isNotificationServiceEnabled(): Boolean {
        val enabledListeners = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners",
        ) ?: return false

        val listeners = enabledListeners.split(":")
        for (listener in listeners) {
            val component = ComponentName.unflattenFromString(listener)
            if (component != null && component.packageName == packageName) {
                return true
            }
        }
        return false
    }

    private fun openNotificationListenerSettings() {
        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun checkIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
            ?: return false
        return powerManager.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openIgnoreBatteryOptimizationsSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return
        }
        try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {
            val fallbackIntent = Intent(
                Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS,
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(fallbackIntent)
        }
    }
}
