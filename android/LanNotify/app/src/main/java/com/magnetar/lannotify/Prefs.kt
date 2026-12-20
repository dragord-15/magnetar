package com.magnetar.lannotify

import android.content.Context

object Prefs {
    private const val FILE = "lan_notify"
    private const val HOST = "host"
    private const val PORT = "port"
    private const val TOKEN = "token"

    data class Config(val host: String, val port: Int, val token: String)

    fun load(context: Context): Config {
        val p = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        return Config(
            host = p.getString(HOST, "") ?: "",
            port = p.getInt(PORT, 8765),
            token = p.getString(TOKEN, "") ?: ""
        )
    }

    fun save(context: Context, config: Config) {
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putString(HOST, config.host)
            .putInt(PORT, config.port)
            .putString(TOKEN, config.token)
            .apply()
    }
}
