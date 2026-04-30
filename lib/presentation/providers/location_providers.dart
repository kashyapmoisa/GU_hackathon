// ============================================================================
//  Riverpod Providers: Location Providers
//  Layer: Presentation
//
//  Manages GPS location state:
//    - [currentLocationProvider]  — latest GPS position (nullable)
//    - [locationStreamProvider]   — live stream from the background service
//    - [batteryProvider]          — current battery level + low-battery flag
//    - [geofenceAlertProvider]    — current geofence alert (if any)
//    - [backgroundServiceEventsProvider] — wires background service events to providers
// ============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/danger_zone.dart';
import '../../domain/entities/sos_record.dart';
import 'mesh_providers.dart';

// ── Location State ────────────────────────────────────────────────────────────

/// Holds a single GPS fix received from the background service.
class LocationState {
  final double latitude;
  final double longitude;
  final double accuracy;
  final DateTime timestamp;

  const LocationState({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
  });

  @override
  String toString() =>
      'LocationState(${latitude.toStringAsFixed(5)}, '
      '${longitude.toStringAsFixed(5)}, ±${accuracy.toStringAsFixed(0)}m)';
}

/// Provides the latest GPS fix.
///
/// Updated by [BackgroundServiceWatcher] whenever the background service
/// emits a 'locationUpdate' event.
///
/// Null until the first GPS fix is received.
final currentLocationProvider = StateProvider<LocationState?>((ref) => null);

// ── Battery State ─────────────────────────────────────────────────────────────

/// Battery level and low-battery flag.
class BatteryState {
  final int level;
  final bool isLow;

  const BatteryState({required this.level, required this.isLow});
}

/// Provides the current device battery state.
///
/// Updated every 60 seconds by the background service.
/// Defaults to 100% until the first update.
final batteryProvider = StateProvider<BatteryState>(
  (_) => const BatteryState(level: 100, isLow: false),
);

// ── Geofence Alert State ──────────────────────────────────────────────────────

/// A geofence alert emitted when the device enters a danger zone.
class GeofenceAlert {
  final String zoneUuid;
  final String zoneLabel;
  final DangerLevel level;
  final double latitude;
  final double longitude;
  final DateTime detectedAt;

  GeofenceAlert({
    required this.zoneUuid,
    required this.zoneLabel,
    required this.level,
    required this.latitude,
    required this.longitude,
  }) : detectedAt = DateTime.now().toUtc();
}

/// Provides the current geofence alert.
///
/// Null when the device is not inside any active danger zone.
/// Set by [BackgroundServiceWatcher] on 'geofenceAlert' events.
final geofenceAlertProvider = StateProvider<GeofenceAlert?>((ref) => null);

// ── Flush Result State ────────────────────────────────────────────────────────

/// Result of the last Store-and-Forward flush cycle.
class FlushResult {
  final int flushed;
  final int remaining;

  const FlushResult({required this.flushed, required this.remaining});
}

/// Provides the result of the most recent Store-and-Forward flush.
final flushResultProvider = StateProvider<FlushResult?>((_) => null);

// ── Background Service Event Watcher ─────────────────────────────────────────

/// Watches all background service events and updates the appropriate providers.
///
/// This provider is "eagerly" watched on app startup (in [AegisMeshApp]) by
/// calling `ref.watch(backgroundServiceWatcherProvider)`.
///
/// Using a [Provider] (not StateNotifier) because this is a pure side-effect
/// orchestrator — it has no state of its own.
final backgroundServiceWatcherProvider = Provider<BackgroundServiceWatcher>((ref) {
  final watcher = BackgroundServiceWatcher(ref);
  watcher.start();
  ref.onDispose(watcher.dispose);
  return watcher;
});

/// Subscribes to flutter_background_service events and updates Riverpod state.
class BackgroundServiceWatcher {
  final Ref _ref;
  final _log = Logger();

  final List<StreamSubscription> _subscriptions = [];

  BackgroundServiceWatcher(this._ref);

