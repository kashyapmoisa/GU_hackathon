/*
 * ============================================================================
 *  MainActivity.kt
 *  Package: com.aegismesh.aegis_mesh
 *
 *  The Android entry point. Responsible for:
 *    1. Wiring the Flutter MethodChannel (Dart → Kotlin commands).
 *    2. Wiring the Flutter EventChannel (Kotlin → Dart event stream).
 *    3. Owning and delegating to [MeshService].
 *    4. Starting [MeshForegroundService] to keep the process alive.
 *
 *  CHANNEL PROTOCOL:
 *
 *  MethodChannel: "com.aegismesh/mesh"
 *  ┌─────────────────────────┬─────────────────────────────────────────────┐
 *  │ Method                  │ Arguments / Return                          │
 *  ├─────────────────────────┼─────────────────────────────────────────────┤
 *  │ startMesh               │ {deviceName: String} → void                 │
 *  │ stopMesh                │ none → void                                  │
 *  │ broadcastSos            │ {sosJson: String} → Int (peers reached)     │
 *  │ sendSosToEndpoint       │ {sosJson: String, endpointId: String} → void│
 *  │ getConnectedEndpoints   │ none → List<String>                         │
 *  │ isActive                │ none → Boolean                              │
 *  └─────────────────────────┴─────────────────────────────────────────────┘
 *
 *  EventChannel: "com.aegismesh/mesh_events"
 *  Emits JSON strings representing either:
 *    - SOS record payloads:   { "type": "sos", "uuid": "...", ... }
 *    - Node events:           { "type": "node_event", "endpointId": "...", "status": "..." }
 *    - Error events:          EventChannel error(code, message)
 * ============================================================================
 */

