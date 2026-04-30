// ============================================================================
//  Data Repository: IsarDangerZoneRepository
//  Layer: Data
// ============================================================================

import 'package:isar/isar.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/danger_zone.dart';
import '../../domain/repositories/danger_zone_repository.dart';
import '../schemas/danger_zone_schema.dart';
import '../services/isar_database_service.dart';

/// Isar-backed implementation of [DangerZoneRepository].
///
/// Uses the [GeofenceService] (injected via constructor) for point-in-polygon
/// queries rather than doing spatial queries in the DB — Isar does not support
/// native geospatial indices.
class IsarDangerZoneRepository implements DangerZoneRepository {
  final Logger _log = Logger();

  IsarCollection<DangerZoneSchema> get _col =>
      IsarDatabaseService.instance.dangerZoneSchemas;

  @override
  Future<void> saveZone(DangerZone zone) async {
    _log.d('IsarDangerZoneRepository: saveZone ${zone.uuid}');
    await IsarDatabaseService.instance.writeTxn(
      () => _col.put(zone.toSchema()),
    );
  }

  @override
  Future<void> updateZone(DangerZone zone) async {
    final existing = await _col.where().uuidEqualTo(zone.uuid).findFirst();
    if (existing == null) return;
    final updated = zone.toSchema()..id = existing.id;
    await IsarDatabaseService.instance.writeTxn(() => _col.put(updated));
  }

  @override
  Future<List<DangerZone>> getActiveZones() async {
    final schemas = await _col.where().filter().isActiveEqualTo(true).findAll();
    return schemas.map((s) => s.toDomain()).toList();
  }

  @override
  Stream<List<DangerZone>> watchActiveZones() {
    return _col
        .where()
        .filter()
        .isActiveEqualTo(true)
        .watch(fireImmediately: true)
        .map((schemas) => schemas.map((s) => s.toDomain()).toList());
  }

  @override
  Future<DangerZone?> checkPointInZone(double latitude, double longitude) async {
    final zones = await getActiveZones();
    for (final zone in zones) {
      if (_pointInPolygon(zone.polygon, latitude, longitude)) {
        return zone;
      }
    }
    return null;
  }

  // ── Ray-casting point-in-polygon ──────────────────────────────────────────

  bool _pointInPolygon(List<GeoPoint> polygon, double lat, double lon) {
    if (polygon.length < 3) return false;
    int crossings = 0;
    final n = polygon.length;
    for (int i = 0, j = n - 1; i < n; j = i++) {
      final xi = polygon[i].longitude;
      final yi = polygon[i].latitude;
      final xj = polygon[j].longitude;
      final yj = polygon[j].latitude;
      final intersects =
          ((yi > lat) != (yj > lat)) &&
          (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi);
      if (intersects) crossings++;
    }
    return crossings.isOdd;
  }
}

// ── Mapping extensions ────────────────────────────────────────────────────────

extension _DangerZoneToSchema on DangerZone {
  DangerZoneSchema toSchema() {
    return DangerZoneSchema()
      ..uuid = uuid
      ..label = label
      ..level = _levelToIsar(level)
      ..polygon = polygon.map((p) => GeoPointSchema()
        ..latitude = p.latitude
        ..longitude = p.longitude).toList()
      ..createdAt = createdAt
      ..notes = notes
      ..isActive = isActive;
  }

  DangerLevelIsar _levelToIsar(DangerLevel l) {
    switch (l) {
      case DangerLevel.low:      return DangerLevelIsar.low;
      case DangerLevel.medium:   return DangerLevelIsar.medium;
      case DangerLevel.high:     return DangerLevelIsar.high;
      case DangerLevel.critical: return DangerLevelIsar.critical;
    }
  }
}

extension _DangerZoneSchemaToZone on DangerZoneSchema {
  DangerZone toDomain() {
    return DangerZone(
      uuid:      uuid,
      label:     label,
      level:     _levelToDomain(level),
      polygon:   polygon.map((p) => GeoPoint(
        latitude:  p.latitude,
        longitude: p.longitude,
      )).toList(),
      createdAt: createdAt,
      notes:     notes,
      isActive:  isActive,
    );
  }

  DangerLevel _levelToDomain(DangerLevelIsar l) {
    switch (l) {
      case DangerLevelIsar.low:      return DangerLevel.low;
      case DangerLevelIsar.medium:   return DangerLevel.medium;
      case DangerLevelIsar.high:     return DangerLevel.high;
      case DangerLevelIsar.critical: return DangerLevel.critical;
    }
  }
}
