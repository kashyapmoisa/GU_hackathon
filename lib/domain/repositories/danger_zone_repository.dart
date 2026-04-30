// ============================================================================
//  Repository Interface: DangerZoneRepository
//  Layer: Domain
// ============================================================================

import '../entities/danger_zone.dart';

/// Abstract repository for persisting and querying [DangerZone] geofences.
abstract class DangerZoneRepository {
  /// Saves a new [zone] to local storage.
  Future<void> saveZone(DangerZone zone);

  /// Updates an existing zone (e.g., to mark it inactive).
  Future<void> updateZone(DangerZone zone);

  /// Returns all active danger zones.
  Future<List<DangerZone>> getActiveZones();

  /// Reactive stream emitting the full zone list on any change.
  Stream<List<DangerZone>> watchActiveZones();

  /// Checks if the given [latitude]/[longitude] falls within any active zone.
  ///
  /// Uses the ray-casting algorithm for polygon point-in-polygon testing.
  /// Returns the matching [DangerZone] or `null` if the point is safe.
  Future<DangerZone?> checkPointInZone(double latitude, double longitude);
}
