import '../models/surface_layout.dart';
import '../services/database_service.dart';

/// Reads and writes a user's arrangement of a customisable widget surface.
///
/// A repository of its own rather than a corner of [PatientRepository]: a layout
/// is not patient data, and surfaces other than the encounter chart will use it.
class SurfaceLayoutRepository {
  final DatabaseService _db;

  SurfaceLayoutRepository(this._db);

  /// Null means the user has never saved an arrangement for this surface, which
  /// the caller must read as "use the role default" rather than "empty".
  Future<SurfaceLayout?> get(String surfaceKey) => _db.getSurfaceLayout(surfaceKey);

  Future<void> save(SurfaceLayout layout) => _db.upsertSurfaceLayout(layout);

  /// Forgets the arrangement so the role default applies again — including any
  /// later improvement to that default, which is why this deletes rather than
  /// writing a copy.
  Future<void> reset(String surfaceKey) => _db.deleteSurfaceLayout(surfaceKey);
}
