// ============================================================================
//  Domain Entity: MeshNode
//  Layer: Domain
//
//  Represents a single peer device discovered via Nearby Connections.
//  Each node tracks connectivity state and the last-seen timestamp so the
//  Network Diagnostics screen can display an accurate live topology.
// ============================================================================

import 'package:freezed_annotation/freezed_annotation.dart';

part 'mesh_node.freezed.dart';
part 'mesh_node.g.dart';

// ---------------------------------------------------------------------------
//  Enum: NodeStatus
// ---------------------------------------------------------------------------

/// Connectivity status of a remote [MeshNode].
enum NodeStatus {
  /// Device has been discovered but no connection established yet.
  discovered,

  /// Connection is being negotiated (Nearby Connections handshake in progress).
  connecting,

  /// Fully connected — payloads can be sent and received.
  connected,

  /// Connection was established but has since been lost.
  disconnected,
}

// ---------------------------------------------------------------------------
//  Entity: MeshNode
// ---------------------------------------------------------------------------

/// Immutable representation of a remote peer in the Aegis Mesh network.
///
/// A [MeshNode] is created when Nearby Connections fires an `onEndpointFound`
/// callback. Its [status] transitions through [NodeStatus] values as the
/// connection lifecycle progresses.
///
/// Displayed on the **Network Diagnostics** screen to give rescue coordinators
/// a live view of the local mesh topology.
@freezed
class MeshNode with _$MeshNode {
  /// Primary constructor.
  const factory MeshNode({
    /// Nearby Connections endpoint ID (opaque string assigned by the API).
    required String endpointId,

    /// Human-readable device name broadcast by Nearby Connections advertising.
    required String endpointName,

    /// Current connectivity state.
    @Default(NodeStatus.discovered) NodeStatus status,

    /// UTC timestamp of the last received payload from this node.
    /// Null if no payload has been received yet.
    DateTime? lastSeenAt,

    /// Estimated signal quality (0.0–1.0). Populated from Nearby Connections
    /// quality callbacks where available; otherwise defaults to 1.0.
    @Default(1.0) double signalQuality,

    /// Number of SOS records relayed through this node in the current session.
    @Default(0) int relayedMessageCount,
  }) = _MeshNode;

  /// Deserialise from JSON.
  factory MeshNode.fromJson(Map<String, dynamic> json) =>
      _$MeshNodeFromJson(json);
}
