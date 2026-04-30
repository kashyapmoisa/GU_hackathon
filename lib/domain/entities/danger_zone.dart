// ============================================================================
//  Domain Entity: DangerZone
//  Layer: Domain
//
//  Represents a geofenced area marked as dangerous during a disaster event.
//  Danger zones are rendered as overlay polygons on the offline map and
//  trigger local audio/vibration alerts when the device enters the zone.
// ============================================================================

import 'package:freezed_annotation/freezed_annotation.dart';

part 'danger_zone.freezed.dart';
part 'danger_zone.g.dart';

// ---------------------------------------------------------------------------
//  Enum: DangerLevel
// ---------------------------------------------------------------------------

/// Severity classification of a [DangerZone].
enum DangerLevel {
  /// Caution — monitor situation.
  low,

  /// Warning — avoid if possible, rescue teams proceeding with care.
  medium,

  /// Immediate threat — mandatory evacuation.
  high,

  /// Active disaster in progress — no entry under any circumstances.
  critical,
}

// ---------------------------------------------------------------------------
//  Value Object: GeoPoint
// ---------------------------------------------------------------------------

/// A simple WGS-84 coordinate pair. Used to define zone polygon vertices.
@freezed
class GeoPoint with _$GeoPoint {
  const factory GeoPoint({
    required double latitude,
    required double longitude,
  }) = _GeoPoint;

  factory GeoPoint.fromJson(Map<String, dynamic> json) =>
      _$GeoPointFromJson(json);
}

// ---------------------------------------------------------------------------
//  Entity: DangerZone
// ---------------------------------------------------------------------------

/// A geofenced polygon marking a dangerous area during a disaster.
///
/// Danger zones are authored by rescue coordinators and distributed across
/// the mesh network as structured JSON payloads. A zone's [polygon] is a list
/// of [GeoPoint] vertices forming a closed polygon (first == last point
/// is implied).
///
/// The geofencing engine in the background service continuously checks
/// whether the current device position lies within any active zone and
/// triggers an alert if so.
@freezed
class DangerZone with _$DangerZone {
  /// Primary constructor.
  const factory DangerZone({
    /// RFC 4122 UUID — mesh-wide unique identifier for this zone.
    required String uuid,

    /// Human-readable label (e.g. "Landslide Zone Alpha").
    required String label,

    /// Severity level of the hazard within this zone.
    required DangerLevel level,

    /// Ordered list of polygon vertices in WGS-84 degrees.
    /// Minimum 3 points required to form a valid polygon.
    required List<GeoPoint> polygon,

    /// UTC timestamp when the zone was first created.
    required DateTime createdAt,

    /// Optional description / rescue team notes.
    @Default('') String notes,

    /// Whether this zone is still actively monitored.
    @Default(true) bool isActive,
  }) = _DangerZone;

  /// Deserialise from JSON.
  factory DangerZone.fromJson(Map<String, dynamic> json) =>
      _$DangerZoneFromJson(json);
}
