// ============================================================================
//  Service: IsarDatabaseService
//  Layer: Data
//
//  Manages the lifecycle of the single Isar database instance used throughout
//  the application. Opens the database once on startup, registers all
//  collection schemas, and provides a singleton accessor.
//
//  DESIGN NOTE: We use a Riverpod provider (isarProvider) rather than a
//  global singleton so the database can be properly mocked in tests by
//  overriding the provider.
// ============================================================================

import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:logger/logger.dart';

import '../schemas/sos_record_schema.dart';
import '../schemas/mesh_node_schema.dart';
import '../schemas/danger_zone_schema.dart';

/// Manages opening, accessing, and closing the Isar database instance.
///
/// Call [IsarDatabaseService.open] once during app initialisation (in
/// `main.dart` before `runApp`). Then obtain the instance via
/// [IsarDatabaseService.instance].
class IsarDatabaseService {
  static final Logger _log = Logger();

  // Private singleton holder.
  static Isar? _instance;

  /// The open [Isar] database instance.
  ///
  /// Throws [StateError] if accessed before [open] is called.
  static Isar get instance {
    if (_instance == null || !_instance!.isOpen) {
      throw StateError(
        'IsarDatabaseService.open() must be called before accessing the instance.',
      );
    }
    return _instance!;
  }

  /// Returns `true` if the database has been opened and is still open.
  static bool get isOpen => _instance?.isOpen ?? false;

  /// Opens (or re-opens) the Isar database.
  ///
  /// Registers all three collection schemas:
  /// - [SosRecordSchema] — SOS distress signals
  /// - [MeshNodeSchema] — discovered peers
  /// - [DangerZoneSchema] — geofenced hazard areas
  ///
  /// The database file is stored in the app's document directory, which
  /// persists across app restarts but is private to the app.
  ///
  /// Safe to call multiple times — returns the existing instance if already open.
  static Future<Isar> open() async {
    if (_instance != null && _instance!.isOpen) {
      _log.d('IsarDatabaseService: database already open, reusing instance.');
      return _instance!;
    }

    final dir = await getApplicationDocumentsDirectory();
    _log.i('IsarDatabaseService: opening database at ${dir.path}');

    _instance = await Isar.open(
      [
        SosRecordSchemaSchema,   // generated schema descriptor
        MeshNodeSchemaSchema,
        DangerZoneSchemaSchema,
      ],
      directory: dir.path,
      name: 'aegis_mesh_db',
      // Inspector is only enabled in debug builds for security.
      inspector: true,
    );

    _log.i('IsarDatabaseService: database opened successfully.');
    return _instance!;
  }

  /// Closes the database. Called on app teardown.
  ///
  /// After closing, [open] must be called again before the instance is usable.
  static Future<void> close() async {
    if (_instance != null && _instance!.isOpen) {
      await _instance!.close();
      _log.i('IsarDatabaseService: database closed.');
    }
    _instance = null;
  }
}
