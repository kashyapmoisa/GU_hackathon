# Aegis Mesh 🛡️

> **Fully decentralized, offline-first disaster response application.**  
> Zero internet. Zero infrastructure. Pure P2P mesh rescue coordination.

[![CI](https://github.com/YOUR_USERNAME/aegis_mesh/actions/workflows/build.yml/badge.svg)](https://github.com/YOUR_USERNAME/aegis_mesh/actions/workflows/build.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.32-blue?logo=flutter)](https://flutter.dev)
[![Android](https://img.shields.io/badge/Android-8.0%2B-green?logo=android)](https://developer.android.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## What It Does

When cellular networks collapse during an earthquake, flood, or landslide, Aegis Mesh keeps rescue teams connected. It builds an **ad-hoc mesh network** across nearby Android devices using **Bluetooth LE + Wi-Fi Direct** — no router, no cell tower, no internet needed.

| Feature | Description |
|---------|-------------|
| 🚨 **SOS Broadcast** | One tap sends your GPS coordinates to all reachable mesh nodes |
| 🔁 **Store & Forward** | Messages are queued and relayed even if the direct path is broken |
| 🗺️ **Offline Map** | OpenStreetMap tiles (online) or bundled `.mbtiles` (offline) |
| 📡 **Mesh Network** | Google Nearby Connections P2P_CLUSTER — BLE + Wi-Fi Direct |
| ⚠️ **Danger Zones** | Geofenced alert zones stored locally, alerting you when entered |
| 🔋 **Battery-Aware** | Polling slows to 60s intervals below 15% battery |
| 🔒 **100% Offline** | Works immediately after install, no account or server needed |

---

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     Flutter (Dart) Layer                    │
│  ┌──────────────┐  ┌──────────────┐  ┌───────────────────┐  │
│  │  Riverpod    │  │ Isar Database│  │  Background Svc   │  │
│  │  Providers   │  │  (local DB)  │  │  (GPS + Flush)    │  │
│  └──────────────┘  └──────────────┘  └───────────────────┘  │
│                         │                                   │
│              MethodChannel / EventChannel                   │
├─────────────────────────────────────────────────────────────┤
│                  Kotlin (Android) Layer                     │
│  ┌──────────────────────┐  ┌─────────────────────────────┐  │
│  │    MeshService.kt    │  │  MeshForegroundService.kt   │  │
│  │ Nearby Connections   │  │  Persistent notification    │  │
│  │ P2P_CLUSTER strategy │  │  BLE + GPS keep-alive       │  │
│  └──────────────────────┘  └─────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

**Tech Stack:**

| Layer | Technology |
|-------|-----------|
| UI Framework | Flutter 3.32 (Dart) |
| State Management | Riverpod |
| Local Database | Isar (NoSQL, embedded) |
| Mesh Networking | Google Nearby Connections API |
| Maps | MapLibre GL (OSM tiles / `.mbtiles` offline) |
| Background Service | `flutter_background_service` |
| Location | Geolocator + background foreground service |
| Build System | Gradle 8.14 (KTS) + AGP 8.9.1 |

---

## Quick Start

### Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| Flutter | 3.32+ stable | [flutter.dev](https://flutter.dev/docs/get-started/install) |
| Android Studio | Ladybug+ | [developer.android.com](https://developer.android.com/studio) |
| JDK | 17 | bundled with Android Studio |
| Android SDK | API 35 + Build Tools 35 | Android Studio SDK Manager |

### Build & Run

```bash
# 1. Clone
git clone https://github.com/YOUR_USERNAME/aegis_mesh.git
cd aegis_mesh

# 2. Install dependencies
flutter pub get

# 3. Generate Isar schemas
dart run build_runner build --delete-conflicting-outputs

# 4. Connect an Android device (API 26+, USB debugging on)
adb devices

# 5. Run in debug mode
flutter run
```

### Docker Build (no local toolchain needed)

```bash
# Build debug APK
docker compose run --rm build-debug

# Build release APK (requires android/key.jks + android/key.properties)
docker compose run --rm build-release

# Output is in ./output/
ls output/
```

---

## Project Structure

```
aegis_mesh/
├── lib/
│   ├── core/
│   │   └── constants/         # MeshConstants, app-wide config
│   ├── data/
│   │   ├── mesh_channel.dart  # Flutter ↔ Kotlin MethodChannel bridge
│   │   ├── repositories/      # Isar + Nearby Connections implementations
│   │   ├── schemas/           # Isar schema classes (*.g.dart generated)
│   │   └── services/          # BackgroundMeshService, IsarDatabaseService
│   ├── domain/
│   │   ├── entities/          # SOSRecord, MeshNode, DangerZone, ...
│   │   ├── repositories/      # Abstract repository interfaces
│   │   └── usecases/          # TriggerSosUseCase, GeofenceService, ...
│   └── presentation/
│       ├── app.dart            # MaterialApp root + theming
│       ├── providers/          # All Riverpod providers
│       └── screens/            # SplashScreen, OnboardingScreen, ...
│           ├── splash_screen.dart
│           ├── onboarding_screen.dart   # Permission flow
│           ├── sos_dashboard_screen.dart
│           ├── map_screen.dart
│           └── diagnostics_screen.dart
├── android/
│   ├── app/src/main/kotlin/
│   │   └── com/aegismesh/aegis_mesh/
│   │       ├── MainActivity.kt          # MethodChannel + EventChannel host
│   │       ├── MeshService.kt           # Nearby Connections logic
│   │       ├── MeshForegroundService.kt # Persistent foreground service
│   │       └── SeenMessageCache.kt      # Dedup for multi-hop relay
│   └── app/src/main/AndroidManifest.xml
├── assets/
│   └── map/
│       ├── README.md                    # Instructions for offline tiles
│       └── offline_map.mbtiles          # (add your own, see below)
├── .github/workflows/build.yml          # GitHub Actions CI/CD
├── Dockerfile                           # Reproducible build environment
├── docker-compose.yml                   # Build service orchestration
└── pubspec.yaml
```

---

## Offline Map Tiles (Optional)

The app uses **OpenStreetMap online tiles by default**. For full offline operation:

1. Download `.mbtiles` for your region from [data.maptiler.com](https://data.maptiler.com/downloads/) or [openmaptiles.org](https://openmaptiles.org)
2. Rename to `offline_map.mbtiles`
3. Place it in `assets/map/offline_map.mbtiles`
4. Run `flutter pub get` (asset bundling is automatic)

> ⚠️ Git ignores `*.mbtiles` files — do not commit them (can be 100MB+).

---

## Permissions

| Permission | Why |
|-----------|-----|
| `BLUETOOTH_SCAN / CONNECT / ADVERTISE` | Nearby Connections peer discovery |
| `ACCESS_FINE_LOCATION / BACKGROUND` | GPS coordinates in SOS + background geofencing |
| `NEARBY_WIFI_DEVICES` | Wi-Fi Direct high-bandwidth relay (Android 13+) |
| `POST_NOTIFICATIONS` | Foreground service notification + SOS alerts |
| `FOREGROUND_SERVICE_*` | Persistent background mesh + GPS |

---

## GitHub Secrets (for signed release builds)

| Secret | Value |
|--------|-------|
| `KEYSTORE_BASE64` | `base64 android/key.jks` output |
| `KEY_ALIAS` | Your keystore alias |
| `KEY_STORE_PASSWORD` | Keystore password |
| `KEY_PASSWORD` | Key password |

Generate a keystore:
```bash
keytool -genkeypair -v -keystore android/key.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias aegis-key
# Then: base64 android/key.jks | pbcopy  (mac) or clip (windows)
```

---

## Release Workflow

```bash
# Tag a release → triggers CI to build + publish APK to GitHub Releases
git tag v1.0.0
git push origin v1.0.0
```

---

## Known Limitations

- Nearby Connections requires two physical Android devices to test mesh (emulators cannot use BLE/Wi-Fi Direct)
- Map is OSM online tiles by default (see Offline Map section above)
- iOS support is not implemented (Nearby Connections SDK is Android-only at this strategy)

---

## Contributing

1. Fork → feature branch → PR to `develop`
2. Run `flutter analyze` and `flutter test` before opening a PR
3. PRs to `main` require CI green

---

## License

MIT © Aegis Mesh Project