package com.aegismesh.aegis_mesh

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Main Android Activity for Aegis Mesh.
 *
 * Extends [FlutterActivity] which handles all Flutter rendering and plugin
 * registration. We override [configureFlutterEngine] to register our custom
 * MethodChannel and EventChannel bridges.
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "MainActivity"

        /** MethodChannel name — must match lib/data/mesh_channel.dart */
        private const val MESH_METHOD_CHANNEL = "com.aegismesh/mesh"

        /** EventChannel name — must match lib/data/mesh_channel.dart */
        private const val MESH_EVENT_CHANNEL = "com.aegismesh/mesh_events"
    }

    // ── Services ──────────────────────────────────────────────────────────────

    /** The shared SeenMessageCache — owned here so it persists across MeshService restarts. */
    private val seenCache = SeenMessageCache()

    /** The Nearby Connections mesh manager. */
    private lateinit var meshService: MeshService

    // ── Flutter Channels ──────────────────────────────────────────────────────

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    // ── Activity Lifecycle ────────────────────────────────────────────────────

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Initialise MeshService with application context (not activity context)
        // to prevent memory leaks when the activity is recreated on rotation.
        meshService = MeshService(
            context  = applicationContext,
            seenCache = seenCache
        )

        // Start the foreground service to keep the process alive in the background.
        startMeshForegroundService()

        Log.i(TAG, "MainActivity created. MeshService and ForegroundService initialised.")
    }

    override fun onDestroy() {
        super.onDestroy()
        meshService.destroy()
        Log.i(TAG, "MainActivity destroyed. MeshService coroutine scope cancelled.")
    }

    // ── Flutter Engine Configuration ──────────────────────────────────────────

    /**
     * Called when the Flutter engine is attached. Registers our custom channels.
     *
     * This is preferred over the deprecated `registerWith` pattern. All channel
     * registration happens here to ensure the engine is fully initialised.
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // ── MethodChannel: Dart → Kotlin commands ─────────────────────────────
        methodChannel = MethodChannel(messenger, MESH_METHOD_CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                handleMethodCall(call.method, call.arguments, result)
            }
        }

        // ── EventChannel: Kotlin → Dart event stream ──────────────────────────
        eventChannel = EventChannel(messenger, MESH_EVENT_CHANNEL).also { channel ->
            channel.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    Log.i(TAG, "Flutter EventChannel stream opened.")
                    meshService.setEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    Log.i(TAG, "Flutter EventChannel stream cancelled.")
                    meshService.setEventSink(null)
                }
            })
        }

        Log.i(TAG, "Flutter channels registered: MethodChannel + EventChannel.")
    }

    // ── MethodChannel Handler ─────────────────────────────────────────────────

    /**
     * Dispatches incoming Dart method calls to the appropriate [MeshService] method.
     *
     * All argument validation happens here. If required arguments are missing,
     * we return a MethodChannel error instead of crashing.
     *
     * @param method The method name from the Dart MethodChannel.call().
     * @param arguments The argument map passed from Dart.
     * @param result The result callback to send the response back to Dart.
     */
    private fun handleMethodCall(
        method: String,
        arguments: Any?,
        result: MethodChannel.Result
    ) {
        Log.d(TAG, "MethodChannel call: $method")

        @Suppress("UNCHECKED_CAST")
        val args = arguments as? Map<String, Any?>

        try {
            when (method) {

                // ── startMesh ─────────────────────────────────────────────────
                "startMesh" -> {
                    val deviceName = args?.get("deviceName") as? String
                        ?: android.os.Build.MODEL
                    meshService.startMesh(deviceName)
                    result.success(null)
                }

                // ── stopMesh ──────────────────────────────────────────────────
                "stopMesh" -> {
                    meshService.stopMesh()
                    result.success(null)
                }

                // ── broadcastSos ──────────────────────────────────────────────
                "broadcastSos" -> {
                    val sosJson = args?.get("sosJson") as? String
                    if (sosJson.isNullOrBlank()) {
                        result.error("INVALID_ARG", "sosJson is required and must not be blank.", null)
                        return
                    }
                    // Mark this device's own SOS as seen before broadcasting to
                    // prevent it from being relayed back to us by a peer.
                    val uuid = extractUuid(sosJson)
                    if (uuid != null) seenCache.markSeen(uuid)

                    val peerCount = meshService.broadcast(sosJson, excludeEndpointId = null)
                    result.success(peerCount)
                }

                // ── sendSosToEndpoint ─────────────────────────────────────────
                "sendSosToEndpoint" -> {
                    val sosJson    = args?.get("sosJson") as? String
                    val endpointId = args?.get("endpointId") as? String
                    if (sosJson.isNullOrBlank() || endpointId.isNullOrBlank()) {
                        result.error("INVALID_ARG", "sosJson and endpointId are required.", null)
                        return
                    }
                    meshService.sendToEndpoint(sosJson, endpointId)
                    result.success(null)
                }

                // ── getConnectedEndpoints ─────────────────────────────────────
                "getConnectedEndpoints" -> {
                    result.success(meshService.getConnectedEndpointIds())
                }

                // ── isActive ──────────────────────────────────────────────────
                "isActive" -> {
                    result.success(meshService.isActive)
                }

                // ── Unknown method ────────────────────────────────────────────
                else -> {
                    Log.w(TAG, "MethodChannel: unhandled method '$method'")
                    result.notImplemented()
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error handling method '$method': $e")
            result.error("MESH_ERROR", e.message ?: "Unknown error", null)
        }
    }

    // ── Private Helpers ───────────────────────────────────────────────────────

    /** Starts [MeshForegroundService] to keep the process alive in the background. */
    private fun startMeshForegroundService() {
        val intent = Intent(this, MeshForegroundService::class.java).apply {
            action = MeshForegroundService.ACTION_START
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        Log.i(TAG, "MeshForegroundService start requested.")
    }

    /**
     * Extracts the "uuid" field from a JSON string without a full parse.
     * Used to pre-mark own-originated SOS messages as seen.
     *
     * @param json Raw JSON string of the SOSRecord.
     * @return The UUID string, or null if not found.
     */
    private fun extractUuid(json: String): String? {
        return try {
            org.json.JSONObject(json).optString("uuid").ifBlank { null }
        } catch (e: Exception) {
            null
        }
    }
}
