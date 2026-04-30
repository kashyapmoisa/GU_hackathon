// ============================================================================
//  Repository Interface: MeshRepository
//  Layer: Domain
//
//  Defines the contract for all mesh network operations — advertising,
//  discovery, connection management, and payload dispatch. The concrete
//  implementation (NearbyMeshRepository) bridges to the Kotlin side via
//  MethodChannel/EventChannel defined in lib/data/mesh_channel.dart.
// ============================================================================

import '../entities/mesh_node.dart';
import '../entities/sos_record.dart';

/// Abstract repository for all Nearby Connections mesh network operations.
///
/// Implementations live in `lib/data/repositories/nearby_mesh_repository.dart`.
abstract class MeshRepository {
  // ── Lifecycle ────────────────────────────────────────────────────────────

  /// Starts advertising this device on the mesh so peers can discover it.
  ///
  /// [deviceName]: Human-readable name broadcast to peers (shown in
  /// diagnostics). Defaults to the Android device model name.
  ///
  /// Throws [MeshException] if Nearby API initialisation fails (e.g.,
  /// Bluetooth disabled, missing permissions).
  Future<void> startAdvertising({String? deviceName});

  /// Starts discovering nearby peers and connects to them automatically.
  ///
  /// Uses [Strategy.P2P_CLUSTER] so this device simultaneously acts as
  /// both a host and a client — the cornerstone of multi-hop mesh routing.
  Future<void> startDiscovery();

  /// Stops both advertising and discovery, and gracefully disconnects from
  /// all endpoints. Called when the app is about to be killed by the OS.
  Future<void> stopMesh();

  // ── Sending ──────────────────────────────────────────────────────────────

  /// Broadcasts a [record] to all currently connected endpoints.
  ///
  /// The Kotlin layer handles multi-hop forwarding: each receiving node that
  /// has not seen the [record.uuid] before will re-broadcast it to its own
  /// connected peers.
  ///
  /// Returns the number of peers the payload was sent to.
  Future<int> broadcastSosRecord(SOSRecord record);

  /// Sends a [record] to a specific [endpointId] only.
  ///
  /// Used by the Store-and-Forward worker to re-send pending records to a
  /// newly connected peer without flooding the entire mesh.
  Future<void> sendSosToEndpoint(SOSRecord record, String endpointId);

  // ── Reactive Streams ──────────────────────────────────────────────────────

  /// Emits [MeshNode] events as peers are discovered, connect, or disconnect.
  ///
  /// The Riverpod `meshNodesProvider` listens to this stream to keep the
  /// live peer list up to date.
  Stream<MeshNode> get nodeEvents;

  /// Emits [SOSRecord] objects as they arrive from remote peers via the mesh.
  ///
  /// The Riverpod `incomingSosProvider` merges this stream with the local
  /// Isar watch stream to present a unified alert feed.
  Stream<SOSRecord> get incomingSosRecords;

  // ── Query ─────────────────────────────────────────────────────────────────

  /// Returns a snapshot of all currently connected [MeshNode]s.
  List<MeshNode> getConnectedNodes();

  /// Returns `true` if the mesh is active (advertising + discovering).
  bool get isActive;
}

// ---------------------------------------------------------------------------
//  Exceptions
// ---------------------------------------------------------------------------

/// Base exception for all mesh network failures.
class MeshException implements Exception {
  /// Description of the failure.
  final String message;

  /// Underlying platform error (from Kotlin MethodChannel), if any.
  final Object? cause;

  const MeshException(this.message, [this.cause]);

  @override
  String toString() =>
      'MeshException: $message${cause != null ? ' (caused by: $cause)' : ''}';
}
