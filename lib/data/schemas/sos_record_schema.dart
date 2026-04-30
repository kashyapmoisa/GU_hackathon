// ============================================================================
//  Isar Schema: SosRecordSchema
//  Layer: Data
//
//  This file defines the Isar @collection annotated class that maps the
//  domain entity [SOSRecord] to the embedded NoSQL database.
//
//  IMPORTANT: This is NOT the domain entity. It is the database model.
//  The repository (IsarSosRepository) converts between these two types.
//
//  After any change to this file, regenerate with:
//    dart run build_runner build --delete-conflicting-outputs
// ============================================================================

import 'package:isar/isar.dart';

// Isar code-gen will produce this file.
part 'sos_record_schema.g.dart';

// ---------------------------------------------------------------------------
//  Enum adapter for SOSStatusIsar
//  Isar requires enums to be represented as their index (int) in native code.
// ---------------------------------------------------------------------------

/// Isar-compatible mirror of the domain [SOSStatus] enum.
/// Stored as an integer index in the database.
enum SOSStatusIsar {
  pending,  // 0
  synced,   // 1
  resolved, // 2
}

// ---------------------------------------------------------------------------
//  Isar Collection: SosRecordSchema
// ---------------------------------------------------------------------------

/// Isar database schema for persisting [SOSRecord] entities.
///
/// Uses `@Index` on [uuid] for O(1) deduplication lookups (critical for
/// the SeenMessageCache and IngestIncomingSosUseCase).
///
/// Uses a composite index on [status] + [timestamp] so the
/// "get all pending records ordered by time" query is extremely fast even
/// with thousands of stored records (disaster scenario with many devices).
@collection
@Name('SosRecord') // Explicit DB collection name for clarity
class SosRecordSchema {
  // ── Primary Key ───────────────────────────────────────────────────────────

  /// Isar auto-increment integer primary key.
  ///
  /// NOTE: This is the DB row ID. The [uuid] field is the mesh-wide
  /// identifier used for deduplication. Keeping them separate allows Isar
  /// to use its extremely fast auto-increment id while still supporting
  /// UUID-based lookups.
  Id id = Isar.autoIncrement;

  // ── Indexed Fields ────────────────────────────────────────────────────────

  /// RFC 4122 UUID — unique across the entire mesh network.
  /// Indexed for fast deduplication checks.
  @Index(unique: true, replace: false)
  late String uuid;

  // ── Composite Index ───────────────────────────────────────────────────────

  /// Lifecycle status stored as an integer enum index.
  ///
  /// Combined with [timestamp] as a composite index to support the
  /// "pending records ordered by time" query in O(log n).
  @Index(composite: [CompositeIndex('timestamp')])
  @enumerated
  late SOSStatusIsar status;

  // ── Data Fields ───────────────────────────────────────────────────────────

  /// WGS-84 latitude in decimal degrees.
  late double latitude;

  /// WGS-84 longitude in decimal degrees.
  late double longitude;

  /// UTC timestamp of original SOS creation.
  late DateTime timestamp;

  /// Number of mesh relay hops traversed by this record.
  late int hopCount;

  /// Nearby Connections endpoint ID of the original sender.
  late String senderDeviceId;

  /// Optional distress message text.
  late String message;
}
