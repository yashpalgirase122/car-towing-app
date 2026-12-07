package com.cartowing.car_towing_flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

object BookingNotificationHelper {
    const val CHANNEL_ID = "car_towing_bookings"
    private const val CHANNEL_NAME = "Booking Alerts"

    @Volatile
    private var activeChannelRef: WeakReference<MethodChannel>? = null

    fun attachChannel(channel: MethodChannel?) {
        activeChannelRef = if (channel != null) WeakReference(channel) else null
    }

    fun emitToFlutter(method: String, payload: Map<String, Any?>) {
        val channel = activeChannelRef?.get() ?: return
        Handler(Looper.getMainLooper()).post {
            try {
                channel.invokeMethod(method, payload)
            } catch (_: Exception) {
            }
        }
    }

    fun extractPayload(intent: Intent?): Map<String, String>? {
        val extras = intent?.extras ?: return null
        val bookingId = extras.getString("booking_id")?.trim()
        if (bookingId.isNullOrEmpty()) return null
        val map = mutableMapOf<String, String>()
        for (key in listOf(
            "booking_id",
            "booking_code",
            "event_type",
            "pickup_location",
            "drop_location",
            "distance",
            "estimated_fare",
            "driver_share",
            "payment_method",
            "vehicle_type",
            "car_model",
            "driver_name",
            "driver_vehicle",
            "amount",
            "payout_status"
        )) {
            val v = extras.getString(key)
            if (!v.isNullOrEmpty()) map[key] = v
        }
        return map
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Instant CAR TOWING APP booking and assignment alerts"
                    enableVibration(true)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    fun showSystemNotification(
        context: Context,
        title: String,
        body: String,
        data: Map<String, String>
    ) {
        ensureChannel(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

        val intent = Intent(context, MainActivity::class.java).apply {
            action = "FLUTTER_NOTIFICATION_CLICK"
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            data.forEach { (k, v) -> putExtra(k, v) }
        }

        val reqCode = (data["booking_id"] ?: title).hashCode()
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pendingIntent = PendingIntent.getActivity(context, reqCode, intent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        builder
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            builder.setPriority(Notification.PRIORITY_HIGH)
        }

        nm.notify(reqCode, builder.build())
    }
}

class CarTowingFirebaseMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        super.onNewToken(token)
        BookingNotificationHelper.emitToFlutter("onTokenRefresh", mapOf("token" to token))
    }

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        super.onMessageReceived(remoteMessage)
        val data = remoteMessage.data
        val title = remoteMessage.notification?.title ?: data["title"] ?: "CAR TOWING APP"
        val body = remoteMessage.notification?.body ?: data["body"] ?: "You have a booking update."

        BookingNotificationHelper.showSystemNotification(
            applicationContext,
            title,
            body,
            data
        )

        BookingNotificationHelper.emitToFlutter(
            "onForegroundNotification",
            mapOf(
                "title" to title,
                "body" to body,
                "data" to data
            )
        )
    }
}
