// ============================================================================
//  Riverpod Providers: MeshNode Providers (Phase 3 extension of mesh_providers)
//  Layer: Presentation
// ============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/isar_mesh_node_repository.dart';
import '../../data/services/background_mesh_service.dart';
import '../../domain/entities/mesh_node.dart';
import '../../domain/repositories/mesh_node_repository.dart';
import 'mesh_providers.dart';

// ── MeshNode Repository ───────────────────────────────────────────────────────

/// Provides the [MeshNodeRepository] implementation.
final meshNodeRepositoryProvider = Provider<MeshNodeRepository>(
  (_) => IsarMeshNodeRepository(),
);

// ── Persisted Nodes Stream ────────────────────────────────────────────────────

/// Streams ALL [MeshNode]s from the Isar cache (including disconnected).
///
/// Used by the Network Diagnostics screen to show historical topology.
final allPersistedNodesProvider = StreamProvider<List<MeshNode>>((ref) {
  return ref.watch(meshNodeRepositoryProvider).watchAllNodes();
});

// ── Peer Count Provider ───────────────────────────────────────────────────────

/// Provides a real-time connected peer count, derived from [connectedNodesProvider].
///
/// Triggers BackgroundMeshService flush whenever a NEW peer connects.
final peerConnectionWatcherProvider = Provider<void>((ref) {
  ref.listen<Map<String, MeshNode>>(connectedNodesProvider, (previous, current) {
    // Find newly connected endpoints (present in current but not previous).
    final previousIds = previous?.keys.toSet() ?? {};
    for (final entry in current.entries) {
      if (entry.value.status == NodeStatus.connected &&
          !previousIds.contains(entry.key)) {
        // New peer connected — trigger immediate Store-and-Forward flush.
        BackgroundMeshService.notifyPeerConnected(entry.key);
      }
    }
  });
});
