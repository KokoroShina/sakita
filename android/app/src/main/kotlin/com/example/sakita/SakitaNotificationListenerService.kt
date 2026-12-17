package com.example.sakita

import android.app.Notification
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import java.util.ArrayDeque

class SakitaNotificationListenerService : NotificationListenerService() {

    companion object {
        private const val NATIVE_PREFS_NAME = "sakita_native_prefs"
        private const val KEY_NATIVE_WHITELIST = "whitelisted_financial_packages"
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_FLUTTER_WHITELIST = "flutter.whitelisted_financial_packages"
        private const val FLUTTER_JSON_LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"
        private const val MAX_BUFFERED_EVENTS = 50
        private const val DEDUP_WINDOW_MS = 3000L

        val DEFAULT_WHITELISTED_PACKAGES: Set<String> = setOf(
            "id.dana",
            "com.gojek.app",
            "com.bca",
            "com.bca.mybca",
            "com.seabank.id",
            "com.btpn.jago",
            "id.co.bca.digital.blu",
            "com.shopee.id",
        )

        private val PRIVACY_GATE_REGEX = Regex(
            """\b(otp|kode\s+verifikasi|rahasia|pin|password|promo|diskon|cashback\s+hingga|voucher|berhadiah)\b""",
            setOf(RegexOption.IGNORE_CASE),
        )

        private val mainHandler = Handler(Looper.getMainLooper())
        private val lock = Any()
        private var eventSink: EventChannel.EventSink? = null
        private val pendingEvents = ArrayDeque<Map<String, Any>>()

        private var lastSignature: String? = null
        private var lastTimestampMs: Long = 0L

        fun setEventSink(sink: EventChannel.EventSink?) {
            val toFlush: List<Map<String, Any>>
            synchronized(lock) {
                eventSink = sink
                if (sink != null && pendingEvents.isNotEmpty()) {
                    toFlush = pendingEvents.toList()
                    pendingEvents.clear()
                } else {
                    toFlush = emptyList()
                }
            }
            if (sink != null && toFlush.isNotEmpty()) {
                mainHandler.post {
                    for (payload in toFlush) {
                        sink.success(payload)
                    }
                }
            }
        }

        fun saveWhitelistedPackages(context: Context, packages: List<String>) {
            val prefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putStringSet(KEY_NATIVE_WHITELIST, packages.toSet())
                .apply()
        }

        fun getWhitelistedPackages(context: Context): Set<String> {
            val nativePrefs = context.getSharedPreferences(NATIVE_PREFS_NAME, Context.MODE_PRIVATE)
            if (nativePrefs.contains(KEY_NATIVE_WHITELIST)) {
                return nativePrefs.getStringSet(KEY_NATIVE_WHITELIST, emptySet())?.toSet()
                    ?: emptySet()
            }

            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            if (flutterPrefs.contains(KEY_FLUTTER_WHITELIST)) {
                try {
                    val raw = flutterPrefs.all[KEY_FLUTTER_WHITELIST]
                    when (raw) {
                        is Set<*> -> {
                            return raw.filterIsInstance<String>().toSet()
                        }
                        is String -> {
                            if (raw.startsWith(FLUTTER_JSON_LIST_PREFIX)) {
                                val jsonStr = raw.removePrefix(FLUTTER_JSON_LIST_PREFIX)
                                val array = JSONArray(jsonStr)
                                val result = mutableSetOf<String>()
                                for (i in 0 until array.length()) {
                                    val item = array.optString(i)
                                    if (item.isNotBlank()) {
                                        result.add(item)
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

        private fun dispatchToFlutter(payload: Map<String, Any>) {
            val activeSink: EventChannel.EventSink?
            synchronized(lock) {
                activeSink = eventSink
                if (activeSink == null) {
                    if (pendingEvents.size >= MAX_BUFFERED_EVENTS) {
                        pendingEvents.removeFirst()
                    }
                    pendingEvents.addLast(payload)
                }
            }
            if (activeSink != null) {
                mainHandler.post {
                    activeSink.success(payload)
                }
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return

        val packageName = sbn.packageName ?: return
        val whitelist = getWhitelistedPackages(applicationContext)
        if (!whitelist.contains(packageName)) return

        val notification = sbn.notification ?: return
        if (sbn.isOngoing) return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()

        val body = when {
            bigText.isNotEmpty() && text.isNotEmpty() && bigText.contains(text) -> bigText
            bigText.isNotEmpty() && text.isNotEmpty() -> "$text $bigText"
            bigText.isNotEmpty() -> bigText
            else -> text
        }

        val combinedText = listOf(title, body)
            .filter { it.isNotEmpty() }
            .joinToString(" - ")
            .replace(Regex("""\s+"""), " ")
            .trim()

        if (combinedText.isEmpty()) return

        // Defense-in-depth local Pre-LLM Privacy Gate at native Kotlin layer:
        // OTP, verification codes, PIN, passwords, and promo spam are discarded immediately.
        if (isBlockedByPrivacyGate(combinedText)) return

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

        dispatchToFlutter(payload)
    }
}
