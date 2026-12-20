package com.magnetar.lannotify

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.widget.Button
import android.widget.EditText
import android.widget.TextView

class MainActivity : Activity() {

    private lateinit var hostField: EditText
    private lateinit var portField: EditText
    private lateinit var tokenField: EditText
    private lateinit var statusText: TextView

    private val statusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val state = intent.getStringExtra(RelayService.EXTRA_STATE) ?: "Unknown"
            statusText.text = "الحالة: $state"
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        RelayService.createChannels(this)

        hostField = findViewById(R.id.host)
        portField = findViewById(R.id.port)
        tokenField = findViewById(R.id.token)
        statusText = findViewById(R.id.status)

        val config = Prefs.load(this)
        hostField.setText(config.host)
        portField.setText(config.port.toString())
        tokenField.setText(config.token)

        findViewById<Button>(R.id.connect).setOnClickListener { connect() }
        findViewById<Button>(R.id.disconnect).setOnClickListener { disconnect() }
        findViewById<Button>(R.id.test).setOnClickListener {
            ensureNotificationPermission()
            RelayService.postTest(this)
        }

        ensureNotificationPermission()
    }

    override fun onStart() {
        super.onStart()
        val filter = IntentFilter(RelayService.ACTION_STATUS)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(statusReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(statusReceiver, filter)
        }
    }

    override fun onStop() {
        unregisterReceiver(statusReceiver)
        super.onStop()
    }

    private fun ensureNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 42)
        }
    }

    private fun connect() {
        val host = hostField.text.toString().trim()
        val port = portField.text.toString().trim().toIntOrNull() ?: 8765
        val token = tokenField.text.toString().trim()

        if (host.isEmpty() || port !in 1..65535 || token.isEmpty()) {
            statusText.text = "الحالة: أدخل IP و المنفذ و الرمز قبل الاتصال"
            return
        }
        if (token.any { it.isWhitespace() }) {
            statusText.text = "الحالة: الرمز يجب ألا يحتوي على مسافات"
            return
        }

        val config = Prefs.Config(host, port, token)
        Prefs.save(this, config)
        ensureNotificationPermission()
        statusText.text = "الحالة: جارٍ الاتصال بـ $host:$port"
        startForegroundService(Intent(this, RelayService::class.java).setAction(RelayService.ACTION_CONNECT))
    }

    private fun disconnect() {
        startService(Intent(this, RelayService::class.java).setAction(RelayService.ACTION_DISCONNECT))
        statusText.text = "الحالة: غير متصل"
    }
}
