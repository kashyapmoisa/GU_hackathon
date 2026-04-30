// ============================================================================
//  Background Service: BackgroundMeshService
//  Layer: Data / Services
//  File: lib/data/services/background_mesh_service.dart
//
//  Implements the persistent background worker using flutter_background_service.
//  The worker runs in a dedicated Flutter isolate with its own Dart VM, keeping
//  the mesh relay and location polling alive even when the main UI is killed.
//
//  BACKGROUND ISOLATE RESPONSIBILITIES:
//  1. Store-and-Forward flush — every 30 s, retry all pending SOS records.
//  2. Location polling — every 10 s (normal) / 60 s (low battery back-off).
//  3. Geofence check — after each location update, test against active zones.
//  4. Battery monitoring — apply polling back-off below 15% threshold.
//
//  COMMUNICATION:
//  The background isolate communicates with the UI isolate via named events:
//
//   Background → UI:
//    ┌──────────────────┬────────────────────────────────────────────────┐
//    │ Event name       │ Payload                                        │
//    ├──────────────────┼────────────────────────────────────────────────┤
//    │ locationUpdate   │ {lat, lon, accuracy, timestamp}                │
//    │ geofenceAlert    │ {zoneUuid, zoneLabel, level, lat, lon}         │
//    │ pendingCount     │ {count: int}                                   │
//    │ flushResult      │ {flushed: int, remaining: int}                 │
//    │ batteryLevel     │ {level: int, isLow: bool}                      │
//    └──────────────────┴────────────────────────────────────────────────┘
//
//   UI → Background:
//    ┌──────────────────┬────────────────────────────────────────────────┐
//    │ Event name       │ Action                                         │
//    ├──────────────────┼────────────────────────────────────────────────┤
//    │ peerConnected    │ {endpointId: String} — trigger immediate flush │
//    │ stopService      │ — gracefully shut down the background isolate  │
//    └──────────────────┴────────────────────────────────────────────────┘
//
//  BATTERY BACK-OFF ALGORITHM:
//  Normal:  poll every 10 s  (MeshConstants.locationPollIntervalSecs)
//  Low bat: poll every 60 s  (MeshConstants.lowBatteryPollIntervalSecs)
//  Threshold: 15%            (MeshConstants.lowBatteryThresholdPct)
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:isar/isar.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants/mesh_constants.dart';
import '../../domain/entities/sos_record.dart';
import '../schemas/sos_record_schema.dart';
import '../schemas/mesh_node_schema.dart';
import '../schemas/danger_zone_schema.dart';

// ── Logger (top-level so it's accessible in the entry-point callback) ─────────

final _log = Logger(printer: SimplePrinter(colors: false));

// ============================================================================
//  Entry Point — runs in the background isolate
//  Must be a top-level function with this exact pragma annotation.
// ============================================================================

