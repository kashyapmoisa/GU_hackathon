// ============================================================================
//  Dart Bridge: MeshChannel
//  Layer: Data
//  File: lib/data/mesh_channel.dart
//
//  This file owns the two Flutter platform channels that communicate with
//  the Kotlin [MeshService] and [MainActivity]:
//
//    1. MethodChannel ("com.aegismesh/mesh"):
//       Dart → Kotlin commands (startMesh, broadcastSos, etc.)
//
//    2. EventChannel ("com.aegismesh/mesh_events"):
//       Kotlin → Dart event stream (incoming SOS records, node events)
//
//  DESIGN NOTE:
//  We keep the raw channel logic in this file and provide a clean higher-level
//  API through [NearbyMeshRepository] (nearby_mesh_repository.dart).
//  This separation makes unit testing easier: the repository can be tested
//  without mocking platform channels.
// ============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:logger/logger.dart';

import '../core/constants/mesh_constants.dart';
import '../domain/entities/sos_record.dart';
import '../domain/entities/mesh_node.dart';

/// Raw platform channel interface to the Kotlin [MeshService].
///
/// All methods map 1-to-1 with the Kotlin [MainActivity.handleMethodCall]
/// dispatch table. Use [NearbyMeshRepository] for higher-level mesh operations.
class MeshChannel {
  static final Logger _log = Logger();

  // ── Channels ──────────────────────────────────────────────────────────────

  /// The MethodChannel for sending commands to Kotlin.
  static const _methodChannel = MethodChannel(MeshConstants.meshMethodChannel);

  /// The EventChannel for receiving events from Kotlin.
  static const _eventChannel = EventChannel(MeshConstants.meshEventChannel);

  // ── Streams ───────────────────────────────────────────────────────────────

  /// Cached broadcast stream of raw event JSON strings from Kotlin.
  ///
  /// Using a broadcast stream (not single-subscription) allows multiple
  /// listeners: one for SOS records, one for node events.
  Stream<String>? _rawEventStream;

  Stream<String> get _events {
    _rawEventStream ??= _eventChannel
        .receiveBroadcastStream()
        .cast<String>()
        .asBroadcastStream();
    return _rawEventStream!;
  }

  // ── MethodChannel Commands ────────────────────────────────────────────────

  /// Starts Nearby Connections advertising and discovery.
  ///
  /// [deviceName]: Human-readable name broadcast to peers. Defaults to
  /// Android device model name if not provided.
  ///
  /// Throws [PlatformException] if Nearby API initialisation fails.
  Future<void> startMesh({String? deviceName}) async {
    _log.i('MeshChannel: startMesh(deviceName=$deviceName)');
    await _methodChannel.invokeMethod<void>('startMesh', {
      if (deviceName != null) 'deviceName': deviceName,
    });
  }

  /// Stops all Nearby Connections advertising, discovery, and endpoints.
  Future<void> stopMesh() async {
    _log.i('MeshChannel: stopMesh()');
    await _methodChannel.invokeMethod<void>('stopMesh');
  }

  /// Broadcasts a [SOSRecord] to all connected peers.
  ///
  /// Returns the number of peers the payload was successfully sent to.
  /// Returns 0 if no peers are connected.
  Future<int> broadcastSos(SOSRecord record) async {
    final json = jsonEncode(record.toJson());
    _log.d('MeshChannel: broadcastSos uuid=${record.uuid}');
    final count = await _methodChannel.invokeMethod<int>(
      'broadcastSos',
      {'sosJson': json},
    );
    return count ?? 0;
  }

  /// Sends a [SOSRecord] to a specific [endpointId] only.
  ///
  /// Used by the Store-and-Forward worker to target newly connected peers
  /// without flooding the whole mesh.
  Future<void> sendSosToEndpoint(SOSRecord record, String endpointId) async {
    final json = jsonEncode(record.toJson());
    _log.d('MeshChannel: sendSosToEndpoint uuid=${record.uuid} → $endpointId');
    await _methodChannel.invokeMethod<void>('sendSosToEndpoint', {
      'sosJson': json,
      'endpointId': endpointId,
    });
  }

  /// Returns the list of currently connected Nearby Connections endpoint IDs.
  Future<List<String>> getConnectedEndpoints() async {
    final result = await _methodChannel.invokeListMethod<String>(
      'getConnectedEndpoints',
    );
    return result ?? [];
  }

  /// Returns `true` if the mesh is currently active (advertising + discovering).
  Future<bool> isActive() async {
    return await _methodChannel.invokeMethod<bool>('isActive') ?? false;
  }

  // ── EventChannel Streams ──────────────────────────────────────────────────

  /// Stream of [SOSRecord]s received from remote mesh peers.
  ///
  /// Filters the raw event stream for events with type != "node_event".
  /// Parse errors are logged and the malformed event is skipped.
  Stream<SOSRecord> get incomingSosStream {
    return _events
        .where((json) => !json.contains('"type":"node_event"'))
        .map((json) {
          try {
            final map = jsonDecode(json) as Map<String, dynamic>;
            return SOSRecord.fromJson(map);
          } catch (e) {
            _log.e('MeshChannel: failed to parse SOS JSON: $e\nRaw: $json');
            return null;
          }
        })
        .where((record) => record != null)
        .cast<SOSRecord>();
  }

  /// Stream of [MeshNode] events (discovered / connected / disconnected).
  ///
  /// Filters the raw event stream for events with type == "node_event".
  Stream<MeshNode> get nodeEventStream {
    return _events
        .where((json) => json.contains('"type":"node_event"'))
        .map((json) {
          try {
            final map = jsonDecode(json) as Map<String, dynamic>;
            return _parseMeshNode(map);
          } catch (e) {
            _log.e('MeshChannel: failed to parse node event: $e\nRaw: $json');
            return null;
          }
        })
        .where((node) => node != null)
        .cast<MeshNode>();
  }

  // ── Private Helpers ───────────────────────────────────────────────────────

  /// Converts a raw node event map from Kotlin into a [MeshNode] entity.
  MeshNode _parseMeshNode(Map<String, dynamic> map) {
    final statusStr = map['status'] as String? ?? 'discovered';
    final status = _parseNodeStatus(statusStr);

    return MeshNode(
      endpointId:   map['endpointId'] as String? ?? '',
      endpointName: map['endpointName'] as String? ?? 'Unknown',
      status:       status,
      lastSeenAt:   DateTime.now().toUtc(),
    );
  }

  /// Maps a Kotlin status string to a [NodeStatus] enum value.
  NodeStatus _parseNodeStatus(String status) {
    switch (status) {
      case 'connecting':    return NodeStatus.connecting;
      case 'connected':     return NodeStatus.connected;
      case 'disconnected':  return NodeStatus.disconnected;
      default:              return NodeStatus.discovered;
    }
  }
}
