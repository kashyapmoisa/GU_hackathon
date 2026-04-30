// ============================================================================
//  Riverpod Providers: Danger Zone Providers
//  Layer: Presentation
// ============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/isar_danger_zone_repository.dart';
import '../../domain/entities/danger_zone.dart';
import '../../domain/repositories/danger_zone_repository.dart';
import '../../domain/services/geofence_service.dart';

// ── Repository Provider ───────────────────────────────────────────────────────

/// Provides the [DangerZoneRepository] implementation.
final dangerZoneRepositoryProvider = Provider<DangerZoneRepository>((ref) {
  return IsarDangerZoneRepository();
});

// ── GeofenceService Provider ──────────────────────────────────────────────────

/// Provides the stateless [GeofenceService] instance.
final geofenceServiceProvider = Provider<GeofenceService>((_) => GeofenceService());

// ── Active Zones Stream ───────────────────────────────────────────────────────

/// Streams the list of active [DangerZone]s reactively.
///
/// Used by the Map screen to render zone overlays.
final activeZonesProvider = StreamProvider<List<DangerZone>>((ref) {
  return ref.watch(dangerZoneRepositoryProvider).watchActiveZones();
});
