// ============================================================================
//  Riverpod Providers: Mesh Network Providers
//  Layer: Presentation / Data bridge
//
//  Declares providers for the mesh network layer. The MeshRepository is
//  provided as an override in ProviderScope (main.dart) so the Nearby
//  Connections implementation is cleanly swapped for a mock in tests.
// ============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/mesh_node.dart';
import '../../domain/entities/sos_record.dart';
import '../../domain/repositories/mesh_repository.dart';

// ── Mesh Repository Provider ──────────────────────────────────────────────────

/// The mesh repository provider.
///
/// The actual [NearbyMeshRepository] instance is injected via a
/// [ProviderScope] override in `main.dart`. This placeholder throws if
/// someone forgets to supply the override — a deliberate fail-fast design.
///
/// This is also aliased as [meshRepositoryPlaceholderProvider] in
/// core_providers.dart to satisfy the use-case wiring without a circular import.
final meshRepositoryProvider = Provider<MeshRepository>((ref) {
  throw UnimplementedError(
    'meshRepositoryProvider must be overridden in ProviderScope. '
    'See main.dart for the NearbyMeshRepository injection.',
  );
});

// ── Connected Nodes Provider ──────────────────────────────────────────────────

/// Streams [MeshNode] events (discovered / connected / disconnected).
///
/// The Network Diagnostics screen uses this to render a live peer list.
final meshNodeEventsProvider = StreamProvider<MeshNode>((ref) {
  return ref.watch(meshRepositoryProvider).nodeEvents;
});

/// Provides a live list of currently connected [MeshNode]s (snapshot).
///
/// Auto-updates whenever [meshNodeEventsProvider] fires. Uses a
/// [StateNotifierProvider] to maintain the accumulated node map.
final connectedNodesProvider =
    StateNotifierProvider<ConnectedNodesNotifier, Map<String, MeshNode>>((ref) {
  return ConnectedNodesNotifier(ref);
});

/// Manages the live map of connected [MeshNode]s, keyed by [endpointId].
class ConnectedNodesNotifier extends StateNotifier<Map<String, MeshNode>> {
  ConnectedNodesNotifier(Ref ref) : super({}) {
    // Listen to node events and update the map.
    ref.listen<AsyncValue<MeshNode>>(meshNodeEventsProvider, (_, event) {
      event.whenData((node) => _handleNodeEvent(node));
    });
  }

  void _handleNodeEvent(MeshNode node) {
    final updated = Map<String, MeshNode>.from(state);

    if (node.status == NodeStatus.disconnected) {
      // Keep disconnected nodes in the map but mark them —
      // useful for the Diagnostics screen to show "last seen" time.
      updated[node.endpointId] = node;
    } else {
      updated[node.endpointId] = node;
    }

    state = updated;
  }
}

// ── Incoming SOS Stream Provider ──────────────────────────────────────────────

/// Streams [SOSRecord]s as they arrive from remote mesh peers.
///
/// The presentation layer listens here to trigger alerts and update the map
/// in real time when a distress signal is received from a neighbour device.
final incomingSosStreamProvider = StreamProvider<SOSRecord>((ref) {
  return ref.watch(meshRepositoryProvider).incomingSosRecords;
});

// ── Mesh Status Provider ──────────────────────────────────────────────────────

/// Provides the current count of connected peers (int).
///
/// Used by the status bar to display "🔗 3 peers connected".
final peerCountProvider = Provider<int>((ref) {
  final nodes = ref.watch(connectedNodesProvider);
  return nodes.values
      .where((n) => n.status == NodeStatus.connected)
      .length;
});
