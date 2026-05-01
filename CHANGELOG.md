# Changelog

All notable changes to Aegis Mesh are documented here.  
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

---

## [Unreleased]

### Planned
- Full offline `.mbtiles` map integration for target region
- Runtime onboarding for battery optimization (Doze mode bypass)
- Danger zone creation UI (admin mode)

---

## [0.5.0] — 2026-05-01

### Added
- **Working onboarding permission flow** — step-by-step permission cards, each with its own "Allow" button (no more frozen bulk request)
- **`POST_NOTIFICATIONS` manifest entry** — fixes notification permission dialog never appearing on Android 13+
- **Functional Network Diagnostics** — Start Mesh / Stop Mesh button wired to Nearby Connections via MethodChannel; animated live-status pulse dot
- **Working map screen** — OSM raster tiles via HTTPS as online fallback; shows GPS fix status chip
- **Deferred background service init** — `BackgroundMeshService.initialise()` moved to post-first-frame callback, eliminating 300+ frame startup freeze
- **`locationAlways` as separate onboarding step** — required by Android 10+ permission model
- Notification permission marked optional (never hard-blocks "Enter Aegis Mesh" button)

### Fixed
- `SecurityException` on Android 14 for foreground service without declared type
- `maplibre_gl` v1 embedding compile errors (patched cached source)
- Cross-drive Gradle daemon caching error (incremental compilation disabled)
- `onboarding_done` flag now written before navigation to dashboard

---

## [0.4.0] — 2026-04-30

### Added
- Full debug APK deployed to physical moto g45 5G device
- Isar database shared between main and background isolate
- Background mesh relay service: GPS polling, Store-and-Forward flush, battery back-off
- Kotlin MethodChannel + EventChannel bridge to Nearby Connections

### Fixed
- Kotlin DSL migration (KTS) for Gradle 8.14 compatibility
- AGP 8.9.1 + Kotlin 2.2.20 dependency alignment
- JDK 17 enforcement via `JAVA_HOME`

---

## [0.3.0] — 2026-04-29

### Added
- Phase 3: Riverpod state management, background service wiring
- GeofenceService with ray-casting polygon check
- SOS Store-and-Forward queue (Isar-backed)
- Battery monitoring with low-battery back-off

---

## [0.2.0] — 2026-04-28

### Added
- Phase 2: SOS Dashboard, Map screen, Diagnostics screen UI
- Splash screen with Isar initialisation status
- Onboarding screen (v1 — bulk permission request)

---

## [0.1.0] — 2026-04-28

### Added
- Phase 1: Project scaffold, Isar schema, domain entities
- Kotlin MeshService (Nearby Connections P2P_CLUSTER)
- MeshForegroundService (persistent notification)
- SeenMessageCache for multi-hop dedup
