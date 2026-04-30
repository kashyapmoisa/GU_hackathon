// ============================================================================
//  Repository Interface: SosRepository
//  Layer: Domain
//
//  Defines the contract between the Domain use-cases and the Data layer for
//  all SOS record operations. The Data layer provides a concrete Isar-backed
//  implementation (IsarSosRepository).
//
//  DESIGN RATIONALE: By programming to this interface, use-cases are
//  completely decoupled from Isar. Unit tests can inject a mock or in-memory
//  implementation without starting an actual database.
// ============================================================================

import '../entities/sos_record.dart';

/// Abstract repository defining all persistence and query operations for
/// [SOSRecord] entities.
///
/// Implementations live in `lib/data/repositories/isar_sos_repository.dart`.
abstract class SosRepository {
  // ── Write Operations ────────────────────────────────────────────────────

  /// Persists a new [record] to local storage.
  ///
  /// Returns the auto-generated integer primary key assigned by the database.
  /// Throws [SosRepositoryException] on failure.
  Future<int> saveRecord(SOSRecord record);

  /// Updates an existing record identified by [uuid].
  ///
  /// Typically used to transition [SOSStatus.pending] → [SOSStatus.synced]
  /// after a successful mesh relay, or → [SOSStatus.resolved] by a rescuer.
  ///
  /// Throws [RecordNotFoundException] if no record with [uuid] exists.
  Future<void> updateRecord(SOSRecord record);

  /// Hard-deletes a record by its [uuid]. Only used in testing/admin flows.
  Future<void> deleteRecord(String uuid);

  // ── Read Operations ─────────────────────────────────────────────────────

  /// Returns all stored [SOSRecord]s sorted by [SOSRecord.timestamp] descending.
  Future<List<SOSRecord>> getAllRecords();

  /// Returns only records whose [SOSRecord.status] is [SOSStatus.pending].
  ///
  /// This is called by the Store-and-Forward background worker to get the
  /// queue of records that still need to be forwarded over the mesh.
  Future<List<SOSRecord>> getPendingRecords();

  /// Looks up a single record by its mesh [uuid].
  ///
  /// Returns `null` if no record with the given UUID exists locally.
  Future<SOSRecord?> getRecordByUuid(String uuid);

  // ── Reactive Stream ──────────────────────────────────────────────────────

  /// Emits the complete list of [SOSRecord]s whenever any record is
  /// inserted, updated, or deleted.
  ///
  /// Used by the Riverpod provider to reactively rebuild the UI without
  /// polling.
  Stream<List<SOSRecord>> watchAllRecords();

  /// Emits the count of pending records. Primarily used by the status bar
  /// widget to show the outbox queue depth.
  Stream<int> watchPendingCount();
}

// ---------------------------------------------------------------------------
//  Exceptions
// ---------------------------------------------------------------------------

/// Base exception for all [SosRepository] errors.
class SosRepositoryException implements Exception {
  /// Human-readable description of the failure.
  final String message;

  /// The underlying error (database error, serialisation failure, etc.).
  final Object? cause;

  const SosRepositoryException(this.message, [this.cause]);

  @override
  String toString() =>
      'SosRepositoryException: $message${cause != null ? ' (caused by: $cause)' : ''}';
}

/// Thrown when a record cannot be found by its UUID.
class RecordNotFoundException extends SosRepositoryException {
  /// The UUID that was not found.
  final String uuid;

  const RecordNotFoundException(this.uuid)
      : super('No SOSRecord found with UUID: $uuid');
}
