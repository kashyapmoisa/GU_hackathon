// ============================================================================
//  Riverpod Providers: SOS Alert Providers
//  Layer: Presentation
//
//  Manages the full SOS state machine:
//    1. [incomingSosAlertProvider]   — latest unacknowledged incoming SOS
//    2. [sosAlertNotifier]           — StateNotifier that merges the incoming
//       mesh stream with the local Isar watch stream
//    3. [sosActionProvider]          — executes TriggerSosUseCase with current location
//    4. [ingestMeshSosProvider]      — wires IngestIncomingSosUseCase to the mesh stream
// ============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/sos_record.dart';
import '../../domain/usecases/ingest_incoming_sos_usecase.dart';
import '../../domain/usecases/trigger_sos_usecase.dart';
import 'core_providers.dart';
import 'location_providers.dart';
import 'mesh_providers.dart';

// ── SOS Alert State ───────────────────────────────────────────────────────────

/// Holds the latest incoming [SOSRecord] alert and whether it's been acknowledged.
class SosAlertState {
  /// The most recently received SOS from a remote peer. Null if none.
  final SOSRecord? latestAlert;

  /// Whether the user has dismissed the current alert.
  final bool isAcknowledged;

  const SosAlertState({
    this.latestAlert,
    this.isAcknowledged = true,
  });

  SosAlertState copyWith({SOSRecord? latestAlert, bool? isAcknowledged}) {
    return SosAlertState(
      latestAlert: latestAlert ?? this.latestAlert,
      isAcknowledged: isAcknowledged ?? this.isAcknowledged,
    );
  }
}

// ── SOS Alert Notifier ────────────────────────────────────────────────────────

/// StateNotifier that manages the incoming SOS alert lifecycle.
///
/// Listens to two sources:
///   1. [incomingSosStreamProvider] — real-time SOS records from the mesh.
///   2. [allSosRecordsProvider] — Isar stream for records received from
///      the background isolate's flush.
///
/// The [IngestIncomingSosUseCase] is called for every incoming mesh record to
/// deduplicate and persist it before updating the UI state.
class SosAlertNotifier extends StateNotifier<SosAlertState> {
  final IngestIncomingSosUseCase _ingest;
  final Logger _log = Logger();

  StreamSubscription<SOSRecord>? _meshSubscription;

  SosAlertNotifier(this._ingest) : super(const SosAlertState());

  /// Subscribes to the mesh incoming stream.
  ///
  /// Called once the EventChannel stream is ready. Pass the stream from
  /// [incomingSosStreamProvider].
  void subscribeTo(Stream<SOSRecord> stream) {
    _meshSubscription?.cancel();
    _meshSubscription = stream.listen(
      _onIncomingRecord,
      onError: (e) => _log.e('SosAlertNotifier: stream error: $e'),
    );
  }

  /// Processes an incoming [record] from the mesh stream.
  ///
  /// Runs [IngestIncomingSosUseCase]:
  ///   - If the record is new → save to Isar + show alert.
  ///   - If duplicate → silently drop (no UI update).
  Future<void> _onIncomingRecord(SOSRecord record) async {
    _log.i('SosAlertNotifier: incoming SOS from ${record.senderDeviceId}');
    final isNew = await _ingest(record);
    if (isNew) {
      state = SosAlertState(
        latestAlert: record,
        isAcknowledged: false,
      );
      _log.i('SosAlertNotifier: new SOS alert set (uuid=${record.uuid})');
    } else {
      _log.d('SosAlertNotifier: duplicate SOS dropped (uuid=${record.uuid})');
    }
  }

  /// Marks the current alert as acknowledged (user dismissed the alert banner).
  void acknowledge() {
    state = state.copyWith(isAcknowledged: true);
  }

  @override
  void dispose() {
    _meshSubscription?.cancel();
    super.dispose();
  }
}

/// Provider for [SosAlertNotifier].
final sosAlertProvider =
    StateNotifierProvider<SosAlertNotifier, SosAlertState>((ref) {
  final ingest = ref.watch(ingestIncomingUseCaseProvider);
  final notifier = SosAlertNotifier(ingest);

  // Wire the mesh incoming SOS stream to the notifier.
  ref.listen<AsyncValue<SOSRecord>>(
    incomingSosStreamProvider,
    (_, next) => next.whenData(notifier._onIncomingRecord),
  );

  return notifier;
});

// ── SOS Trigger Action ────────────────────────────────────────────────────────

/// Async state for the SOS trigger action (sending your own SOS).
class SosTriggerState {
  final bool isTriggering;
  final SOSRecord? lastTriggered;
  final String? errorMessage;

  const SosTriggerState({
    this.isTriggering = false,
    this.lastTriggered,
    this.errorMessage,
  });
}

/// StateNotifier for the SOS trigger action button.
///
/// Prevents double-taps and exposes the result of the trigger (how many
/// peers were reached immediately).
class SosTriggerNotifier extends StateNotifier<SosTriggerState> {
  final TriggerSosUseCase _triggerSos;
  final Ref _ref;
  final Logger _log = Logger();

  SosTriggerNotifier(this._triggerSos, this._ref)
      : super(const SosTriggerState());

  /// Triggers the SOS flow.
  ///
  /// [message]: Optional distress message from the user.
  ///
  /// Fetches the current location from [currentLocationProvider],
  /// then calls [TriggerSosUseCase].
  Future<void> trigger({String message = ''}) async {
    if (state.isTriggering) return; // Debounce double-tap

    state = const SosTriggerState(isTriggering: true);
    _log.w('SosTriggerNotifier: SOS TRIGGERED by user.');

    try {
      // Get current location — use last known if current unavailable.
      final locationState = _ref.read(currentLocationProvider);
      final lat = locationState?.latitude ?? 0.0;
      final lon = locationState?.longitude ?? 0.0;

      final record = await _triggerSos(
        latitude: lat,
        longitude: lon,
        message: message,
      );

      state = SosTriggerState(
        isTriggering: false,
        lastTriggered: record,
      );
      _log.i('SosTriggerNotifier: SOS saved and broadcast. uuid=${record.uuid}');
    } catch (e) {
      _log.e('SosTriggerNotifier: SOS trigger failed: $e');
      state = SosTriggerState(
        isTriggering: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Clears the error state after the user acknowledges it.
  void clearError() => state = const SosTriggerState();
}

/// Provider for [SosTriggerNotifier].
final sosTriggerProvider =
    StateNotifierProvider<SosTriggerNotifier, SosTriggerState>((ref) {
  return SosTriggerNotifier(
    ref.watch(triggerSosUseCaseProvider),
    ref,
  );
});
