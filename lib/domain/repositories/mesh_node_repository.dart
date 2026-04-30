// ============================================================================
//  Repository Interface: MeshNodeRepository
//  Layer: Domain
//
//  Defines persistence operations for [MeshNode] entities — caching
//  discovered peers across sessions so the Diagnostics screen can show
//  historical topology even after the mesh restarts.
// ============================================================================

import '../entities/mesh_node.dart';

/// Abstract repository for persisting and querying [MeshNode] peer data.
abstract class MeshNodeRepository {
  /// Upserts (insert or replace) a [node] by its [MeshNode.endpointId].
  Future<void> saveNode(MeshNode node);

  /// Updates the status of an existing node identified by [endpointId].
  ///
  /// Throws [NodeNotFoundException] if the node does not exist.
  Future<void> updateNodeStatus(String endpointId, NodeStatus status);

  /// Returns all nodes that have been seen in any session.
  Future<List<MeshNode>> getAllNodes();

  /// Returns only currently connected nodes.
  Future<List<MeshNode>> getConnectedNodes();

  /// Reactive stream — emits the full node list whenever any node changes.
  Stream<List<MeshNode>> watchAllNodes();

  /// Marks all nodes as [NodeStatus.disconnected].
  ///
  /// Called on mesh startup to clear stale "connected" states from the
  /// previous session that were never properly cleaned up (e.g. crash).
  Future<void> resetAllToDisconnected();
}

/// Thrown when a node cannot be found by its endpoint ID.
class NodeNotFoundException implements Exception {
  final String endpointId;
  const NodeNotFoundException(this.endpointId);

  @override
  String toString() => 'NodeNotFoundException: no node with endpointId=$endpointId';
}
