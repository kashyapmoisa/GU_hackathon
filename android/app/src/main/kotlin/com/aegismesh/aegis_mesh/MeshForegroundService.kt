/*
 * ============================================================================
 *  MeshForegroundService.kt
 *  Package: com.aegismesh.aegis_mesh
 *
 *  An Android Foreground Service that keeps the Nearby Connections mesh
 *  network and location polling alive when the app is backgrounded.
 *
 *  WHY A FOREGROUND SERVICE?
 *  Android's Doze mode and app standby will kill background processes within
 *  minutes during a disaster — exactly when continuous relay is most critical.
 *  A Foreground Service with a persistent notification is the only Android-
 *  sanctioned way to prevent process death without rooting the device.
 *
 *  WAKELOCK:
 *  We acquire a PARTIAL_WAKE_LOCK to prevent CPU sleep during the relay loop.
 *  This is released in onDestroy() to avoid battery drain after the user
 *  deliberately stops the service.
 *
 *  BATTERY AWARENESS:
 *  The service registers a BroadcastReceiver for ACTION_BATTERY_CHANGED and
 *  exposes [isLowBattery] to the Flutter background service layer so it can
 *  implement the polling back-off algorithm described in MeshConstants.
 * ============================================================================
 */

package com.aegismesh.aegis_mesh

import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.*
import androidx.core.app.NotificationCompat
import android.util.Log

/**
 * Foreground Service that hosts the Nearby Connections mesh relay and
 * provides a persistent Android notification to keep the process alive.
 *
 * Started from [MainActivity] via `startForegroundService(intent)` during
 * app initialisation and restarted on boot by [BootReceiver].
 */
class MeshForegroundService : Service() {

    companion object {
        private const val TAG = "MeshForegroundService"

        /** Notification channel ID — must match AndroidManifest.xml. */
        const val CHANNEL_ID = "aegis_mesh_foreground"

        /** Persistent notification ID. */
        const val NOTIFICATION_ID = 1001

        /** Action to start the foreground service from an Intent. */
        const val ACTION_START = "com.aegismesh.START_MESH_SERVICE"

        /** Action to stop the foreground service from an Intent. */
        const val ACTION_STOP  = "com.aegismesh.STOP_MESH_SERVICE"

        /**
         * Battery percentage below which we signal Flutter to apply the
         * location polling back-off (10s → 60s interval).
         */
        const val LOW_BATTERY_THRESHOLD = 15
    }

    // ── WakeLock ──────────────────────────────────────────────────────────────

    /** Prevents CPU sleep while the mesh relay is running. */
    private var wakeLock: PowerManager.WakeLock? = null

    // ── Battery Monitoring ────────────────────────────────────────────────────

    /** Current battery level (0–100). Updated by [batteryReceiver]. */
    var batteryLevel: Int = 100
        private set

    /** `true` if battery is at or below [LOW_BATTERY_THRESHOLD]. */
    val isLowBattery: Boolean get() = batteryLevel <= LOW_BATTERY_THRESHOLD

