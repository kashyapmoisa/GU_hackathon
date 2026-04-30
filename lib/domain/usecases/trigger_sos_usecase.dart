// ============================================================================
//  Use Case: TriggerSosUseCase
//  Layer: Domain
//
//  Encapsulates the complete business logic triggered when a user presses the
//  SOS button. This is intentionally kept thin — it orchestrates the
//  repository calls rather than implementing persistence itself.
// ============================================================================

import 'package:uuid/uuid.dart';

import '../entities/sos_record.dart';
import '../repositories/sos_repository.dart';
import '../repositories/mesh_repository.dart';

/// Orchestrates the SOS trigger flow:
/// 1. Creates an immutable [SOSRecord] with a new UUID and current position.
/// 2. Persists it locally with [SOSStatus.pending].
/// 3. Attempts an immediate broadcast over the mesh network.
/// 4. If the broadcast succeeds, updates the record status to [SOSStatus.synced].
///
/// If the mesh is unavailable (no peers), the record stays [SOSStatus.pending]
/// and will be relayed by the background Store-and-Forward worker.
class TriggerSosUseCase {
  final SosRepository _sosRepository;
  final MeshRepository _meshRepository;
  final Uuid _uuid;

  /// Constructor.
  ///
  /// [sosRepository]: Persistence layer for [SOSRecord] entities.
  /// [meshRepository]: Mesh broadcast layer.
  /// [uuid]: UUID generator (injected for testability).
  TriggerSosUseCase({
    required SosRepository sosRepository,
    required MeshRepository meshRepository,
    Uuid? uuid,
  })  : _sosRepository = sosRepository,
        _meshRepository = meshRepository,
        _uuid = uuid ?? const Uuid();

  /// Executes the SOS trigger flow.
  ///
  /// [latitude]: Current device latitude.
  /// [longitude]: Current device longitude.
  /// [message]: Optional distress message from the user.
  ///
  /// Returns the newly created [SOSRecord].
  Future<SOSRecord> call({
    required double latitude,
    required double longitude,
    String message = '',
  }) async {
    // Build the record with a fresh UUID and current timestamp.
    var record = SOSRecord(
      uuid: _uuid.v4(),
      latitude: latitude,
      longitude: longitude,
      timestamp: DateTime.now().toUtc(),
      message: message,
      status: SOSStatus.pending,
    );

    // Persist locally first — safety net if mesh broadcast fails.
    await _sosRepository.saveRecord(record);

    // Attempt immediate mesh broadcast.
    final peerCount = await _meshRepository.broadcastSosRecord(record);

    // If at least one peer received it, mark as synced.
    if (peerCount > 0) {
      record = record.copyWith(status: SOSStatus.synced);
      await _sosRepository.updateRecord(record);
    }

    return record;
  }
}
