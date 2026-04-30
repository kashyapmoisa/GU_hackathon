// ============================================================================
//  Repository Implementation: IsarSosRepository
//  Layer: Data
//
//  Concrete implementation of [SosRepository] backed by Isar. All DB
//  operations run in Isar's high-performance native isolate automatically.
//
//  Mapping between domain entities (SOSRecord) and Isar schemas
//  (SosRecordSchema) is handled by private extension methods at the bottom
//  of this file to keep the main class clean.
// ============================================================================

import 'package:isar/isar.dart';
import 'package:logger/logger.dart';

import '../../domain/entities/sos_record.dart';
import '../../domain/repositories/sos_repository.dart';
import '../schemas/sos_record_schema.dart';
import '../services/isar_database_service.dart';

/// Isar-backed implementation of [SosRepository].
///
/// All write operations use Isar transactions for ACID guarantees.
/// All read operations use Isar's synchronous query API (runs on a dedicated
/// read isolate — non-blocking to the Flutter UI thread).
class IsarSosRepository implements SosRepository {
  final Logger _log = Logger();

  /// Convenience getter for the collection.
  IsarCollection<SosRecordSchema> get _collection =>
      IsarDatabaseService.instance.sosRecordSchemas;

  // ── Write Operations ─────────────────────────────────────────────────────

  @override
  Future<int> saveRecord(SOSRecord record) async {
    _log.d('IsarSosRepository: saving record ${record.uuid}');
    final schema = record.toSchema();
    await IsarDatabaseService.instance.writeTxn(() async {
      await _collection.put(schema);
    });
    return schema.id;
  }

  @override
  Future<void> updateRecord(SOSRecord record) async {
    _log.d('IsarSosRepository: updating record ${record.uuid}');
    // Fetch the existing schema to preserve the Isar integer id.
    final existing = await _collection
        .where()
        .uuidEqualTo(record.uuid)
        .findFirst();

    if (existing == null) {
      throw RecordNotFoundException(record.uuid);
    }

    // Apply updates while keeping the same Isar id.
    final updated = record.toSchema()..id = existing.id;

    await IsarDatabaseService.instance.writeTxn(() async {
      await _collection.put(updated);
    });
  }

  @override
  Future<void> deleteRecord(String uuid) async {
    _log.d('IsarSosRepository: deleting record $uuid');
    await IsarDatabaseService.instance.writeTxn(() async {
      await _collection.where().uuidEqualTo(uuid).deleteAll();
    });
  }

  // ── Read Operations ──────────────────────────────────────────────────────

  @override
  Future<List<SOSRecord>> getAllRecords() async {
    final schemas = await _collection
        .where()
        .sortByTimestampDesc()
        .findAll();
    return schemas.map((s) => s.toDomain()).toList();
  }

  @override
  Future<List<SOSRecord>> getPendingRecords() async {
    final schemas = await _collection
        .where()
        .filter()
        .statusEqualTo(SOSStatusIsar.pending)
        .sortByTimestamp()
        .findAll();
    return schemas.map((s) => s.toDomain()).toList();
  }

  @override
  Future<SOSRecord?> getRecordByUuid(String uuid) async {
    final schema = await _collection
        .where()
        .uuidEqualTo(uuid)
        .findFirst();
    return schema?.toDomain();
  }

  // ── Reactive Streams ─────────────────────────────────────────────────────

  @override
  Stream<List<SOSRecord>> watchAllRecords() {
    return _collection
        .where()
        .sortByTimestampDesc()
        .watch(fireImmediately: true)
        .map((schemas) => schemas.map((s) => s.toDomain()).toList());
  }

  @override
  Stream<int> watchPendingCount() {
    return _collection
        .where()
        .filter()
        .statusEqualTo(SOSStatusIsar.pending)
        .watch(fireImmediately: true)
        .map((schemas) => schemas.length);
  }
}

// ============================================================================
//  Mapping Extensions (private to this file)
//  Keeps the main repository class clean and mapping logic testable.
// ============================================================================

extension _SosRecordToSchema on SOSRecord {
  /// Converts a domain [SOSRecord] to its Isar schema counterpart.
  SosRecordSchema toSchema() {
    return SosRecordSchema()
      ..uuid = uuid
      ..latitude = latitude
      ..longitude = longitude
      ..timestamp = timestamp
      ..hopCount = hopCount
      ..status = _mapStatusToIsar(status)
      ..senderDeviceId = senderDeviceId
      ..message = message;
  }

  SOSStatusIsar _mapStatusToIsar(SOSStatus status) {
    switch (status) {
      case SOSStatus.pending:
        return SOSStatusIsar.pending;
      case SOSStatus.synced:
        return SOSStatusIsar.synced;
      case SOSStatus.resolved:
        return SOSStatusIsar.resolved;
    }
  }
}

extension _SosSchemaToRecord on SosRecordSchema {
  /// Converts an Isar schema row back to the domain [SOSRecord].
  SOSRecord toDomain() {
    return SOSRecord(
      uuid: uuid,
      latitude: latitude,
      longitude: longitude,
      timestamp: timestamp,
      hopCount: hopCount,
      status: _mapStatusToDomain(status),
      senderDeviceId: senderDeviceId,
      message: message,
    );
  }

  SOSStatus _mapStatusToDomain(SOSStatusIsar status) {
    switch (status) {
      case SOSStatusIsar.pending:
        return SOSStatus.pending;
      case SOSStatusIsar.synced:
        return SOSStatus.synced;
      case SOSStatusIsar.resolved:
        return SOSStatus.resolved;
    }
  }
}