  /// Starts listening to all background service event streams.
  void start() {
    final service = FlutterBackgroundService();

    // ── Location Updates ───────────────────────────────────────────────────
    _subscriptions.add(
      service.on('locationUpdate').listen((data) {
        if (data == null) return;
        try {
          final loc = LocationState(
            latitude:  (data['latitude']  as num).toDouble(),
            longitude: (data['longitude'] as num).toDouble(),
            accuracy:  (data['accuracy']  as num).toDouble(),
            timestamp: DateTime.parse(data['timestamp'] as String),
          );
          _ref.read(currentLocationProvider.notifier).state = loc;
          _log.d('BackgroundServiceWatcher: $loc');
        } catch (e) {
          _log.e('BackgroundServiceWatcher: locationUpdate parse error: $e');
        }
      }),
    );

    // ── Battery Updates ────────────────────────────────────────────────────
    _subscriptions.add(
      service.on('batteryLevel').listen((data) {
        if (data == null) return;
        _ref.read(batteryProvider.notifier).state = BatteryState(
          level: (data['level'] as num).toInt(),
          isLow: data['isLow'] as bool? ?? false,
        );
      }),
    );

    // ── Geofence Alerts ────────────────────────────────────────────────────
    _subscriptions.add(
      service.on('geofenceAlert').listen((data) {
        if (data == null) return;
        try {
          final levelStr = data['level'] as String? ?? 'low';
          final level = DangerLevel.values.firstWhere(
            (l) => l.name == levelStr,
            orElse: () => DangerLevel.low,
          );
          final alert = GeofenceAlert(
            zoneUuid:  data['zoneUuid']  as String,
            zoneLabel: data['zoneLabel'] as String,
            level:     level,
            latitude:  (data['latitude']  as num).toDouble(),
            longitude: (data['longitude'] as num).toDouble(),
          );
          _ref.read(geofenceAlertProvider.notifier).state = alert;
          _log.w('BackgroundServiceWatcher: GEOFENCE ALERT — ${alert.zoneLabel}');
        } catch (e) {
          _log.e('BackgroundServiceWatcher: geofenceAlert parse error: $e');
        }
      }),
    );

    // ── Flush Results ──────────────────────────────────────────────────────
    _subscriptions.add(
      service.on('flushResult').listen((data) {
        if (data == null) return;
        _ref.read(flushResultProvider.notifier).state = FlushResult(
          flushed:   (data['flushed']   as num).toInt(),
          remaining: (data['remaining'] as num).toInt(),
        );
      }),
    );

    // ── Background broadcastSos relay ─────────────────────────────────────
    // The background isolate cannot call MethodChannels directly.
    // It emits 'broadcastSos' events which we relay to the mesh here.
    _subscriptions.add(
      service.on('broadcastSos').listen((data) {
        if (data == null) return;
        // Relay to MeshRepository via Riverpod — this runs in the main isolate
        // which has full MethodChannel access.
        // The actual relay is handled by SosBroadcastRelayNotifier below.
        _ref.read(_broadcastRelayProvider.notifier).relay(data);
      }),
    );

    _log.i('BackgroundServiceWatcher: started listening to all events.');
  }

  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    _log.d('BackgroundServiceWatcher: disposed.');
  }
}

// ── Background → MethodChannel Broadcast Relay ────────────────────────────────

/// Relays 'broadcastSos' events from the background isolate to the
/// NearbyMeshRepository MethodChannel (which only works in the main isolate).
class _SosBroadcastRelayNotifier extends StateNotifier<void> {
  final Ref _ref;
  final _log = Logger();

  _SosBroadcastRelayNotifier(this._ref) : super(null);

  Future<void> relay(Map<String, dynamic>? data) async {
    if (data == null) return;
    try {
      final sosJson    = data['sosJson']    as String?;
      final endpointId = data['endpointId'] as String?;
      if (sosJson == null) return;

      // dart:convert is imported at the top of this file.
      final map    = jsonDecode(sosJson) as Map<String, dynamic>;
      final record = SOSRecord.fromJson(map);

      final meshRepo = _ref.read(meshRepositoryProvider);

      if (endpointId != null) {
        // Targeted send to a specific newly-connected peer.
        await meshRepo.sendSosToEndpoint(record, endpointId);
        _log.d('_SosBroadcastRelayNotifier: directed relay ${record.uuid} → $endpointId');
      } else {
        // General broadcast to all currently connected peers.
        final count = await meshRepo.broadcastSosRecord(record);
        _log.d('_SosBroadcastRelayNotifier: broadcast ${record.uuid} to $count peer(s)');
      }
    } catch (e) {
      _log.e('_SosBroadcastRelayNotifier: relay error: $e');
    }
  }
}

final _broadcastRelayProvider =
    StateNotifierProvider<_SosBroadcastRelayNotifier, void>((ref) {
  return _SosBroadcastRelayNotifier(ref);
});
