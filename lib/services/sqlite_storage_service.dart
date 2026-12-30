import 'dart:async';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

import '../models/puzzle_models.dart';
import 'storage_service.dart';

/// ACID SQLite persistence implementation (`nokto.db`) for iOS, Android, and
/// desktop platforms.
///
/// Features:
/// - Schema v1 with singleton `app_state` (`id = 1`) and `level_records` tables
/// - WAL journal mode when supported for crash-safe atomic durability
/// - Automatic transactional one-time migration from v1 `SharedPreferences`
/// - Strictly serialized operation queue preventing concurrent write races
/// - Isolated corruption handling so a malformed `in_progress_path_json` never
///   wipes unlocked levels or completion records
class SqliteStorageService implements StorageService {
  SqliteStorageService({
    sqflite.DatabaseFactory? databaseFactory,
    String? databasePath,
    Future<LegacyV1Progress?> Function()? legacyReader,
  })  : _databaseFactory = databaseFactory ?? sqflite.databaseFactory,
        _explicitPath = databasePath,
        _legacyReader =
            legacyReader ?? SharedPreferencesStorageService.readLegacyV1FromPrefs;

  static const String databaseFileName = 'nokto.db';
  static const int schemaVersion = 1;

  static const String _tableAppState = 'app_state';
  static const String _tableLevelRecords = 'level_records';

  final sqflite.DatabaseFactory _databaseFactory;
  final String? _explicitPath;
  final Future<LegacyV1Progress?> Function() _legacyReader;

  sqflite.Database? _db;
  Future<void> _opTail = Future<void>.value();

