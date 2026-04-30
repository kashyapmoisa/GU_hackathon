// ============================================================================
//  Use Case: FlushPendingSosUseCase
//  Layer: Domain
//
//  Called by the background service whenever a new peer connects. Retrieves
//  all locally stored SOS records with status=pending and re-sends them to
//  the newly connected peer (or all peers if endpointId is null).
//
//  This implements the "Store-and-Forward" pattern which is critical for
//  disaster scenarios where mesh connectivity is intermittent.
// ============================================================================

import '../entities/sos_record.dart';
import '../repositories/sos_repository.dart';
import '../repositories/mesh_repository.dart';

/// Flushes the local SOS outbox to the mesh network.
///
/// This use-case is the heart of the Store-and-Forward system.
/// It is triggered by the background service whenever:
///   - A new peer endpoint connects.
///   - The background flush timer fires (every 30 seconds while connected).
class FlushPendingSosUseCase {
  final SosRepository _sosRepository;
  final MeshRepository _meshRepository;

  /// Constructor.
  const FlushPendingSosUseCase({
    required SosRepository sosRepository,
    required MeshRepository meshRepository,
  })  : _sosRepository = sosRepository,
        _meshRepository = meshRepository;

  /// Executes the flush.
  ///
  /// [targetEndpointId]: If provided, only sends to this specific endpoint.
  ///   Used when a new peer connects to avoid re-flooding already-synced peers.
  ///   If null, broadcasts to all connected peers.
  ///
  /// Returns the number of records successfully forwarded.
  Future<int> call({String? targetEndpointId}) async {
    final pending = await _sosRepository.getPendingRecords();
    if (pending.isEmpty) return 0;

    int successCount = 0;

    for (final record in pending) {
      try {
        int peersReached;

        if (targetEndpointId != null) {
          // Send only to the newly connected peer.
          await _meshRepository.sendSosToEndpoint(record, targetEndpointId);
          peersReached = 1;
        } else {
          peersReached = await _meshRepository.broadcastSosRecord(record);
        }

        if (peersReached > 0) {
          // Update status to synced in the database.
          await _sosRepository.updateRecord(
            record.copyWith(status: SOSStatus.synced),
          );
          successCount++;
        }
      } catch (_) {
        // Continue with remaining records even if one fails.
        // The record stays pending and will be retried on the next flush.
      }
    }

    return successCount;
  }
}
