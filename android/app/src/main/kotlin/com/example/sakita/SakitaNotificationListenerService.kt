package com.example.sakita

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject

class SakitaNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val TAG = "SakitaNotifListener"
        private const val NATIVE_PREFS_NAME = "sakita_native_prefs"
        private const val KEY_NATIVE_WHITELIST = "whitelisted_financial_packages"
        private const val KEY_PENDING_EVENTS = "pending_notification_events"
        private const val KEY_DIAGNOSTIC_LOGS = "notification_diagnostic_logs"
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_FLUTTER_WHITELIST = "flutter.whitelisted_financial_packages"
        private const val FLUTTER_JSON_LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"
        private const val MAX_BUFFERED_EVENTS = 100
        private const val MAX_DIAGNOSTIC_LOGS = 30
        private const val DEDUP_WINDOW_MS = 3000L

        @Volatile
        var isConnected: Boolean = false
            private set

        val DEFAULT_WHITELISTED_PACKAGES: Set<String> = setOf(
            // E-Wallets
            "id.dana",
            "com.gojek.gopay",
            "com.gojek.gopaymerchant",
            "com.gojek.app",
            "ovo.id",
            "com.shopeepay.id",
            "com.shopee.id",
            "com.telkom.mwallet",
            "id.co.bankbjb.digicash",
            "com.bjb.digicashmerchant",
            // Bank Konvensional, BUMN & BPD
            "com.bca",
            "com.bca.mybca.omni.android",
            "id.bmri.livin",
            "id.co.bri.brimo",
            "id.bni.wondr",
            "src.com.bni",
            "id.co.bni.merchant",
            "id.co.bankbsi.byond",
            "com.bsm.activity2",
            "gurilap.bjbmobile",
            "com.bjbsmb",
            "com.bankbjb.digi",
            "id.co.bankbjb.digi",
            "com.cimbniaga.mobile.android",
            "net.myinfosys.PermataMobileX",
            "com.ocbcnisp.onemobileapp",
            // Bank Digital
            "id.co.bankbkemobile.digitalbank",
            "com.jago.digitalBanking",
            "com.bcadigital.blu",
            "com.btpn.dc",
            "com.bnc.finance",
            "id.co.superbank.mobile",
            "com.alloapp.yump",
            "com.bjj.banksaqu",
            "id.co.krom.mobile",
        )

        private val LEGACY_PACKAGE_MIGRATIONS: Map<String, String> = mapOf(
            "com.seabank.id" to "id.co.bankbkemobile.digitalbank",
            "com.btpn.jago" to "com.jago.digitalBanking",
            "com.bca.mybca" to "com.bca.mybca.omni.android",
            "id.co.bca.digital.blu" to "com.bcadigital.blu",
            "com.shopee.pay.id" to "com.shopeepay.id",
            "com.allobank.allobank" to "com.alloapp.yump",
        )

        private val PRIVACY_GATE_REGEX = Regex(
            """\b(otp|kode\s+verifikasi|rahasia|pin|password|promo|diskon|cashback\s+hingga|voucher|berhadiah)\b""",
            setOf(RegexOption.IGNORE_CASE),
        )

        private val mainHandler = Handler(Looper.getMainLooper())
        private val lock = Any()
        private var eventSink: EventChannel.EventSink? = null

        private var lastSignature: String? = null
        private var lastTimestampMs: Long = 0L

        fun requestServiceRebind(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
                return false
            }
            return try {
                val componentName = ComponentName(
                    context.applicationContext,
                    SakitaNotificationListenerService::class.java,
                )
                requestRebind(componentName)
                Log.d(TAG, "Requested NotificationListenerService rebind")
                true
            } catch (e: Exception) {
                Log.w(TAG, "Failed to request rebind: ${e.message}")
                false
            }
        }

        fun setEventSink(context: Context, sink: EventChannel.EventSink?) {
            val toFlush: List<Map<String, Any>>
            synchronized(lock) {
                eventSink = sink
                toFlush = if (sink != null) {
                    drainPersistedEvents(context)
                } else {
                    emptyList()
                }
            }
            if (sink != null && toFlush.isNotEmpty()) {
                Log.d(TAG, "Flushing ${toFlush.size} persisted notification event(s) to Flutter")
                mainHandler.post {
                    for (payload in toFlush) {
                        sink.success(payload)
                    }
                }
            }
        }

        fun flushPendingEvents(context: Context): Int {
            val activeSink: EventChannel.EventSink?
            val toFlush: List<Map<String, Any>>
            synchronized(lock) {
                activeSink = eventSink
                toFlush = if (activeSink != null) {
                    drainPersistedEvents(context)
                } else {
                    emptyList()
                }
            }
            if (activeSink != null && toFlush.isNotEmpty()) {
                mainHandler.post {
                    for (payload in toFlush) {
                        activeSink.success(payload)
                    }
                }
            }
            return toFlush.size
        }

        fun saveWhitelistedPackages(context: Context, packages: List<String>) {
            val normalized = packages
                .map { pkg -> LEGACY_PACKAGE_MIGRATIONS[pkg] ?: pkg }
                .filter { it.isNotBlank() }
                .toSet()
            val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putStringSet(KEY_NATIVE_WHITELIST, normalized)
                .apply()
        }

        fun getWhitelistedPackages(context: Context): Set<String> {
            val nativePrefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            if (nativePrefs.contains(KEY_NATIVE_WHITELIST)) {
                val raw = nativePrefs.getStringSet(KEY_NATIVE_WHITELIST, emptySet())?.toSet()
                    ?: emptySet()
                return raw.map { pkg -> LEGACY_PACKAGE_MIGRATIONS[pkg] ?: pkg }.toSet()
            }

            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            if (flutterPrefs.contains(KEY_FLUTTER_WHITELIST)) {
                try {
                    val raw = flutterPrefs.all[KEY_FLUTTER_WHITELIST]
                    when (raw) {
                        is Set<*> -> {
                            return raw
                                .filterIsInstance<String>()
                                .map { pkg -> LEGACY_PACKAGE_MIGRATIONS[pkg] ?: pkg }
                                .toSet()
                        }
                        is String -> {
                            if (raw.startsWith(FLUTTER_JSON_LIST_PREFIX)) {
                                val jsonStr = raw.removePrefix(FLUTTER_JSON_LIST_PREFIX)
                                val array = JSONArray(jsonStr)
                                val result = mutableSetOf<String>()
                                for (i in 0 until array.length()) {
                                    val item = array.optString(i)
                                    if (item.isNotBlank()) {
                                        result.add(LEGACY_PACKAGE_MIGRATIONS[item] ?: item)
                                    }
                                }
                                return result
                            }
                        }
                    }
                } catch (_: Exception) {
                    // Fallback to default whitelist if FlutterSharedPreferences format cannot be decoded.
                }
            }

            return DEFAULT_WHITELISTED_PACKAGES
        }

        fun isBlockedByPrivacyGate(rawText: String): Boolean {
            val trimmed = rawText.trim()
            if (trimmed.isEmpty()) return true
            return PRIVACY_GATE_REGEX.containsMatchIn(trimmed)
        }

        private fun appendDiagnosticLog(
            context: Context,
            packageName: String,
            status: String,
            preview: String = "",
        ) {
            synchronized(lock) {
                val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
                val existingRaw = prefs.getString(KEY_DIAGNOSTIC_LOGS, null)
                val array = try {
                    if (existingRaw.isNullOrBlank()) JSONArray() else JSONArray(existingRaw)
                } catch (_: Exception) {
                    JSONArray()
                }

                val entry = JSONObject().apply {
                    put("timestamp", System.currentTimeMillis())
                    put("packageName", packageName)
                    put("status", status)
                    put("preview", preview.take(90))
                }
                array.put(entry)

                val trimmed = if (array.length() > MAX_DIAGNOSTIC_LOGS) {
                    val sliced = JSONArray()
                    val start = array.length() - MAX_DIAGNOSTIC_LOGS
                    for (i in start until array.length()) {
                        sliced.put(array.get(i))
                    }
                    sliced
                } else {
                    array
                }

                prefs.edit().putString(KEY_DIAGNOSTIC_LOGS, trimmed.toString()).apply()
            }
        }

        fun getDiagnosticLogs(context: Context): List<Map<String, Any>> {
            synchronized(lock) {
                val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
                val existingRaw = prefs.getString(KEY_DIAGNOSTIC_LOGS, null)
                if (existingRaw.isNullOrBlank()) return emptyList()

                val result = mutableListOf<Map<String, Any>>()
                try {
                    val array = JSONArray(existingRaw)
                    for (i in array.length() - 1 downTo 0) {
                        val obj = array.optJSONObject(i) ?: continue
                        result.add(
                            mapOf(
                                "timestamp" to obj.optLong("timestamp", 0L),
                                "packageName" to obj.optString("packageName", ""),
                                "status" to obj.optString("status", ""),
                                "preview" to obj.optString("preview", ""),
                            ),
                        )
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to read diagnostic logs: ${e.message}")
                }
                return result
            }
        }

        fun clearDiagnosticLogs(context: Context) {
            synchronized(lock) {
                val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
                prefs.edit().remove(KEY_DIAGNOSTIC_LOGS).apply()
            }
        }

        private fun persistPendingEvent(context: Context, payload: Map<String, Any>) {
            val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            val existingRaw = prefs.getString(KEY_PENDING_EVENTS, null)
            val array = try {
                if (existingRaw.isNullOrBlank()) JSONArray() else JSONArray(existingRaw)
            } catch (_: Exception) {
                JSONArray()
            }

            val obj = JSONObject()
            for ((k, v) in payload) {
                obj.put(k, v)
            }
            array.put(obj)

            val trimmed = if (array.length() > MAX_BUFFERED_EVENTS) {
                val sliced = JSONArray()
                val start = array.length() - MAX_BUFFERED_EVENTS
                for (i in start until array.length()) {
                    sliced.put(array.get(i))
                }
                sliced
            } else {
                array
            }

            prefs.edit().putString(KEY_PENDING_EVENTS, trimmed.toString()).apply()
        }

        private fun drainPersistedEvents(context: Context): List<Map<String, Any>> {
            val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            val existingRaw = prefs.getString(KEY_PENDING_EVENTS, null)
            if (existingRaw.isNullOrBlank()) return emptyList()

            prefs.edit().remove(KEY_PENDING_EVENTS).apply()

            val result = mutableListOf<Map<String, Any>>()
            try {
                val array = JSONArray(existingRaw)
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i) ?: continue
                    val map = mutableMapOf<String, Any>()
                    val keys = obj.keys()
                    while (keys.hasNext()) {
                        val key = keys.next()
                        val value = obj.opt(key)
                        if (value != null && value != JSONObject.NULL) {
                            map[key] = value
                        }
                    }
                    if (map.isNotEmpty()) {
                        result.add(map)
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Failed to decode persisted pending notifications: ${e.message}")
            }
            return result
        }

        private fun dispatchToFlutter(context: Context, payload: Map<String, Any>) {
            val activeSink: EventChannel.EventSink?
            synchronized(lock) {
                activeSink = eventSink
                if (activeSink == null) {
                    persistPendingEvent(context, payload)
                }
            }
            val pkg = payload["packageName"]?.toString().orEmpty()
            val preview = payload["rawText"]?.toString().orEmpty()
            if (activeSink != null) {
                appendDiagnosticLog(context, pkg, "DISPATCHED", preview)
                mainHandler.post {
                    activeSink.success(payload)
                }
            } else {
                appendDiagnosticLog(context, pkg, "QUEUED_BG", preview)
                Log.d(TAG, "Flutter UI inactive; persisted notification event from $pkg")
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        Log.d(TAG, "SakitaNotificationListenerService connected")
    }

    override fun onListenerDisconnected() {
        isConnected = false
        super.onListenerDisconnected()
        Log.d(TAG, "SakitaNotificationListenerService disconnected")
        requestServiceRebind(applicationContext)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        isConnected = true

        val packageName = sbn.packageName ?: return
        if (packageName == applicationContext.packageName) return

        val notification = sbn.notification ?: return
        if (sbn.isOngoing) return

        val whitelist = getWhitelistedPackages(applicationContext)
        if (!whitelist.contains(packageName)) {
            // Log non-whitelisted package ID ONLY (zero message content) so user can
            // identify unrecognized bank/e-wallet packages in Settings -> Diagnostik.
            if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) == 0) {
                appendDiagnosticLog(applicationContext, packageName, "NOT_WHITELISTED")
            }
            return
        }

        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) {
            appendDiagnosticLog(applicationContext, packageName, "SKIPPED_SUMMARY")
            return
        }

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val subText = extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim().orEmpty()
        val textLines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim() }
            ?.filter { it.isNotEmpty() }
            ?.joinToString(" | ")
            .orEmpty()

        val body = when {
            bigText.isNotEmpty() && text.isNotEmpty() && bigText.contains(text) -> bigText
            bigText.isNotEmpty() && text.isNotEmpty() -> "$text $bigText"
            bigText.isNotEmpty() -> bigText
            text.isNotEmpty() -> text
            textLines.isNotEmpty() -> textLines
            else -> subText
        }

        val combinedText = listOf(title, body)
            .filter { it.isNotEmpty() }
            .joinToString(" - ")
            .replace(Regex("""\s+"""), " ")
            .trim()

        if (combinedText.isEmpty()) {
            appendDiagnosticLog(applicationContext, packageName, "SKIPPED_EMPTY")
            return
        }

        // Defense-in-depth local Pre-LLM Privacy Gate at native Kotlin layer:
        // OTP, verification codes, PIN, passwords, and promo spam are discarded immediately.
        if (isBlockedByPrivacyGate(combinedText)) {
            appendDiagnosticLog(applicationContext, packageName, "BLOCKED_PRIVACY")
            return
        }

        val now = System.currentTimeMillis()
        val signature = "$packageName|$combinedText"
        synchronized(lock) {
            if (signature == lastSignature && (now - lastTimestampMs) < DEDUP_WINDOW_MS) {
                return
            }
            lastSignature = signature
            lastTimestampMs = now
        }

        val payload: Map<String, Any> = mapOf(
            "packageName" to packageName,
            "title" to title,
            "text" to text,
            "bigText" to bigText,
            "rawText" to combinedText,
            "timestamp" to if (sbn.postTime > 0L) sbn.postTime else now,
        )

        dispatchToFlutter(applicationContext, payload)
    }
}
