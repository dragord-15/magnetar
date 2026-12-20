package com.magnetar.lannotify

import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException

class RelayThread(
    private val config: Prefs.Config,
    private val onPacket: (NotificationPacket) -> Unit,
    private val onState: (String) -> Unit
) : Thread("magnetar-lan-relay") {

    @Volatile
    private var running = true
    private var socket: Socket? = null

    fun stopRelay() {
        running = false
        try {
            socket?.close()
        } catch (_: IOException) {
        }
        interrupt()
    }

    override fun run() {
        var backoff = 1000L

        while (running) {
            try {
                val s = Socket()
                socket = s
                s.tcpNoDelay = true
                s.keepAlive = true
                s.soTimeout = 30_000
                s.connect(InetSocketAddress(config.host, config.port), 3000)

                val writer = BufferedWriter(OutputStreamWriter(s.getOutputStream(), Charsets.UTF_8))
                writer.write("AUTH ${config.token}\n")
                writer.flush()

                val reader = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
                if (reader.readLine() == "AUTH_OK") {
                    backoff = 1000L
                    onState("Connected · ${config.host}:${config.port}")

                    while (running) {
                        val line = reader.readLine() ?: break
                        if (line.isEmpty()) continue
                        val packet = NotificationPacket.fromLine(line) ?: continue
                        onPacket(packet)
                    }
                } else {
                    onState("Token rejected by Linux host")
                }
            } catch (_: SocketTimeoutException) {
                if (running) onState("No data · reconnecting in ${backoff / 1000}s")
            } catch (_: Exception) {
                if (running) onState("Disconnected · retry in ${backoff / 1000}s")
            } finally {
                try {
                    socket?.close()
                } catch (_: IOException) {
                }
                socket = null
            }

            if (!running) break
            try {
                Thread.sleep(backoff)
            } catch (_: InterruptedException) {
            }
            backoff = minOf(backoff * 2, 30_000L)
        }
        onState("Stopped")
    }
}
