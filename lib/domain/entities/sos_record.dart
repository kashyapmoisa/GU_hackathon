// ============================================================================
//  Domain Entity: SOSRecord
//  Layer: Domain (pure Dart — no framework or DB dependencies)
//
//  Represents a single distress signal emitted by a user. This entity is the
//  central data object of the entire Aegis Mesh system. It is propagated
//  across the mesh network hop-by-hop until all reachable devices have a copy.
//
//  DESIGN NOTE: This is intentionally framework-agnostic. The Isar schema
//  (data layer) wraps this entity but the domain stays pure so that use-cases
//  and business logic can be tested without any Flutter or DB setup.
// ============================================================================

import 'package:freezed_annotation/freezed_annotation.dart';

part 'sos_record.freezed.dart';
part 'sos_record.g.dart';

// ---------------------------------------------------------------------------
//  Enum: SOSStatus
//  Tracks the lifecycle of an SOS record through the mesh.
// ---------------------------------------------------------------------------

/// The lifecycle state of a [SOSRecord] within the Aegis Mesh system.
enum SOSStatus {
  /// Record has been created locally but has not yet been forwarded to any peer.
  pending,

  /// Record has been successfully forwarded to at least one mesh peer.
  synced,

  /// Record has been acted upon by rescue personnel and is no longer urgent.
  resolved,
}

// ---------------------------------------------------------------------------
//  Entity: SOSRecord
// ---------------------------------------------------------------------------

/// Immutable value object representing a single SOS distress signal.
///
/// A [SOSRecord] is created the instant a user triggers the SOS button.
/// It is then stored locally in Isar and simultaneously propagated through
/// the mesh network. Each hop increments [hopCount].
///
/// Fields:
/// - [uuid]: RFC 4122 UUID used as a globally-unique mesh message ID.
///   This is the key used in the [SeenMessageCache] to prevent loops.
/// - [latitude], [longitude]: WGS-84 coordinates of the distressed user.
/// - [timestamp]: UTC time of SOS creation.
/// - [hopCount]: Number of mesh hops this record has traversed. Capped at
///   a system-wide maximum (see `MeshConstants.maxHopCount`) to prevent
///   unbounded propagation in very large networks.
/// - [status]: Current lifecycle state of this record.
/// - [senderDeviceId]: The Nearby Connections `endpointId` of the original
///   sender. Used to avoid forwarding back to the originator.
/// - [message]: Optional human-readable distress message.
@freezed
class SOSRecord with _$SOSRecord {
  /// Primary constructor.
  const factory SOSRecord({
    /// RFC 4122 UUID — the authoritative mesh-wide identifier.
    required String uuid,

    /// WGS-84 latitude in decimal degrees.
    required double latitude,

    /// WGS-84 longitude in decimal degrees.
    required double longitude,

    /// UTC timestamp when the SOS was originally created.
    required DateTime timestamp,

    /// Number of mesh relay hops. Incremented by each forwarding node.
    @Default(0) int hopCount,

    /// Lifecycle status within the Aegis Mesh system.
    @Default(SOSStatus.pending) SOSStatus status,

    /// Nearby Connections endpoint ID of the device that created this record.
    /// Empty string for self-generated records.
    @Default('') String senderDeviceId,

    /// Optional freeform distress message (max 500 chars enforced in UI).
    @Default('') String message,
  }) = _SOSRecord;

  /// Deserialise from JSON (used when decoding mesh payloads).
  factory SOSRecord.fromJson(Map<String, dynamic> json) =>
      _$SOSRecordFromJson(json);
}
