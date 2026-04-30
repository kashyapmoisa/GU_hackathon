// Updated main.dart — Phase 2
// Replaces StubMeshRepository with NearbyMeshRepository
// and adds incoming SOS ingestion from the mesh stream.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import 'data/services/isar_database_service.dart';
import 'data/repositories/nearby_mesh_repository.dart';
import 'presentation/app.dart';
import 'presentation/providers/mesh_providers.dart';

/// Global logger instance. Accessible application-wide.
final appLogger = Logger(
  printer: PrettyPrinter(methodCount: 2, errorMethodCount: 8, lineLength: 80),
);

/// Application entry point.
///
/// Phase 2 update: injects [NearbyMeshRepository] instead of the stub.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  appLogger.i('Aegis Mesh: starting up (Phase 2 — Kotlin Native Bridge active).');

  // ── Open Database ──────────────────────────────────────────────────────────
  await IsarDatabaseService.open();
  appLogger.i('Aegis Mesh: Isar database ready.');

  // ── Initialise Real Mesh Repository ───────────────────────────────────────
  // NearbyMeshRepository bridges to the Kotlin MeshService via MethodChannel.
  // The mesh is started explicitly via the MethodChannel "startMesh" call,
  // triggered when the user completes the permission onboarding flow.
  final meshRepository = NearbyMeshRepository();
  appLogger.i('Aegis Mesh: NearbyMeshRepository initialised.');

  // ── Launch App ──────────────────────────────────────────────────────────
  runApp(
    ProviderScope(
      overrides: [
        // Inject the real Nearby Connections mesh repository.
        meshRepositoryProvider.overrideWithValue(meshRepository),
      ],
      child: const AegisMeshApp(),
    ),
  );
}
