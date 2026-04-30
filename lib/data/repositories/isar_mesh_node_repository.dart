// ============================================================================
//  Data Repository: IsarMeshNodeRepository
//  Layer: Data
// ============================================================================

import 'package:isar/isar.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/mesh_node.dart';
import '../../domain/repositories/mesh_node_repository.dart';
import '../schemas/mesh_node_schema.dart';
import '../services/isar_database_service.dart';

/// Isar-backed implementation of [MeshNodeRepository].
class IsarMeshNodeRepository implements MeshNodeRepository {
  final Logger _log = Logger();

  IsarCollection<MeshNodeSchema> get _col =>
      IsarDatabaseService.instance.meshNodeSchemas;

  @override
  Future<void> saveNode(MeshNode node) async {
    _log.d('IsarMeshNodeRepository: saveNode ${node.endpointId}');
    final schema = node.toSchema();
    await IsarDatabaseService.instance.writeTxn(() => _col.put(schema));
  }

  @override
  Future<void> updateNodeStatus(String endpointId, NodeStatus status) async {
    final existing = await _col.where().endpointIdEqualTo(endpointId).findFirst();
    if (existing == null) throw NodeNotFoundException(endpointId);
    existing.status = _mapStatus(status);
    if (status == NodeStatus.connected || status == NodeStatus.discovered) {
      existing.lastSeenAt = DateTime.now().toUtc();
    }
    await IsarDatabaseService.instance.writeTxn(() => _col.put(existing));
  }

  @override
  Future<List<MeshNode>> getAllNodes() async {
    final schemas = await _col.where().findAll();
    return schemas.map((s) => s.toDomain()).toList();
  }

  @override
  Future<List<MeshNode>> getConnectedNodes() async {
    final schemas = await _col
        .where()
        .filter()
        .statusEqualTo(NodeStatusIsar.connected)
        .findAll();
    return schemas.map((s) => s.toDomain()).toList();
  }

  @override
  Stream<List<MeshNode>> watchAllNodes() {
    return _col.where().watch(fireImmediately: true)
        .map((s) => s.map((n) => n.toDomain()).toList());
  }

  @override
  Future<void> resetAllToDisconnected() async {
    final all = await _col.where().findAll();
    for (final node in all) {
      node.status = NodeStatusIsar.disconnected;
    }
    await IsarDatabaseService.instance.writeTxn(() => _col.putAll(all));
    _log.i('IsarMeshNodeRepository: reset ${all.length} nodes to disconnected.');
  }

  NodeStatusIsar _mapStatus(NodeStatus s) {
    switch (s) {
      case NodeStatus.discovered:   return NodeStatusIsar.discovered;
      case NodeStatus.connecting:   return NodeStatusIsar.connecting;
      case NodeStatus.connected:    return NodeStatusIsar.connected;
      case NodeStatus.disconnected: return NodeStatusIsar.disconnected;
    }
  }
}

// ── Mapping extensions ────────────────────────────────────────────────────────

extension _MeshNodeToSchema on MeshNode {
  MeshNodeSchema toSchema() => MeshNodeSchema()
    ..endpointId = endpointId
    ..endpointName = endpointName
    ..status = _statusToIsar(status)
    ..lastSeenAt = lastSeenAt
    ..signalQuality = signalQuality
    ..relayedMessageCount = relayedMessageCount;

  NodeStatusIsar _statusToIsar(NodeStatus s) {
    switch (s) {
      case NodeStatus.discovered:   return NodeStatusIsar.discovered;
      case NodeStatus.connecting:   return NodeStatusIsar.connecting;
      case NodeStatus.connected:    return NodeStatusIsar.connected;
      case NodeStatus.disconnected: return NodeStatusIsar.disconnected;
    }
  }
}

extension _MeshNodeSchemaToNode on MeshNodeSchema {
  MeshNode toDomain() => MeshNode(
    endpointId:          endpointId,
    endpointName:        endpointName,
    status:              _statusToDomain(status),
    lastSeenAt:          lastSeenAt,
    signalQuality:       signalQuality,
    relayedMessageCount: relayedMessageCount,
  );

  NodeStatus _statusToDomain(NodeStatusIsar s) {
    switch (s) {
      case NodeStatusIsar.discovered:   return NodeStatus.discovered;
      case NodeStatusIsar.connecting:   return NodeStatus.connecting;
      case NodeStatusIsar.connected:    return NodeStatus.connected;
      case NodeStatusIsar.disconnected: return NodeStatus.disconnected;
    }
  }
}
