package com.magnetar.lannotify

import org.json.JSONException
import org.json.JSONObject

data class NotificationPacket(
    val id: String,
    val app: String,
    val title: String,
    val body: String,
    val urgency: String,
    val timestamp: Long
) {
    companion object {
        fun fromLine(line: String): NotificationPacket? = try {
            val o = JSONObject(line)
            NotificationPacket(
                id = o.optString("id", ""),
                app = o.optString("app", "Magnetar"),
                title = o.optString("title", ""),
                body = o.optString("body", ""),
                urgency = o.optString("urgency", "normal"),
                timestamp = o.optLong("timestamp", System.currentTimeMillis() / 1000L)
            )
        } catch (_: JSONException) {
            null
        }

        fun channelFor(urgency: String): String = when (urgency) {
            "low" -> RelayService.CH_LOW
            "critical" -> RelayService.CH_CRITICAL
            else -> RelayService.CH_NORMAL
        }
    }
}
