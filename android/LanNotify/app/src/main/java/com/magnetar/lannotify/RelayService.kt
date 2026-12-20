package com.magnetar.lannotify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

class RelayService : Service() {

    private var worker: RelayThread? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        createChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            stopWorker()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        startForeground(NOTIFICATION_ID, foregroundNotification(getString(R.string.disconnected)))
        if (worker == null) {
            val config = Prefs.load(this)
            if (config.host.isBlank() || config.token.isBlank()) {
                updateState("Open the app and save host + token first")
                stopWorker()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            worker = RelayThread(config, ::postPacket, ::updateState).also { it.start() }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopWorker()
        super.onDestroy()
    }

    private fun stopWorker() {
        worker?.stopRelay()
        worker = null
    }

    private fun foregroundNotification(state: String): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, RelayService::class.java).setAction(ACTION_DISCONNECT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CH_STATUS)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(state)
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, getString(R.string.disconnect), stop)
            .build()
    }

    private fun updateState(state: String) {
        main.post {
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, foregroundNotification(state))
            sendBroadcast(Intent(ACTION_STATUS).setPackage(packageName).putExtra(EXTRA_STATE, state))
        }
    }

    private fun postPacket(packet: NotificationPacket) {
        val channel = NotificationPacket.channelFor(packet.urgency)
        val priority = when (packet.urgency) {
            "low" -> Notification.PRIORITY_LOW
            "critical" -> Notification.PRIORITY_MAX
            else -> Notification.PRIORITY_HIGH
        }
        val builder = Notification.Builder(this, channel)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(packet.title.ifBlank { packet.app })
            .setContentText(packet.body)
            .setSubText(packet.app)
            .setStyle(Notification.BigTextStyle().bigText(packet.body))
            .setWhen(packet.timestamp * 1000L)
            .setShowWhen(true)
            .setAutoCancel(true)
            .setCategory(if (packet.urgency == "critical") Notification.CATEGORY_ALARM else Notification.CATEGORY_MESSAGE)
            .setPriority(priority)

        val id = packet.id.hashCode()
        getSystemService(NotificationManager::class.java).notify(if (id == 0) 1 else id, builder.build())
    }

    companion object {
        const val ACTION_CONNECT = "com.magnetar.lannotify.CONNECT"
        const val ACTION_DISCONNECT = "com.magnetar.lannotify.DISCONNECT"
        const val ACTION_STATUS = "com.magnetar.lannotify.STATUS"
        const val EXTRA_STATE = "state"

        const val CH_LOW = "lan_low"
        const val CH_NORMAL = "lan_normal"
        const val CH_CRITICAL = "lan_critical"
        const val CH_STATUS = "lan_status"
        private const val NOTIFICATION_ID = 1001

        fun createChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java)

            val low = NotificationChannel(
                CH_LOW, context.getString(R.string.channel_low), NotificationManager.IMPORTANCE_LOW
            )
            val normal = NotificationChannel(
                CH_NORMAL, context.getString(R.string.channel_normal), NotificationManager.IMPORTANCE_HIGH
            )
            val critical = NotificationChannel(
                CH_CRITICAL, context.getString(R.string.channel_critical), NotificationManager.IMPORTANCE_HIGH
            )
            critical.enableVibration(true)
            critical.vibrationPattern = longArrayOf(0, 250, 120, 250)

            val status = NotificationChannel(
                CH_STATUS, context.getString(R.string.channel_status), NotificationManager.IMPORTANCE_LOW
            )
            status.setSound(null, null)
            status.enableVibration(false)

            manager.createNotificationChannel(low)
            manager.createNotificationChannel(normal)
            manager.createNotificationChannel(critical)
            manager.createNotificationChannel(status)
        }

        fun postTest(context: Context) {
            createChannels(context)
            val notification = Notification.Builder(context, CH_NORMAL)
                .setSmallIcon(R.drawable.ic_stat)
                .setContentTitle("Magnetar test")
                .setContentText("قناة الإشعارات تعمل بشكل صحيح.")
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_MESSAGE)
                .build()
            context.getSystemService(NotificationManager::class.java).notify(2001, notification)
        }
    }
}
