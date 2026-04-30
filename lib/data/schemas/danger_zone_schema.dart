// ============================================================================
//  Isar Schema: DangerZoneSchema
//  Layer: Data
// ============================================================================

import 'package:isar/isar.dart';

part 'danger_zone_schema.g.dart';

/// Isar-compatible mirror of domain [DangerLevel].
enum DangerLevelIsar { low, medium, high, critical }

/// Embedded Isar type for a single polygon vertex.
@embedded
class GeoPointSchema {
  late double latitude;
  late double longitude;
}

/// Isar database schema for [DangerZone] geofences.
///
/// Polygon vertices are stored as an [EmbeddedObject] list (Isar 3+ feature)
/// which is serialised inline without a separate collection table.
@collection
@Name('DangerZone')
class DangerZoneSchema {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  late String uuid;

  late String label;

  @enumerated
  late DangerLevelIsar level;

  /// Polygon vertices stored as embedded objects.
  late List<GeoPointSchema> polygon;

  late DateTime createdAt;
  late String notes;
  late bool isActive;
}
