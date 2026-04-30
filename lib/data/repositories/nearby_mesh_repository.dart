// ============================================================================
//  Repository Implementation: NearbyMeshRepository
//  Layer: Data
//
//  Concrete implementation of [MeshRepository] backed by [MeshChannel].
//  This is the class injected via ProviderScope in main.dart in Phase 2,
//  replacing the StubMeshRepository used in Phase 1.
//
//  It wraps the raw channel calls with the domain types and exposes the
//  reactive streams the Riverpod providers listen to.
// ============================================================================

import 'package:logger/logger.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/mesh_node.dart';
import '../../domain/entities/sos_record.dart';
import '../../domain/repositories/mesh_repository.dart';
import '../mesh_channel.dart';

/// Nearby Connections-backed implementation of [MeshRepository].
///
/// Instantiated once in `main.dart` and injected via ProviderScope override.
/// Owns a [MeshChannel] instance and delegates all calls to it.
class NearbyMeshRepository implements MeshRepository {
  final MeshChannel _channel;
  final Logger _log = Logger();

  /// Constructs the repository.
  ///
  /// [channel]: The platform channel bridge. Defaults to a new instance.
  NearbyMeshRepository({MeshChannel? channel})
      : _channel = channel ?? MeshChannel();

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  Future<void> startAdvertising({String? deviceName}) async {
    try {
      await _channel.startMesh(deviceName: deviceName);
      _log.i('NearbyMeshRepository: advertising started.');
    } on PlatformException catch (e) {
      _log.e('NearbyMeshRepository: startAdvertising failed: $e');
      throw MeshException('Failed to start mesh advertising.', e);
    }
  }

  @override
  Future<void> startDiscovery() async {
    // startMesh starts both advertising AND discovery on the Kotlin side.
    // Calling startAdvertising is sufficient — this is a no-op.
    _log.d('NearbyMeshRepository: startDiscovery (handled by startMesh).');
  }

  @override
  Future<void> stopMesh() async {
    try {
      await _channel.stopMesh();
      _log.i('NearbyMeshRepository: mesh stopped.');
    } on PlatformException catch (e) {
      _log.e('NearbyMeshRepository: stopMesh failed: $e');
      throw MeshException('Failed to stop mesh.', e);
    }
  }

  // ── Sending ──────────────────────────────────────────────────────────────

  @override
  Future<int> broadcastSosRecord(SOSRecord record) async {
    try {
      final count = await _channel.broadcastSos(record);
      _log.i('NearbyMeshRepository: broadcast to $count peer(s).');
      return count;
    } on PlatformException catch (e) {
      _log.e('NearbyMeshRepository: broadcastSosRecord failed: $e');
      throw MeshException('Failed to broadcast SOS record.', e);
    }
  }

  @override
  Future<void> sendSosToEndpoint(SOSRecord record, String endpointId) async {
    try {
      await _channel.sendSosToEndpoint(record, endpointId);
    } on PlatformException catch (e) {
      _log.e('NearbyMeshRepository: sendSosToEndpoint failed: $e');
      throw MeshException('Failed to send SOS to endpoint $endpointId.', e);
    }
  }

  // ── Reactive Streams ──────────────────────────────────────────────────────

  @override
  Stream<MeshNode> get nodeEvents => _channel.nodeEventStream;

  @override
  Stream<SOSRecord> get incomingSosRecords => _channel.incomingSosStream;

  // ── Query ─────────────────────────────────────────────────────────────────

  @override
  List<MeshNode> getConnectedNodes() {
    // Synchronous snapshot is not directly available from Nearby Connections.
    // The ConnectedNodesNotifier in mesh_providers.dart maintains the live list.
    // This method returns an empty list as the provider is the source of truth.
    return [];
  }

  @override
  bool get isActive {
    // Synchronous check not available; use the provider's tracked state instead.
    return true;
  }
}
