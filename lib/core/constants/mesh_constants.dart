// ============================================================================
//  App Constants: MeshConstants
//  Layer: Domain (shared across all layers)
// ============================================================================

/// System-wide constants for the Aegis Mesh application.
///
/// Centralising constants here prevents magic numbers from being scattered
/// across the codebase and makes tuning easier during disaster simulations.
abstract class MeshConstants {
  // ── Mesh Routing ───────────────────────────────────────────────────────────

  /// Maximum number of hops an SOS record is allowed to traverse.
  ///
  /// Prevents unbounded propagation in very large/dense crowds.
  /// At 10 hops, coverage radius is typically >1 km with 5m BLE range.
  static const int maxHopCount = 10;

  /// Maximum number of message UUIDs to keep in the SeenMessageCache.
  ///
  /// LRU eviction removes the oldest entries when this limit is reached.
  /// 500 entries uses <40 KB of RAM — negligible even on low-end devices.
  static const int seenCacheMaxSize = 500;

  /// Time-to-live for seen message cache entries (minutes).
  ///
  /// After this window, a previously seen UUID will be accepted again.
  /// This handles the edge case of a very old device rejoining the mesh.
  static const int seenCacheTtlMinutes = 60;

  // ── Nearby Connections ─────────────────────────────────────────────────────

  /// Nearby Connections service ID — must match exactly between all peers.
  static const String nearbyServiceId = 'com.aegismesh.nearby';

  // ── Background Service ─────────────────────────────────────────────────────

  /// Normal location polling interval (seconds).
  static const int locationPollIntervalSecs = 10;

  /// Reduced polling interval when battery is below [lowBatteryThresholdPct].
  static const int lowBatteryPollIntervalSecs = 60;

  /// Battery percentage threshold below which polling is reduced.
  static const int lowBatteryThresholdPct = 15;

  /// Interval at which the Store-and-Forward worker flushes pending records (seconds).
  static const int flushIntervalSecs = 30;

  // ── Notification IDs ──────────────────────────────────────────────────────

  /// Android notification channel ID for the foreground service.
  static const String foregroundChannelId = 'aegis_mesh_foreground';

  /// Android notification ID for the persistent relay notification.
  static const int foregroundNotificationId = 1001;

  // ── Platform Channel Names ────────────────────────────────────────────────

  /// Name of the MethodChannel between Flutter and MeshService (Kotlin).
  static const String meshMethodChannel = 'com.aegismesh/mesh';

  /// Name of the EventChannel for streaming incoming SOS payloads from Kotlin.
  static const String meshEventChannel = 'com.aegismesh/mesh_events';

  // ── Map ───────────────────────────────────────────────────────────────────

  /// Asset path to the offline MBTiles file bundled with the app.
  static const String mbtilesAssetPath = 'assets/map/offline_map.mbtiles';

  /// Filename used when copying MBTiles to the documents directory.
  static const String mbtilesFileName = 'offline_map.mbtiles';

  /// Preference key used to track whether MBTiles has been copied.
  static const String mbtilesCopiedPrefKey = 'mbtiles_copied_v1';
}