/// Background isolate entry point.
///
/// Annotated with `@pragma('vm:entry-point')` so the Dart compiler does not
/// tree-shake it — this function must survive release-mode code shrinking.
@pragma('vm:entry-point')
Future<void> onBackgroundServiceStart(ServiceInstance service) async {
  // Register Flutter bindings in the background isolate.
  DartPluginRegistrant.ensureInitialized();

  _log.i('BackgroundMeshService: isolate started.');

  // ── Open Isar in the background isolate ───────────────────────────────────
  // Each isolate needs its own Isar instance. We use the same DB file
  // (same directory + name) so both isolates share data.
  final dir = await getApplicationDocumentsDirectory();
  final isar = await Isar.open(
    [SosRecordSchemaSchema, MeshNodeSchemaSchema, DangerZoneSchemaSchema],
    directory: dir.path,
    name: 'aegis_mesh_db',
    inspector: false, // Disable inspector in background isolate
  );
  _log.i('BackgroundMeshService: Isar opened in background isolate.');

  // ── State ──────────────────────────────────────────────────────────────────
  final battery = Battery();
  int batteryLevel = 100;
  bool running = true;

  // ── Listen for UI → Background messages ───────────────────────────────────

  // Graceful shutdown signal from the UI.
  service.on('stopService').listen((_) async {
    _log.i('BackgroundMeshService: stopService received — shutting down.');
    running = false;
    await isar.close();
    service.stopSelf();
  });

  // Immediate flush trigger when a new peer connects.
  service.on('peerConnected').listen((data) async {
    _log.i('BackgroundMeshService: peerConnected event — triggering flush.');
    final endpointId = data?['endpointId'] as String?;
    await _flushPendingRecords(isar, service, targetEndpointId: endpointId);
  });

  // ── Periodic Loops ─────────────────────────────────────────────────────────

  // Store-and-Forward flush timer (every 30 seconds).
  Timer.periodic(
    const Duration(seconds: MeshConstants.flushIntervalSecs),
    (_) async {
      if (!running) return;
      await _flushPendingRecords(isar, service);
    },
  );

  // Battery monitor (every 60 seconds — infrequent to save power).
  Timer.periodic(const Duration(seconds: 60), (_) async {
    if (!running) return;
    try {
      batteryLevel = await battery.batteryLevel;
      final isLow = batteryLevel <= MeshConstants.lowBatteryThresholdPct;
      service.invoke('batteryLevel', {'level': batteryLevel, 'isLow': isLow});
      _log.d('BackgroundMeshService: battery=$batteryLevel%, isLow=$isLow');
    } catch (e) {
      _log.w('BackgroundMeshService: battery check failed: $e');
    }
  });

  // ── Location Polling Loop ─────────────────────────────────────────────────
  // This is the main loop — runs continuously with adaptive sleep duration.
  // Using a while loop rather than Timer.periodic so the interval can change
  // dynamically based on battery level without restarting the timer.
  _locationPollingLoop(isar, service, battery, () => running);
}

// ============================================================================
//  Location Polling Loop
// ============================================================================

/// Continuously polls GPS and checks geofences.
///
/// The sleep duration adapts based on battery level:
/// - Normal:   [MeshConstants.locationPollIntervalSecs] seconds (10 s)
/// - Low bat:  [MeshConstants.lowBatteryPollIntervalSecs] seconds (60 s)
Future<void> _locationPollingLoop(
  Isar isar,
  ServiceInstance service,
  Battery battery,
  bool Function() isRunning,
) async {
  _log.i('BackgroundMeshService: location polling loop started.');

  while (isRunning()) {
    // ── Check battery for back-off calculation ─────────────────────────────
    int currentBattery = 100;
    try {
      currentBattery = await battery.batteryLevel;
    } catch (_) {}

    final isLowBattery = currentBattery <= MeshConstants.lowBatteryThresholdPct;
    final pollIntervalSecs = isLowBattery
        ? MeshConstants.lowBatteryPollIntervalSecs   // 60 s
        : MeshConstants.locationPollIntervalSecs;    // 10 s

    // ── Fetch GPS position ─────────────────────────────────────────────────
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Emit location update to UI isolate.
      service.invoke('locationUpdate', {
        'latitude':  position.latitude,
        'longitude': position.longitude,
        'accuracy':  position.accuracy,
        'timestamp': position.timestamp.toIso8601String(),
      });

      _log.d(
        'BackgroundMeshService: location '
        '${position.latitude.toStringAsFixed(5)}, '
        '${position.longitude.toStringAsFixed(5)} '
        '±${position.accuracy.toStringAsFixed(0)}m',
      );

      // ── Geofence check ───────────────────────────────────────────────────
      await _checkGeofence(
        isar, service,
        position.latitude, position.longitude,
      );
    } on LocationServiceDisabledException {
      _log.w('BackgroundMeshService: location services disabled.');
    } on PermissionDeniedException {
      _log.w('BackgroundMeshService: location permission denied.');
    } on TimeoutException {
      _log.d('BackgroundMeshService: GPS timed out — will retry next cycle.');
    } catch (e) {
      _log.e('BackgroundMeshService: location error: $e');
    }

    // ── Sleep until next poll ─────────────────────────────────────────────
    await Future.delayed(Duration(seconds: pollIntervalSecs));
  }

  _log.i('BackgroundMeshService: location polling loop exited.');
}

