/*
 * ============================================================================
 *  BootReceiver.kt
 *  Package: com.aegismesh.aegis_mesh
 *
 *  Receives the BOOT_COMPLETED broadcast and restarts MeshForegroundService
 *  automatically after the device reboots. Critical for disaster scenarios
 *  where devices may lose power and need to rejoin the mesh automatically.
 * ============================================================================
 */

package com.aegismesh.aegis_mesh

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/**
 * BroadcastReceiver that restarts the mesh foreground service after device boot.
 *
 * Registered in AndroidManifest.xml with the RECEIVE_BOOT_COMPLETED permission.
 * On Android 8.0+ we must use `startForegroundService` instead of `startService`.
 */
class BootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "BootReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return

        Log.i(TAG, "Device booted — restarting MeshForegroundService.")

        val serviceIntent = Intent(context, MeshForegroundService::class.java).apply {
            action = MeshForegroundService.ACTION_START
        }

        // On Android 8.0+ (API 26+), background services must be started
        // as foreground services — use startForegroundService.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(serviceIntent)
        } else {
            context.startService(serviceIntent)
        }
    }
}
