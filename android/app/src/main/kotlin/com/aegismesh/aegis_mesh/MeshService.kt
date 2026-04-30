/*
 * ============================================================================
 *  MeshService.kt
 *  Package: com.aegismesh.aegis_mesh
 *
 *  The heart of the Aegis Mesh P2P network — implements Google Nearby
 *  Connections API with Strategy.P2P_CLUSTER so every device simultaneously
 *  advertises itself as a host AND discovers other hosts as a client.
 *
 *  MULTI-HOP ROUTING ALGORITHM:
 *  ┌──────────────────────────────────────────────────────────────┐
 *  │  1. Device A triggers SOS → broadcasts payload to Device B   │
 *  │  2. Device B receives payload:                               │
 *  │     a. Check SeenMessageCache for payload.uuid               │
 *  │     b. If SEEN  → drop silently (loop prevention)            │
 *  │     c. If UNSEEN:                                            │
 *  │        - markSeen(uuid)                                      │
 *  │        - Increment hopCount                                  │
 *  │        - Forward to all endpoints EXCEPT the sender          │
 *  │        - Push payload to Flutter via EventChannel            │
 *  └──────────────────────────────────────────────────────────────┘
 *
 *  WHY P2P_CLUSTER?
 *  P2P_STAR would require a single hub — catastrophic if that device dies.
 *  P2P_CLUSTER allows every device to maintain up to N connections as both
 *  advertiser and discoverer simultaneously, creating a true resilient mesh.
 *
 *  STRATEGY TRADE-OFF:
 *  P2P_CLUSTER has lower throughput than P2P_POINT_TO_POINT but provides
 *  maximum redundancy — the correct choice for disaster scenarios where
 *  network reliability >> throughput.
 * ============================================================================
 */

package com.aegismesh.aegis_mesh

import android.content.Context
import android.util.Log
import com.google.android.gms.nearby.Nearby
import com.google.android.gms.nearby.connection.*
import io.flutter.plugin.common.EventChannel
import kotlinx.coroutines.*
import org.json.JSONObject
import java.nio.charset.StandardCharsets

/**
 * Manages the entire Nearby Connections lifecycle for Aegis Mesh.
 *
 * Instantiated and held by [MainActivity]. Exposes methods called via the
 * Flutter [MethodChannel] and emits incoming SOS payloads to Flutter via the
 * [EventChannel] event sink.
 *
 * @param context Application context. Do NOT pass Activity context to avoid
 *   memory leaks — Nearby Connections outlives individual Activity instances.
 * @param seenCache Shared [SeenMessageCache] for deduplication.
 * @param serviceId The Nearby Connections service ID (must match all peers).
 */