    /**
     * BroadcastReceiver that monitors battery level changes.
     * Registered with a sticky intent so we get the current level immediately.
     */
    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != Intent.ACTION_BATTERY_CHANGED) return
            val level  = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val scale  = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
            if (level >= 0 && scale > 0) {
                batteryLevel = (level * 100 / scale.toFloat()).toInt()
                Log.d(TAG, "Battery level updated: $batteryLevel%")
                // Update the notification subtitle with current battery level.
                updateNotification()
            }
        }
    }

    // ── Service Lifecycle ─────────────────────────────────────────────────────

    override fun onCreate() {
        super.onCreate()
        Log.i(TAG, "MeshForegroundService created.")

        // Create the notification channel (required on Android 8.0+).
        createNotificationChannel()

        // Acquire a CPU wake lock to prevent the relay loop from freezing.
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "AegisMesh::MeshRelayWakeLock"
        ).apply {
            // Acquire with a 4-hour timeout as a safety net.
            // The service's own lifecycle manages actual release.
            acquire(4 * 60 * 60 * 1000L)
        }
        Log.d(TAG, "WakeLock acquired.")

        // Register the battery receiver.
        registerReceiver(
            batteryReceiver,
            IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Log.i(TAG, "Stop action received — stopping foreground service.")
                stopForegroundAndSelf()
                return START_NOT_STICKY
            }
            else -> {
                // Android 14+ (targetSdk 36): Starting a foreground service with
                // foregroundServiceType="location" requires ACCESS_FINE_LOCATION or
                // ACCESS_COARSE_LOCATION to be granted at the time of the call.
                // On first launch (before onboarding), this permission is not yet
                // granted, so we start without the location type to avoid the crash.
                // The service will be restarted by flutter_background_service once
                // the user grants location permission in the onboarding flow.
                val hasLocation = checkSelfPermission(
                    android.Manifest.permission.ACCESS_FINE_LOCATION
                ) == android.content.pm.PackageManager.PERMISSION_GRANTED ||
                    checkSelfPermission(
                        android.Manifest.permission.ACCESS_COARSE_LOCATION
                    ) == android.content.pm.PackageManager.PERMISSION_GRANTED

                if (hasLocation) {
                    startForeground(NOTIFICATION_ID, buildNotification())
                    Log.i(TAG, "Mesh foreground service started (with location type).")
                } else {
                    // Temporarily start without the location foreground service type.
                    // The onboarding screen will request the permission, after which
                    // BackgroundMeshService restarts this service properly.
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            buildNotification(),
                            android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, buildNotification())
                    }
                    Log.w(TAG, "Mesh foreground service started WITHOUT location type " +
                        "(permission not yet granted — pre-onboarding state).")
                }
            }
        }

        // START_STICKY: Android will restart this service automatically if
        // it is killed by the OS due to memory pressure. Critical for disaster
        // scenarios where the OS may try to reclaim RAM.
        return START_STICKY
    }

    override fun onDestroy() {
        super.onDestroy()
        Log.i(TAG, "MeshForegroundService destroyed.")

        // Release the wake lock to stop draining battery after service stops.
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
                Log.d(TAG, "WakeLock released.")
            }
        }
        wakeLock = null

        try {
            unregisterReceiver(batteryReceiver)
        } catch (e: IllegalArgumentException) {
            // Receiver was not registered — safe to ignore.
        }
    }

    /** Service does not support binding from external components. */
    override fun onBind(intent: Intent?): IBinder? = null

    // ── Notification ──────────────────────────────────────────────────────────

    /**
     * Builds the persistent notification shown while the service is active.
     *
     * The notification:
     * - Is non-dismissible (ongoing = true).
     * - Shows battery level in the subtitle for situational awareness.
     * - Taps open the main app activity.
     * - Has a "Stop Relay" action for when the user no longer needs the mesh.
     */
    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPendingIntent = PendingIntent.getActivity(
            this, 0, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, MeshForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this, 1, stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val batteryText = if (isLowBattery) "⚠ Low battery ($batteryLevel%)" else "Battery: $batteryLevel%"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Aegis Mesh — Relay Active")
            .setContentText("Mesh networking running · $batteryText")
            .setSmallIcon(android.R.drawable.ic_menu_compass) // Replace with app icon
            .setContentIntent(openPendingIntent)
            .setOngoing(true) // Non-dismissible — critical for disaster relay
            .addAction(android.R.drawable.ic_delete, "Stop Relay", stopPendingIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    /** Updates the running notification text (e.g., on battery change). */
    private fun updateNotification() {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, buildNotification())
    }

    /**
     * Creates the notification channel required by Android 8.0+.
     * Uses IMPORTANCE_LOW to avoid sound/vibration for a persistent notification.
     */
    private fun createNotificationChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Aegis Mesh Relay Service",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Keeps the offline mesh network running in the background."
            setShowBadge(false)
        }
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(channel)
    }

    private fun stopForegroundAndSelf() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
