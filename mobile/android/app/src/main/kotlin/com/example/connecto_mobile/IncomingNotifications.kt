package com.example.connecto_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

class ConnectoMessagingService : FlutterFirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        when (message.data["event"]) {
            "incoming_call" -> {
                val id = message.data["callId"] ?: return
                if (!IncomingNotifications.hasActivity) {
                    IncomingNotifications.debug(this, "Call skipped because the app is closed", id)
                    return
                }
                val expiry = message.data["expiresAtMs"]?.toLongOrNull() ?: return
                val remaining = expiry - System.currentTimeMillis()
                if (remaining <= 0) {
                    IncomingNotifications.debug(this, "Expired call push", id)
                    return
                }
                IncomingNotifications.showCall(this, id, message.data, remaining)
            }
            // Firebase displays the existing notification payload in the background.
            "new_message" -> if (IncomingNotifications.foreground) {
                IncomingNotifications.showChat(this, message)
            }
        }
    }
}

internal object IncomingNotifications {
    private const val callChannel = "connecto_incoming_calls"
    private const val chatChannel = "connecto_messages"
    private const val callNotification = 601

    @Volatile var hasActivity = false
    @Volatile var foreground = false

    private var presentedCallId: String? = null

    @Synchronized
    fun bannerPresented(context: Context, id: String) {
        presentedCallId = id
        clear(context, id)
    }

    fun debug(context: Context, message: String, id: String) {
        if ((context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            Log.d("ConnectoCalls", "$message: $id")
        }
    }

    fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        context.getSystemService(NotificationManager::class.java).createNotificationChannels(listOf(
            NotificationChannel(callChannel, "Incoming Connecto calls", NotificationManager.IMPORTANCE_HIGH),
            NotificationChannel(chatChannel, "Connecto chats", NotificationManager.IMPORTANCE_HIGH),
        ))
    }

    fun canPopUp(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        return manager.areNotificationsEnabled() && (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            (manager.getNotificationChannel(callChannel)?.importance ?: 0) >= NotificationManager.IMPORTANCE_HIGH)
    }

    fun clear(context: Context, id: String) {
        context.getSystemService(NotificationManager::class.java).cancel(id, callNotification)
    }

    @Synchronized
    fun showCall(context: Context, id: String, data: Map<String, String>, remaining: Long) {
        if (presentedCallId == id) {
            debug(context, "Call already shown in Connecto", id)
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) {
            debug(context, "Device notifications disabled", id)
            return
        }
        val name = data["callerName"]?.takeIf { it.isNotBlank() } ?: "Connecto caller"
        val video = data["service"] == "video"
        val avatar = Icon.createWithResource(context, android.R.drawable.ic_menu_myplaces)
        fun action(choice: String): PendingIntent {
            val target = Intent(context, MainActivity::class.java)
                .setAction("connecto.call.$id.$choice")
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra("connectoCallId", id)
                .putExtra("connectoCallChoice", choice)
            return PendingIntent.getActivity(context, 0, target,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        val builder = builder(context, callChannel)
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setLargeIcon(avatar)
            .setContentTitle(name)
            .setContentText(if (video) "Incoming video call" else "Incoming audio call")
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(action("open"))
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) builder.setTimeoutAfter(remaining)
        builder.addAction(android.R.drawable.ic_menu_close_clear_cancel, "Decline", action("decline"))
            .addAction(android.R.drawable.sym_action_call, "Accept", action("accept"))
        manager.notify(id, callNotification, builder.build())
        debug(context, "Call notification posted", id)
    }

    fun showChat(context: Context, message: RemoteMessage) {
        val target = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        val open = PendingIntent.getActivity(context, 0, target,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        manager.notify(message.messageId, 602, builder(context, chatChannel)
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle(message.notification?.title ?: "New message")
            .setContentText(message.notification?.body ?: "Open Connecto to view your message.")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build())
    }

    private fun builder(context: Context, channel: String): Notification.Builder {
        createChannels(context)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, channel)
        else Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
            .setDefaults(Notification.DEFAULT_ALL)
    }
}