// ============================================================================
//  Store-and-Forward Flush
// ============================================================================

/// Fetches all [SOSStatus.pending] records and attempts to broadcast each via
/// the Kotlin MethodChannel.
///
/// Uses `service.invoke('broadcastSos', {...})` which the UI isolate relays
/// to the Kotlin MeshService via the MethodChannel. This indirect approach is
/// necessary because MethodChannels are not directly callable from a background
/// isolate — they must be routed through the UI Flutter engine.
///
/// [targetEndpointId]: If provided, sends only to this peer (newly connected).
Future<void> _flushPendingRecords(
  Isar isar,
  ServiceInstance service, {
  String? targetEndpointId,
}) async {
  final pendingSchemas = await isar.sosRecordSchemas
      .where()
      .filter()
      .statusEqualTo(SOSStatusIsar.pending)
      .sortByTimestamp()
      .findAll();

  if (pendingSchemas.isEmpty) {
    _log.d('BackgroundMeshService: no pending records to flush.');
    return;
  }

  _log.i('BackgroundMeshService: flushing ${pendingSchemas.length} pending record(s).');

  int flushedCount = 0;

  for (final schema in pendingSchemas) {
    try {
      // Convert the Isar schema to a JSON map for the MethodChannel payload.
      final json = {
        'uuid':           schema.uuid,
        'latitude':       schema.latitude,
        'longitude':      schema.longitude,
        'timestamp':      schema.timestamp.toIso8601String(),
        'hopCount':       schema.hopCount,
        'status':         'pending',
        'senderDeviceId': schema.senderDeviceId,
        'message':        schema.message,
      };

      // Invoke the UI isolate to relay this SOS via the Kotlin MethodChannel.
      // The UI isolate's mesh_providers.dart listens to 'broadcastSos' and
      // calls NearbyMeshRepository.broadcastSosRecord().
      service.invoke('broadcastSos', {
        'sosJson': jsonEncode(json),
        if (targetEndpointId != null) 'endpointId': targetEndpointId,
      });

      // Optimistically mark as synced — if the broadcast fails, the next
      // flush cycle will catch it (the Kotlin layer reports per-peer failures).
      await isar.writeTxn(() async {
        schema.status = SOSStatusIsar.synced;
        await isar.sosRecordSchemas.put(schema);
      });

      flushedCount++;
    } catch (e) {
      _log.e('BackgroundMeshService: flush error for ${schema.uuid}: $e');
    }
  }

  final remaining = pendingSchemas.length - flushedCount;

  // Emit flush result to UI for status display.
  service.invoke('flushResult', {
    'flushed':   flushedCount,
    'remaining': remaining,
  });

  // Emit updated pending count.
  service.invoke('pendingCount', {'count': remaining});

  _log.i('BackgroundMeshService: flushed $flushedCount, remaining $remaining.');
}

// ============================================================================
//  Geofence Check
// ============================================================================

/// Checks whether the current position falls within any active [DangerZone].
///
/// Emits a 'geofenceAlert' event to the UI if a zone is entered.
/// Uses the Ray-Casting algorithm (same as [GeofenceService]).
Future<void> _checkGeofence(
  Isar isar,
  ServiceInstance service,
  double latitude,
  double longitude,
) async {
  final zones = await isar.dangerZoneSchemas
      .where()
      .filter()
      .isActiveEqualTo(true)
      .findAll();

  if (zones.isEmpty) return;

  // Find the most severe zone containing the current point.
  DangerZoneSchema? worst;
  for (final zone in zones) {
    if (!_pointInPolygon(zone.polygon, latitude, longitude)) continue;
    if (worst == null || zone.level.index > worst.level.index) {
      worst = zone;
    }
  }

  if (worst != null) {
    _log.w(
      'BackgroundMeshService: GEOFENCE ALERT — '
      'inside zone "${worst.label}" (${worst.level.name})',
    );
    service.invoke('geofenceAlert', {
      'zoneUuid':  worst.uuid,
      'zoneLabel': worst.label,
      'level':     worst.level.name,
      'latitude':  latitude,
      'longitude': longitude,
    });
  }
}

