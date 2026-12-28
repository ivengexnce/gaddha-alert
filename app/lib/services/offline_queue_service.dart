import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/queued_report.dart';
import 'api_client.dart';

/// Persistent SQLite offline queue ensuring idempotent UUIDv4 report retries.
/// Version 2 safely adds road_name_hint, blur_status, local_image_path, server_road_class.
class OfflineQueueService {
  Database? _db;

  Future<Database> _open() async {
    if (_db != null) return _db!;
    final dbPath = p.join(await getDatabasesPath(), 'gaddha_alert_queue.db');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE queued_reports (
            report_id TEXT PRIMARY KEY,
            device_id TEXT NOT NULL,
            captured_at TEXT NOT NULL,
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            gps_accuracy_m REAL NOT NULL,
            heading_deg REAL,
            speed_kmph REAL,
            confidence REAL NOT NULL,
            depth_estimate_cm REAL,
            source TEXT NOT NULL,
            road_name_hint TEXT,
            blur_status TEXT NOT NULL DEFAULT 'no_image',
            local_image_path TEXT,
            sync_state TEXT NOT NULL,
            last_error TEXT,
            server_pothole_id TEXT,
            server_status TEXT,
            server_road_class TEXT,
            is_sample INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) {
          for (final stmt in const [
            'ALTER TABLE queued_reports ADD COLUMN road_name_hint TEXT',
            "ALTER TABLE queued_reports ADD COLUMN blur_status TEXT NOT NULL DEFAULT 'no_image'",
            'ALTER TABLE queued_reports ADD COLUMN local_image_path TEXT',
            'ALTER TABLE queued_reports ADD COLUMN server_road_class TEXT',
          ]) {
            try {
              await db.execute(stmt);
            } catch (_) {
              // Column already exists
            }
          }
        }
      },
    );
    return _db!;
  }

  Future<void> enqueue(QueuedReport report) async {
    final db = await _open();
    await db.insert(
      'queued_reports',
      report.toDbRow(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<QueuedReport>> listAll() async {
    final db = await _open();
    final rows = await db.query(
      'queued_reports',
      orderBy: 'captured_at DESC',
    );
    return rows.map(QueuedReport.fromDbRow).toList();
  }

  Future<void> deleteById(String reportId) async {
    final db = await _open();
    await db.delete(
      'queued_reports',
      where: 'report_id = ?',
      whereArgs: [reportId],
    );
  }

  Future<int> syncPending(ApiClient client) async {
    final db = await _open();
    final rows = await db.query(
      'queued_reports',
      where: 'sync_state IN (?, ?)',
      whereArgs: [SyncState.queued.name, SyncState.failed.name],
      orderBy: 'captured_at ASC',
    );
    var syncedCount = 0;

    for (final row in rows) {
      final item = QueuedReport.fromDbRow(row);
      try {
        final res = await client.submitReport(item);
        await db.update(
          'queued_reports',
          {
            'sync_state': SyncState.synced.name,
            'last_error': null,
            'server_pothole_id': res['pothole_id'] as String?,
            'server_status': res['status'] as String?,
            'server_road_class': res['road_class'] as String?,
          },
          where: 'report_id = ?',
          whereArgs: [item.reportId],
        );
        syncedCount++;
      } catch (e) {
        await db.update(
          'queued_reports',
          {
            'sync_state': SyncState.failed.name,
            'last_error': e.toString(),
          },
          where: 'report_id = ?',
          whereArgs: [item.reportId],
        );
      }
    }
    return syncedCount;
  }
}
