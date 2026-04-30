// ============================================================================
//  Use Case: IngestIncomingSosUseCase
//  Layer: Domain
//
//  Handles an incoming SOSRecord received from the mesh network (via the
//  Kotlin EventChannel). Checks for duplicates, saves new records locally,
//  and triggers the background relay if needed.
// ============================================================================

import '../entities/sos_record.dart';
import '../repositories/sos_repository.dart';

/// Processes a [SOSRecord] received from a remote mesh peer.
///
/// Business rules:
/// 1. If a record with the same [SOSRecord.uuid] already exists locally,
///    it is silently discarded (idempotency — prevents DB duplicates).
/// 2. If the record is new, save it locally with [SOSStatus.synced]
///    (it came from the mesh, so it's already "synced" from our perspective).
/// 3. The multi-hop forwarding is handled entirely on the Kotlin side
///    (MeshService.kt) — this use-case only handles the Dart/DB side.
class IngestIncomingSosUseCase {
  final SosRepository _sosRepository;

  const IngestIncomingSosUseCase({required SosRepository sosRepository})
      : _sosRepository = sosRepository;

  /// Processes and potentially persists an incoming [record].
  ///
  /// Returns `true` if the record was new and saved, `false` if it was a
  /// duplicate and was discarded.
  Future<bool> call(SOSRecord record) async {
    // Check for existing record with same UUID.
    final existing = await _sosRepository.getRecordByUuid(record.uuid);
    if (existing != null) {
      // Duplicate — silently discard.
      return false;
    }

    // New record — save with synced status (we received it from the mesh).
    final toSave = record.copyWith(status: SOSStatus.synced);
    await _sosRepository.saveRecord(toSave);
    return true;
  }
}
