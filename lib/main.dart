// ============================================================================
//  App Entry Point: main.dart
//  Layer: Presentation
//
//  Bootstrap sequence (optimised for fast first frame):
//  1. Ensure Flutter binding is initialised.
//  2. Open Isar database (fast, synchronous-ish open).
//  3. runApp immediately — UI is responsive from frame 1.
//  4. BackgroundMeshService.initialise() is deferred to post-first-frame
//     so the permission/onboarding UI is fully interactive before the
//     heavy service registration work happens.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import 'data/services/isar_database_service.dart';
import 'data/services/background_mesh_service.dart';
import 'data/repositories/nearby_mesh_repository.dart';
import 'presentation/app.dart';
import 'presentation/providers/mesh_providers.dart';

/// Global logger — accessible app-wide via top-level reference.
final appLogger = Logger(
  printer: PrettyPrinter(methodCount: 2, errorMethodCount: 8, lineLength: 80),
);

/// Application entry point.
Future<void> main() async {
  // Must be called before any async work or plugin access.
  WidgetsFlutterBinding.ensureInitialized();

  appLogger.i('Aegis Mesh: starting up…');

  // ── 1. Open Isar Database ─────────────────────────────────────────────────
  // This is fast (< 100 ms) and must complete before the UI reads data.
  await IsarDatabaseService.open();
  appLogger.i('Aegis Mesh: Isar ready.');

  // ── 2. Construct Mesh Repository ──────────────────────────────────────────
  final meshRepository = NearbyMeshRepository();
  appLogger.i('Aegis Mesh: NearbyMeshRepository ready.');

  // ── 3. Launch App — immediately responsive ────────────────────────────────
  runApp(
    ProviderScope(
      overrides: [
        meshRepositoryProvider.overrideWithValue(meshRepository),
      ],
      child: const AegisMeshApp(),
    ),
  );

  // ── 4. Defer heavy background service init to after first frame ───────────
  // This prevents the 300+ frame freeze caused by FlutterBackgroundService
  // configuration blocking the main thread at startup. The onboarding/splash
  // screen is fully interactive before this runs.
  SchedulerBinding.instance.addPostFrameCallback((_) async {
    try {
      await BackgroundMeshService.initialise();
      appLogger.i('Aegis Mesh: background service initialised.');
    } catch (e) {
      appLogger.e('Aegis Mesh: background service init error (non-fatal): $e');
      // Non-fatal — app still works for SOS recording, mesh, and maps.
      // Service will be re-initialised on next cold start.
    }
  });
}