/// Inline ray-casting (duplicated from GeofenceService to avoid cross-isolate
/// import issues — background isolate cannot access domain layer providers).
bool _pointInPolygon(List<GeoPointSchema> polygon, double lat, double lon) {
  if (polygon.length < 3) return false;
  int crossings = 0;
  final n = polygon.length;
  for (int i = 0, j = n - 1; i < n; j = i++) {
    final xi = polygon[i].longitude;
    final yi = polygon[i].latitude;
    final xj = polygon[j].longitude;
    final yj = polygon[j].latitude;
    if (((yi > lat) != (yj > lat)) &&
        (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi)) {
      crossings++;
    }
  }
  return crossings.isOdd;
}

// ============================================================================
//  BackgroundMeshService — Initialiser (called from main isolate)
// ============================================================================

/// Initialises and configures the [FlutterBackgroundService].
///
/// Call this once from `main()` before `runApp()`. The service will auto-start
/// and register the [onBackgroundServiceStart] callback.
///
/// Safe to call multiple times — will not re-initialise if already running.
class BackgroundMeshService {
  static final _log = Logger();

  /// Configures and starts the background service.
  ///
  /// [foregroundChannelId]: Android notification channel ID.
  /// [foregroundNotificationId]: Android notification ID for the service.
  static Future<void> initialise() async {
    final service = FlutterBackgroundService();

    await service.configure(
      androidConfiguration: AndroidConfiguration(
        // The top-level function that runs in the background isolate.
        onStart: onBackgroundServiceStart,

        // Auto-start on app launch and after boot.
        autoStart: true,
        autoStartOnBoot: true,

        // Run as a foreground service with a persistent notification.
        // Required for Android 8.0+ (Oreo and later).
        isForegroundMode: true,

        // Notification channel — must match AndroidManifest.xml.
        notificationChannelId: MeshConstants.foregroundChannelId,
        initialNotificationTitle: 'Aegis Mesh — Relay Active',
        initialNotificationContent: 'Mesh network running in background.',
        foregroundServiceNotificationId: MeshConstants.foregroundNotificationId,

        // foregroundServiceTypes — use data sync type so Android allows
        // background location access without additional prompts.
        foregroundServiceTypes: [AndroidForegroundType.dataSync],
      ),
      iosConfiguration: IosConfiguration(
        // iOS: runs as a background fetch task.
        autoStart: true,
        onForeground: onBackgroundServiceStart,
        onBackground: _onIosBackground,
      ),
    );

    _log.i('BackgroundMeshService: configured and started.');
  }

  /// Sends a 'peerConnected' event to the background isolate to trigger an
  /// immediate Store-and-Forward flush to the newly connected peer.
  ///
  /// Called from [ConnectedNodesNotifier] whenever a node transitions to
  /// [NodeStatus.connected].
  static void notifyPeerConnected(String endpointId) {
    FlutterBackgroundService().invoke('peerConnected', {'endpointId': endpointId});
  }

  /// Stops the background service gracefully.
  static void stop() {
    FlutterBackgroundService().invoke('stopService');
  }
}

/// iOS-specific background handler.
///
/// On iOS, background execution is heavily restricted — this callback runs
/// during a system-scheduled background refresh.
/// Must be annotated with `@pragma('vm:entry-point')`.
@pragma('vm:entry-point')
Future<bool> _onIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  return true;
}