class MeshService(
    private val context: Context,
    private val seenCache: SeenMessageCache,
    private val serviceId: String = "com.aegismesh.nearby"
) {
    companion object {
        private const val TAG = "MeshService"

        /** Maximum hop count before a message is dropped. */
        private const val MAX_HOP_COUNT = 10

        /** Prefix added to device names for Aegis Mesh peers. */
        private const val DEVICE_NAME_PREFIX = "AegisMesh_"

        /** Interval (ms) at which the expired-entry eviction runs. */
        private const val CACHE_EVICTION_INTERVAL_MS = 5 * 60 * 1000L
    }

    // ── State ─────────────────────────────────────────────────────────────────

    /** Map of currently connected endpoint IDs → display names. */
    private val connectedEndpoints = mutableMapOf<String, String>()

    /** Flutter EventSink — null when the Flutter listener is not active. */
    private var eventSink: EventChannel.EventSink? = null

    /**
     * Whether this MeshService is actively advertising and discovering.
     * Exposed to Flutter via MethodChannel for status display.
     */
    var isActive: Boolean = false
        private set

    // ── Coroutine Scope ───────────────────────────────────────────────────────

    /**
     * Service-scoped coroutine dispatcher for Nearby API callbacks.
     * Using SupervisorJob so a failure in one child doesn't cancel others.
     */
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    // ── Nearby Connections Client ─────────────────────────────────────────────

    private val connectionsClient: ConnectionsClient by lazy {
        Nearby.getConnectionsClient(context)
    }

    // ── Public API ────────────────────────────────────────────────────────────

    /**
     * Registers the Flutter [EventChannel.EventSink] for pushing incoming
     * SOS payloads to the Dart side.
     *
     * Called by [MainActivity] when Flutter's EventChannel stream is listened to.
     *
     * @param sink The EventSink provided by Flutter. Null when stream is cancelled.
     */
    fun setEventSink(sink: EventChannel.EventSink?) {
        this.eventSink = sink
        Log.d(TAG, "EventSink ${if (sink != null) "registered" else "cleared"}.")
    }

    /**
     * Starts Nearby Connections advertising so remote peers can discover us,
     * AND starts discovery to find other advertising peers.
     *
     * Both operations run simultaneously — this is what makes P2P_CLUSTER work.
     * Each device is both a "server" (advertiser) and a "client" (discoverer).
     *
     * @param deviceName Human-readable name broadcast to peers.
     */
    fun startMesh(deviceName: String) {
        if (isActive) {
            Log.w(TAG, "startMesh() called but mesh is already active.")
            return
        }
        Log.i(TAG, "Starting mesh as '$deviceName'...")

        startAdvertising(deviceName)
        startDiscovery()

        // Schedule periodic SeenMessageCache eviction.
        serviceScope.launch {
            while (isActive) {
                delay(CACHE_EVICTION_INTERVAL_MS)
                seenCache.evictExpired()
                Log.d(TAG, "SeenMessageCache eviction: ${seenCache.size} entries remain.")
            }
        }

        isActive = true
    }

    /**
     * Stops advertising, discovery, and disconnects from all endpoints.
     * Cancels the service coroutine scope.
     */
    fun stopMesh() {
        Log.i(TAG, "Stopping mesh...")
        connectionsClient.stopAdvertising()
        connectionsClient.stopDiscovery()
        connectionsClient.stopAllEndpoints()
        connectedEndpoints.clear()
        seenCache.clear()
        isActive = false
        Log.i(TAG, "Mesh stopped. All endpoints disconnected.")
    }

    /**
     * Broadcasts a JSON-encoded [sosJson] payload to ALL currently connected
     * endpoints except [excludeEndpointId].
     *
     * This is the core of the multi-hop relay: every receiving node calls
     * this with excludeEndpointId = senderEndpointId to propagate onward
     * without bouncing back to the sender.
     *
     * @param sosJson  JSON string of the SOSRecord to broadcast.
     * @param excludeEndpointId Endpoint that sent us this payload (to avoid looping).
     *   Pass null when originating a new SOS from this device.
     * @return Number of endpoints the payload was sent to.
     */
    fun broadcast(sosJson: String, excludeEndpointId: String? = null): Int {
        val targets = connectedEndpoints.keys.filter { it != excludeEndpointId }
        if (targets.isEmpty()) {
            Log.d(TAG, "broadcast() skipped — no connected peers (excluding sender).")
            return 0
        }

        val payload = Payload.fromBytes(sosJson.toByteArray(StandardCharsets.UTF_8))

        for (endpointId in targets) {
            connectionsClient.sendPayload(endpointId, payload)
                .addOnSuccessListener { Log.d(TAG, "Payload sent to $endpointId.") }
                .addOnFailureListener { e -> Log.e(TAG, "Failed to send to $endpointId: $e") }
        }

        Log.i(TAG, "Broadcast sent to ${targets.size} peer(s).")
        return targets.size
    }

    /**
     * Sends a payload to a single specific [endpointId].
     *
     * Used by the Store-and-Forward flush to deliver pending records only
     * to a newly connected peer, avoiding redundant re-sends.
     *
     * @param sosJson JSON string of the SOSRecord.
     * @param endpointId Target Nearby Connections endpoint.
     */
    fun sendToEndpoint(sosJson: String, endpointId: String) {
        if (!connectedEndpoints.containsKey(endpointId)) {
            Log.w(TAG, "sendToEndpoint() — endpoint $endpointId is not connected.")
            return
        }
        val payload = Payload.fromBytes(sosJson.toByteArray(StandardCharsets.UTF_8))
        connectionsClient.sendPayload(endpointId, payload)
            .addOnSuccessListener { Log.d(TAG, "Directed payload sent to $endpointId.") }
            .addOnFailureListener { e -> Log.e(TAG, "Failed directed send to $endpointId: $e") }
    }

    /** Returns a snapshot of connected endpoint IDs. */
    fun getConnectedEndpointIds(): List<String> = connectedEndpoints.keys.toList()

    // ── Private: Advertising ──────────────────────────────────────────────────

    private fun startAdvertising(deviceName: String) {
        val advertisingOptions = AdvertisingOptions.Builder()
            .setStrategy(Strategy.P2P_CLUSTER)
            .build()

        connectionsClient.startAdvertising(
            DEVICE_NAME_PREFIX + deviceName,
            serviceId,
            connectionLifecycleCallback,
            advertisingOptions
        )
            .addOnSuccessListener { Log.i(TAG, "Advertising started as '$deviceName'.") }
            .addOnFailureListener { e ->
                Log.e(TAG, "Advertising failed: $e")
                notifyFlutterError("advertising_failed", e.message ?: "Unknown error")
            }
    }

    // ── Private: Discovery ────────────────────────────────────────────────────

    private fun startDiscovery() {
        val discoveryOptions = DiscoveryOptions.Builder()
            .setStrategy(Strategy.P2P_CLUSTER)
            .build()

        connectionsClient.startDiscovery(
            serviceId,
            endpointDiscoveryCallback,
            discoveryOptions
        )
            .addOnSuccessListener { Log.i(TAG, "Discovery started.") }
            .addOnFailureListener { e ->
                Log.e(TAG, "Discovery failed: $e")
                notifyFlutterError("discovery_failed", e.message ?: "Unknown error")
            }
    }

    // ── Nearby Callbacks ──────────────────────────────────────────────────────

    /**
     * Endpoint discovery callback — called when a new peer is found or lost.
     *
     * On discovery, we immediately request a connection. This aggressive
     * auto-connect policy maximises mesh density in disaster scenarios where
     * manual pairing is impractical.
     */
    private val endpointDiscoveryCallback = object : EndpointDiscoveryCallback() {
        override fun onEndpointFound(endpointId: String, info: DiscoveredEndpointInfo) {
            Log.i(TAG, "Endpoint found: $endpointId (${info.endpointName})")

            // Auto-request connection. The lifecycle callback handles acceptance.
            connectionsClient.requestConnection(
                android.os.Build.MODEL, // Use device model as our local name
                endpointId,
                connectionLifecycleCallback
            )
                .addOnSuccessListener {
                    Log.d(TAG, "Connection request sent to $endpointId.")
                }
                .addOnFailureListener { e ->
                    Log.w(TAG, "Connection request to $endpointId failed: $e")
                }

            // Notify Flutter: new node discovered.
            notifyFlutterNodeEvent(endpointId, info.endpointName, "discovered")
        }

        override fun onEndpointLost(endpointId: String) {
            Log.i(TAG, "Endpoint lost: $endpointId")
            // Note: onDisconnectedFromEndpoint will fire if we were connected.
        }
    }

    /**
     * Connection lifecycle callback — handles the full connection handshake
     * and post-connection/disconnection events.
     *
     * We use auto-accept for all incoming connections. In a disaster app,
     * the security model prioritises availability over selective pairing.
     * Payload-level authentication is handled by the service ID matching.
     */
    private val connectionLifecycleCallback = object : ConnectionLifecycleCallback() {
        override fun onConnectionInitiated(endpointId: String, info: ConnectionInfo) {
            Log.i(TAG, "Connection initiated with $endpointId (${info.endpointName})")

            // Auto-accept ALL incoming connections. See rationale above.
            connectionsClient.acceptConnection(endpointId, payloadCallback)

            notifyFlutterNodeEvent(endpointId, info.endpointName, "connecting")
        }

        override fun onConnectionResult(endpointId: String, result: ConnectionResolution) {
            when (result.status.statusCode) {
                ConnectionsStatusCodes.STATUS_OK -> {
                    Log.i(TAG, "Connected to $endpointId.")
                    connectedEndpoints[endpointId] = endpointId
                    notifyFlutterNodeEvent(endpointId, connectedEndpoints[endpointId] ?: "", "connected")
                }
                ConnectionsStatusCodes.STATUS_CONNECTION_REJECTED -> {
                    Log.w(TAG, "Connection rejected by $endpointId.")
                    notifyFlutterNodeEvent(endpointId, "", "disconnected")
                }
                ConnectionsStatusCodes.STATUS_ERROR -> {
                    Log.e(TAG, "Connection error with $endpointId.")
                    connectedEndpoints.remove(endpointId)
                    notifyFlutterNodeEvent(endpointId, "", "disconnected")
                }
            }
        }

        override fun onDisconnected(endpointId: String) {
            Log.i(TAG, "Disconnected from $endpointId.")
            connectedEndpoints.remove(endpointId)
            notifyFlutterNodeEvent(endpointId, "", "disconnected")
        }
    }

    /**
     * Payload callback — called when a payload (SOS record JSON) is received
     * from a connected endpoint.
     *
     * This is where the multi-hop routing algorithm executes:
     * 1. Decode the JSON payload.
     * 2. Check SeenMessageCache — drop if already seen.
     * 3. Increment hopCount and validate it hasn't exceeded MAX_HOP_COUNT.
     * 4. Mark as seen.
     * 5. Forward to all other connected endpoints.
     * 6. Emit to Flutter via EventSink.
     */
    private val payloadCallback = object : PayloadCallback() {
        override fun onPayloadReceived(senderEndpointId: String, payload: Payload) {
            if (payload.type != Payload.Type.BYTES) {
                Log.w(TAG, "Received non-BYTES payload from $senderEndpointId — ignoring.")
                return
            }

            val bytes = payload.asBytes() ?: return
            val json  = String(bytes, StandardCharsets.UTF_8)

            Log.d(TAG, "Payload received from $senderEndpointId: $json")

            // Parse the JSON to extract the uuid and hopCount fields.
            val jsonObj: JSONObject
            try {
                jsonObj = JSONObject(json)
            } catch (e: Exception) {
                Log.e(TAG, "Malformed JSON payload from $senderEndpointId: $e")
                return
            }

            val uuid     = jsonObj.optString("uuid", "")
            var hopCount = jsonObj.optInt("hopCount", 0)

            if (uuid.isBlank()) {
                Log.w(TAG, "Payload missing uuid — dropping.")
                return
            }

            // ── DEDUPLICATION CHECK ───────────────────────────────────────────
            // This is the critical loop-prevention gate. If we've processed
            // this UUID recently (within TTL), discard it immediately.
            if (seenCache.isSeen(uuid)) {
                Log.d(TAG, "Duplicate message $uuid from $senderEndpointId — dropped.")
                return
            }

            // ── HOP COUNT VALIDATION ─────────────────────────────────────────
            // Increment the hop count and drop if it exceeds the system maximum.
            // This prevents a message from circulating indefinitely in large meshes.
            hopCount++
            if (hopCount > MAX_HOP_COUNT) {
                Log.w(TAG, "Message $uuid exceeded max hop count ($MAX_HOP_COUNT) — dropped.")
                return
            }

            // ── MARK AS SEEN ─────────────────────────────────────────────────
            // Mark BEFORE forwarding to handle the race condition where two
            // peers send us the same payload simultaneously.
            seenCache.markSeen(uuid)

            // ── UPDATE HOP COUNT IN JSON ─────────────────────────────────────
            val updatedJson = try {
                jsonObj.put("hopCount", hopCount).toString()
            } catch (e: Exception) {
                Log.e(TAG, "Failed to update hopCount in JSON: $e")
                json // Fall back to original if update fails
            }

            // ── MULTI-HOP FORWARD ────────────────────────────────────────────
            // Forward to all connected peers EXCEPT the one that sent it to us.
            // This is the "flooding with deduplication" routing algorithm.
            serviceScope.launch {
                val forwardCount = broadcast(updatedJson, excludeEndpointId = senderEndpointId)
                Log.i(TAG, "Message $uuid forwarded to $forwardCount peer(s).")
            }

            // ── PUSH TO FLUTTER ──────────────────────────────────────────────
            // Send to Flutter on the main thread — EventSink is not thread-safe.
            serviceScope.launch(Dispatchers.Main) {
                eventSink?.success(updatedJson)
                    ?: Log.w(TAG, "EventSink is null — Flutter listener not active.")
            }
        }

        override fun onPayloadTransferUpdate(endpointId: String, update: PayloadTransferUpdate) {
            // For BYTES payloads, transfer is atomic — no partial updates to handle.
        }
    }

    // ── Private: Flutter Communication ────────────────────────────────────────

    /**
     * Emits a node event JSON string to Flutter via the EventSink.
     *
     * Node events have a `type` field prefixed with "node:" to distinguish them
     * from SOS record payloads on the Dart side.
     *
     * @param endpointId Nearby Connections endpoint ID.
     * @param endpointName Human-readable device name.
     * @param status One of: "discovered", "connecting", "connected", "disconnected".
     */
    private fun notifyFlutterNodeEvent(
        endpointId: String,
        endpointName: String,
        status: String
    ) {
        serviceScope.launch(Dispatchers.Main) {
            val event = JSONObject().apply {
                put("type", "node_event")
                put("endpointId", endpointId)
                put("endpointName", endpointName)
                put("status", status)
            }.toString()
            eventSink?.success(event)
        }
    }

    /**
     * Emits an error event to Flutter via the EventSink.
     *
     * @param code Machine-readable error code.
     * @param message Human-readable description.
     */
    private fun notifyFlutterError(code: String, message: String) {
        serviceScope.launch(Dispatchers.Main) {
            eventSink?.error(code, message, null)
        }
    }

    // ── Cleanup ───────────────────────────────────────────────────────────────

    /**
     * Cancels all coroutines. Called when the host Activity is destroyed.
     * Does NOT stop the mesh — that must be done explicitly via [stopMesh].
     */
    fun destroy() {
        serviceScope.cancel()
        Log.d(TAG, "MeshService coroutine scope cancelled.")
    }
}