  // Delta cache so frequent mid-level saves only update `app_state` (1 row)
  // rather than re-upserting hundreds of unchanged `level_records` rows.
  bool _hasSyncedRecordsCache = false;
  final Set<int> _cachedCompleted = <int>{};
  final Map<int, int> _cachedBestTimes = <int, int>{};
  final Map<int, int> _cachedBestHints = <int, int>{};

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opTail = _opTail.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    });
    return completer.future;
  }

  Future<sqflite.Database> _openDatabase() async {
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return existing;
    }

    final dbPath = _explicitPath ??
        p.join(await _databaseFactory.getDatabasesPath(), databaseFileName);

    final db = await _databaseFactory.openDatabase(
      dbPath,
      options: sqflite.OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (database) async {
          try {
            await database.rawQuery('PRAGMA journal_mode=WAL;');
          } catch (_) {
            // In-memory or platform engines that disallow WAL fall back safely.
          }
          try {
            await database.execute('PRAGMA foreign_keys = ON;');
          } catch (_) {}
        },
        onCreate: (database, version) async {
          await _createSchema(database);
        },
        onOpen: (database) async {
          await _createSchema(database);
        },
      ),
    );

    _db = db;
    await _runOneTimeLegacyMigrationIfNeeded(db);
    return db;
  }

  Future<void> _createSchema(sqflite.Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_tableAppState (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        current_level INTEGER NOT NULL DEFAULT 1,
        highest_unlocked_level INTEGER NOT NULL DEFAULT 1,
        in_progress_level INTEGER,
        in_progress_path_json TEXT,
        in_progress_elapsed_seconds INTEGER NOT NULL DEFAULT 0,
        in_progress_hints_used INTEGER NOT NULL DEFAULT 0,
        sound_enabled INTEGER NOT NULL DEFAULT 1,
        haptics_enabled INTEGER NOT NULL DEFAULT 1,
        migrated_from_prefs INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_tableLevelRecords (
        level_number INTEGER PRIMARY KEY,
        completed INTEGER NOT NULL DEFAULT 0,
        best_time_seconds INTEGER,
        best_hints_used INTEGER,
        play_count INTEGER NOT NULL DEFAULT 1,
        completed_at_ms INTEGER
      )
    ''');

    await db.execute(
      'INSERT OR IGNORE INTO $_tableAppState (id) VALUES (1)',
    );
  }

  Future<void> _runOneTimeLegacyMigrationIfNeeded(sqflite.Database db) async {
    final rows = await db.query(
      _tableAppState,
      columns: const <String>['migrated_from_prefs'],
      where: 'id = 1',
      limit: 1,
    );
    final migrated = rows.isNotEmpty && (rows.first['migrated_from_prefs'] == 1);
    if (migrated) {
      return;
    }

    LegacyV1Progress? legacy;
    try {
      legacy = await _legacyReader();
    } catch (_) {
      legacy = null;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      if (legacy != null && legacy.hasAnyData) {
        var highestUnlocked = 1;
        for (final levelNum in legacy.completedLevels) {
          if (levelNum >= 1 && levelNum <= LevelProgress.defaultTotalLevels) {
            highestUnlocked = math.max(
              highestUnlocked,
              math.min(LevelProgress.defaultTotalLevels, levelNum + 1),
            );
          }
        }

        await txn.update(
          _tableAppState,
          <String, Object?>{
            'current_level': highestUnlocked,
            'highest_unlocked_level': highestUnlocked,
            'sound_enabled': legacy.soundEnabled ? 1 : 0,
            'haptics_enabled': legacy.hapticsEnabled ? 1 : 0,
            'migrated_from_prefs': 1,
          },
          where: 'id = 1',
        );

        final allLegacyLevels = <int>{
          ...legacy.completedLevels,
          ...legacy.bestTimesSeconds.keys,
        };
        for (final levelNum in allLegacyLevels) {
          if (levelNum < 1) continue;
          final isCompleted = legacy.completedLevels.contains(levelNum);
          final bestTime = legacy.bestTimesSeconds[levelNum];
          await txn.rawInsert(
            '''
            INSERT INTO $_tableLevelRecords (
              level_number, completed, best_time_seconds, best_hints_used, play_count, completed_at_ms
            ) VALUES (?, ?, ?, NULL, 1, ?)
            ON CONFLICT(level_number) DO UPDATE SET
              completed = MAX(completed, excluded.completed),
              best_time_seconds = CASE
                WHEN best_time_seconds IS NULL THEN excluded.best_time_seconds
                WHEN excluded.best_time_seconds IS NULL THEN best_time_seconds
                ELSE MIN(best_time_seconds, excluded.best_time_seconds)
              END,
              completed_at_ms = COALESCE(completed_at_ms, excluded.completed_at_ms)
            ''',
            <Object?>[
              levelNum,
              isCompleted ? 1 : 0,
              bestTime,
              isCompleted ? nowMs : null,
            ],
          );
        }
      } else {
        await txn.update(
          _tableAppState,
          const <String, Object?>{'migrated_from_prefs': 1},
          where: 'id = 1',
        );
      }
    });
  }

  @override
  Future<LevelProgress> loadProgress() {
    return _enqueue<LevelProgress>(() async {
      final db = await _openDatabase();

      final stateRows = await db.query(
        _tableAppState,
        where: 'id = 1',
        limit: 1,
      );
      final recordRows = await db.query(_tableLevelRecords);

      var currentLevel = 1;
      var highestUnlocked = 1;
      var soundEnabled = true;
      var hapticsEnabled = true;
      InProgressSnapshot? inProgress;

      if (stateRows.isNotEmpty) {
        final row = stateRows.first;
        final rawCurrent = row['current_level'];
        if (rawCurrent is int && rawCurrent >= 1) {
          currentLevel = rawCurrent;
        }
        final rawHighest = row['highest_unlocked_level'];
        if (rawHighest is int && rawHighest >= 1) {
          highestUnlocked = rawHighest;
        }
        final rawSound = row['sound_enabled'];
        if (rawSound is int) {
          soundEnabled = rawSound != 0;
        }
        final rawHaptics = row['haptics_enabled'];
        if (rawHaptics is int) {
          hapticsEnabled = rawHaptics != 0;
        }

        // Isolated decode of mid-level snapshot so corrupt JSON never affects
        // unlocked levels, completion records, or settings.
        final rawIpLevel = row['in_progress_level'];
        final rawIpPath = row['in_progress_path_json'];
        final rawIpElapsed = row['in_progress_elapsed_seconds'];
        final rawIpHints = row['in_progress_hints_used'];
        if (rawIpLevel is int &&
            rawIpLevel >= 1 &&
            rawIpPath is String &&
            rawIpPath.isNotEmpty) {
          final parsedPath = InProgressSnapshot.decodePathJson(rawIpPath);
          final elapsed =
              rawIpElapsed is int && rawIpElapsed >= 0 ? rawIpElapsed : 0;
          final hints = rawIpHints is int && rawIpHints >= 0 ? rawIpHints : 0;
          if (parsedPath != null && parsedPath.isNotEmpty) {
            inProgress = InProgressSnapshot(
              levelNumber: rawIpLevel,
              path: parsedPath,
              elapsedSeconds: elapsed,
              hintsUsed: hints,
            );
          }
        }
      }

      final completedLevels = <int>{};
      final bestTimesSeconds = <int, int>{};
      final bestHintsUsed = <int, int>{};

      for (final row in recordRows) {
        final levelNum = row['level_number'];
        if (levelNum is! int || levelNum < 1) {
          continue;
        }
        if (row['completed'] == 1) {
          completedLevels.add(levelNum);
        }
        final bestTime = row['best_time_seconds'];
        if (bestTime is int && bestTime >= 0) {
          bestTimesSeconds[levelNum] = bestTime;
        }
        final bestHints = row['best_hints_used'];
        if (bestHints is int && bestHints >= 0) {
          bestHintsUsed[levelNum] = bestHints;
        }
      }

      _cachedCompleted
        ..clear()
        ..addAll(completedLevels);
      _cachedBestTimes
        ..clear()
        ..addAll(bestTimesSeconds);
      _cachedBestHints
        ..clear()
        ..addAll(bestHintsUsed);
      _hasSyncedRecordsCache = true;

      return LevelProgress(
        currentLevel: currentLevel,
        highestUnlockedLevel: highestUnlocked,
        completedLevels: completedLevels,
        bestTimesSeconds: bestTimesSeconds,
        bestHintsUsed: bestHintsUsed,
        inProgress: inProgress,
        soundEnabled: soundEnabled,
        hapticsEnabled: hapticsEnabled,
      );
    });
  }

  @override
  Future<void> saveProgress(LevelProgress progress) {
    return _enqueue<void>(() async {
      final db = await _openDatabase();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final snap = progress.inProgress;

      await db.transaction((txn) async {
        await txn.insert(
          _tableAppState,
          <String, Object?>{
            'id': 1,
            'current_level': progress.currentLevel,
            'highest_unlocked_level': progress.highestUnlockedLevel,
            'in_progress_level': snap?.levelNumber,
            'in_progress_path_json': snap?.encodePathJson(),
            'in_progress_elapsed_seconds': snap?.elapsedSeconds ?? 0,
            'in_progress_hints_used': snap?.hintsUsed ?? 0,
            'sound_enabled': progress.soundEnabled ? 1 : 0,
            'haptics_enabled': progress.hapticsEnabled ? 1 : 0,
            'migrated_from_prefs': 1,
          },
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );

        final allLevelNumbers = <int>{
          ...progress.completedLevels,
          ...progress.bestTimesSeconds.keys,
          ...progress.bestHintsUsed.keys,
        };

        for (final levelNum in allLevelNumbers) {
          if (levelNum < 1) continue;
          final isCompleted = progress.completedLevels.contains(levelNum);
          final bestTime = progress.bestTimesSeconds[levelNum];
          final bestHints = progress.bestHintsUsed[levelNum];

          if (_hasSyncedRecordsCache &&
              _cachedCompleted.contains(levelNum) == isCompleted &&
              _cachedBestTimes[levelNum] == bestTime &&
              _cachedBestHints[levelNum] == bestHints) {
            continue;
          }

          await txn.rawInsert(
            '''
            INSERT INTO $_tableLevelRecords (
              level_number, completed, best_time_seconds, best_hints_used, play_count, completed_at_ms
            ) VALUES (?, ?, ?, ?, 1, ?)
            ON CONFLICT(level_number) DO UPDATE SET
              completed = MAX(completed, excluded.completed),
              best_time_seconds = CASE
                WHEN best_time_seconds IS NULL THEN excluded.best_time_seconds
                WHEN excluded.best_time_seconds IS NULL THEN best_time_seconds
                ELSE MIN(best_time_seconds, excluded.best_time_seconds)
              END,
              best_hints_used = CASE
                WHEN best_hints_used IS NULL THEN excluded.best_hints_used
                WHEN excluded.best_hints_used IS NULL THEN best_hints_used
                ELSE MIN(best_hints_used, excluded.best_hints_used)
              END,
              play_count = CASE
                WHEN excluded.completed = 1 THEN play_count + 1
                ELSE play_count
              END,
              completed_at_ms = COALESCE(completed_at_ms, excluded.completed_at_ms)
            ''',
            <Object?>[
              levelNum,
              isCompleted ? 1 : 0,
              bestTime,
              bestHints,
              isCompleted ? nowMs : null,
            ],
          );
        }
      });

      _cachedCompleted
        ..clear()
        ..addAll(progress.completedLevels);
      _cachedBestTimes
        ..clear()
        ..addAll(progress.bestTimesSeconds);
      _cachedBestHints
        ..clear()
        ..addAll(progress.bestHintsUsed);
      _hasSyncedRecordsCache = true;
    });
  }

  @override
  Future<void> clear() {
    return _enqueue<void>(() async {
      final db = await _openDatabase();
      await db.transaction((txn) async {
        await txn.delete(_tableLevelRecords);
        await txn.insert(
          _tableAppState,
          const <String, Object?>{
            'id': 1,
            'current_level': 1,
            'highest_unlocked_level': 1,
            'in_progress_level': null,
            'in_progress_path_json': null,
            'in_progress_elapsed_seconds': 0,
            'in_progress_hints_used': 0,
            'sound_enabled': 1,
            'haptics_enabled': 1,
            'migrated_from_prefs': 1,
          },
          conflictAlgorithm: sqflite.ConflictAlgorithm.replace,
        );
      });
      _cachedCompleted.clear();
      _cachedBestTimes.clear();
      _cachedBestHints.clear();
      _hasSyncedRecordsCache = true;
    });
  }

  @override
  Future<void> close() {
    return _enqueue<void>(() async {
      final db = _db;
      _db = null;
      _cachedCompleted.clear();
      _cachedBestTimes.clear();
      _cachedBestHints.clear();
      _hasSyncedRecordsCache = false;
      if (db != null && db.isOpen) {
        await db.close();
      }
    });
  }
}
