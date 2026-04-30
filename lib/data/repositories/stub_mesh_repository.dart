// ============================================================================
//  Stub: StubMeshRepository
//  Layer: Data (Phase 1 placeholder)
//
//  A no-op implementation of [MeshRepository] used during Phase 1 to allow
//  the app to compile and run without the Kotlin Nearby Connections bridge.
//  Replaced entirely in Phase 2 by NearbyMeshRepository.
// ============================================================================

import 'dart:async';

import '../../domain/entities/mesh_node.dart';
import '../../domain/entities/sos_record.dart';
import '../../domain/repositories/mesh_repository.dart';

/// Phase 1 stub implementation of [MeshRepository].
///
/// All methods are no-ops or return empty data. The event streams never emit.
/// This allows the full app to run without Kotlin integration during Phase 1.
class StubMeshRepository implements MeshRepository {
  final _nodeController = StreamController<MeshNode>.broadcast();
  final _sosController = StreamController<SOSRecord>.broadcast();

  @override
  Future<void> startAdvertising({String? deviceName}) async {}

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopMesh() async {
    await _nodeController.close();
    await _sosController.close();
  }

  @override
  Future<int> broadcastSosRecord(SOSRecord record) async => 0;

  @override
  Future<void> sendSosToEndpoint(SOSRecord record, String endpointId) async {}

  @override
  Stream<MeshNode> get nodeEvents => _nodeController.stream;

  @override
  Stream<SOSRecord> get incomingSosRecords => _sosController.stream;

  @override
  List<MeshNode> getConnectedNodes() => [];

  @override
  bool get isActive => false;
}
