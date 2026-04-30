// ============================================================================
//  Isar Schema: MeshNodeSchema
//  Layer: Data
// ============================================================================

import 'package:isar/isar.dart';

part 'mesh_node_schema.g.dart';

/// Isar-compatible mirror of domain [NodeStatus].
enum NodeStatusIsar { discovered, connecting, connected, disconnected }

/// Isar database schema for caching known mesh peer nodes across sessions.
///
/// Persisting node data allows the Network Diagnostics screen to show the
/// last-known mesh topology even after the app is restarted.
@collection
@Name('MeshNode')
class MeshNodeSchema {
  /// Isar auto-increment primary key.
  Id id = Isar.autoIncrement;

  /// Nearby Connections endpoint ID — unique per session.
  @Index(unique: true, replace: true)
  late String endpointId;

  /// Human-readable device name.
  late String endpointName;

  /// Current connection state.
  @enumerated
  late NodeStatusIsar status;

  /// UTC timestamp of last received payload.
  DateTime? lastSeenAt;

  /// Estimated signal quality (0.0–1.0).
  late double signalQuality;

  /// Total relayed messages through this node.
  late int relayedMessageCount;
}
