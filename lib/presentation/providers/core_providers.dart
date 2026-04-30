// ============================================================================
//  Riverpod Providers: Core Providers
//  Layer: Presentation / Data bridge
//
//  This file declares the foundational Riverpod providers that wire together
//  the Data and Domain layers. All providers in the app ultimately depend on
//  one of these root providers.
//
//  PROVIDER HIERARCHY:
//    isarProvider
//      └── sosRepositoryProvider
//            ├── allSosRecordsProvider (stream)
//            ├── pendingSosCountProvider (stream)
//            ├── triggerSosProvider (use-case)
//            └── flushPendingProvider (use-case)
//
//    meshRepositoryProvider
//      ├── meshNodesProvider (stream)
//      └── incomingSosStreamProvider (stream)
// ============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';

import '../../data/services/isar_database_service.dart';
import '../../data/repositories/isar_sos_repository.dart';
import '../../domain/entities/sos_record.dart';
import '../../domain/repositories/sos_repository.dart';
import '../../domain/usecases/trigger_sos_usecase.dart';
import '../../domain/usecases/flush_pending_sos_usecase.dart';
import '../../domain/usecases/ingest_incoming_sos_usecase.dart';
import 'mesh_providers.dart';

// ── Database Provider ─────────────────────────────────────────────────────────

/// Provides the open [Isar] database instance.
///
/// This is a [FutureProvider] because opening the database is asynchronous.
/// All repository providers depend on this and will be in a loading state
/// until the database is open.
///
/// In tests, override this provider with an in-memory Isar instance.
final isarProvider = FutureProvider<Isar>((ref) async {
  final isar = await IsarDatabaseService.open();

  // Register cleanup to close the database when the provider is disposed.
  // In practice this runs when the app is terminated.
  ref.onDispose(() => IsarDatabaseService.close());

  return isar;
});

// ── Repository Providers ──────────────────────────────────────────────────────

/// Provides the concrete [SosRepository] implementation.
///
/// Returns null while the database is still initialising.
/// Use [sosRepositoryProvider.when] to handle the loading state.
final sosRepositoryProvider = Provider<SosRepository>((ref) {
  // Watch the isar provider — if the DB is not ready, throw so the
  // parent widget can show a loading screen.
  ref.watch(isarProvider).requireValue;
  return IsarSosRepository();
});

// ── Stream Providers (Reactive UI) ────────────────────────────────────────────

/// Streams the full list of [SOSRecord]s sorted by timestamp descending.
///
/// The SOS Dashboard feed listens to this provider and rebuilds automatically
/// whenever a record is added or updated.
final allSosRecordsProvider = StreamProvider<List<SOSRecord>>((ref) {
  final repo = ref.watch(sosRepositoryProvider);
  return repo.watchAllRecords();
});

/// Streams the count of [SOSStatus.pending] records (outbox queue depth).
///
/// The status bar badge listens to this to show "X unsent" to the user.
final pendingSosCountProvider = StreamProvider<int>((ref) {
  final repo = ref.watch(sosRepositoryProvider);
  return repo.watchPendingCount();
});

// ── Use Case Providers ────────────────────────────────────────────────────────

/// Provides the [TriggerSosUseCase].
///
/// The SOS button calls `ref.read(triggerSosUseCaseProvider).call(...)`.
final triggerSosUseCaseProvider = Provider<TriggerSosUseCase>((ref) {
  final sosRepo = ref.watch(sosRepositoryProvider);
  return TriggerSosUseCase(
    sosRepository: sosRepo,
    meshRepository: ref.watch(meshRepositoryProvider),
  );
});

/// Provides the [FlushPendingSosUseCase].
final flushPendingUseCaseProvider = Provider<FlushPendingSosUseCase>((ref) {
  return FlushPendingSosUseCase(
    sosRepository: ref.watch(sosRepositoryProvider),
    meshRepository: ref.watch(meshRepositoryProvider),
  );
});

/// Provides the [IngestIncomingSosUseCase].
final ingestIncomingUseCaseProvider = Provider<IngestIncomingSosUseCase>((ref) {
  return IngestIncomingSosUseCase(
    sosRepository: ref.watch(sosRepositoryProvider),
  );
});
