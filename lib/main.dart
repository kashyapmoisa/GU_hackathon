// ============================================================================
//  App Entry Point: main.dart  (Phase 3 — background service + full wiring)
//  Layer: Presentation
//
//  Bootstrap sequence:
//  1. Ensure Flutter binding is initialised.
//  2. Open Isar database.
//  3. Initialise BackgroundMeshService (registers the background isolate).
//  4. Inject NearbyMeshRepository via ProviderScope.
//  5. Launch AegisMeshApp — all providers are read-to-go.
// ============================================================================

import 'package:flutter/material.dart';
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
  await IsarDatabaseService.open();
  appLogger.i('Aegis Mesh: Isar ready.');

  // ── 2. Initialise Background Service ─────────────────────────────────────
  // Registers the background isolate entry-point and starts the foreground
  // service notification. Must be called before runApp.
  await BackgroundMeshService.initialise();
  appLogger.i('Aegis Mesh: background service initialised.');

  // ── 3. Construct Mesh Repository ──────────────────────────────────────────
  final meshRepository = NearbyMeshRepository();
  appLogger.i('Aegis Mesh: NearbyMeshRepository ready.');

  // ── 4. Launch App ─────────────────────────────────────────────────────────
  runApp(
    ProviderScope(
      overrides: [
        meshRepositoryProvider.overrideWithValue(meshRepository),
      ],
      child: const AegisMeshApp(),
    ),
  );
}
