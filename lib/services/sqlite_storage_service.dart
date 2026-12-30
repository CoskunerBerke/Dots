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
/// - Universal SQLite 3.8+ SQL (compatible with Android API 21–36 and iOS 12–26;
///   no SQLite 3.24+ `ON CONFLICT ... DO UPDATE` syntax!)
/// - Schema v1 with singleton `app_state` (`id = 1`) and `level_records` tables
/// - WAL journal mode when supported for crash-safe atomic durability
/// - Automatic transactional one-time migration from v1 `SharedPreferences`
///   (transient read errors propagate and retry cleanly instead of disabling migration)
/// - Strictly serialized operation queue preventing concurrent write races
/// - Isolated corruption handling so malformed `in_progress_path_json` or
///   negative values never wipe unlocked levels or completion records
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

    // Only cache `_db` AFTER one-time migration completes cleanly; close `db`
    // on failure so transient read errors never leave an unmigrated handle.
    try {
      await _runOneTimeLegacyMigrationIfNeeded(db);
      _db = db;
      return db;
    } catch (_) {
      try {
        await db.close();
      } catch (_) {}
      rethrow;
    }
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
    if (rows.isNotEmpty && rows.first['migrated_from_prefs'] == 1) {
      return;
    }

    // Propagate transient prefs read errors rather than swallowing as null, so
    // `migrated_from_prefs = 1` is never permanently committed without reading v1.
    final legacy = await _legacyReader();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    await db.transaction((txn) async {
      // Recheck flag inside the transaction for strict atomicity.
      final txnRows = await txn.query(
        _tableAppState,
        columns: const <String>['migrated_from_prefs'],
        where: 'id = 1',
        limit: 1,
      );
      if (txnRows.isNotEmpty && txnRows.first['migrated_from_prefs'] == 1) {
        return;
      }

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
          await _upsertLevelRecord(
            txn,
            levelNumber: levelNum,
            completed: legacy.completedLevels.contains(levelNum),
            bestTime: legacy.bestTimesSeconds[levelNum],
            bestHints: null,
            nowMs: nowMs,
            incrementPlayCountOnWin: false,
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

  /// Universal SQLite 3.8+ transactional upsert compatible with Android API 21+.
  Future<void> _upsertLevelRecord(
    sqflite.Transaction txn, {
    required int levelNumber,
    required bool completed,
    required int? bestTime,
    required int? bestHints,
    required int nowMs,
    required bool incrementPlayCountOnWin,
  }) async {
    final safeBestTime = bestTime != null && bestTime >= 0 ? bestTime : null;
    final safeBestHints = bestHints != null && bestHints >= 0 ? bestHints : null;

    final existingRows = await txn.query(
      _tableLevelRecords,
      where: 'level_number = ?',
      whereArgs: <Object?>[levelNumber],
      limit: 1,
    );

    if (existingRows.isEmpty) {
      await txn.insert(_tableLevelRecords, <String, Object?>{
        'level_number': levelNumber,
        'completed': completed ? 1 : 0,
        'best_time_seconds': safeBestTime,
        'best_hints_used': safeBestHints,
        'play_count': 1,
        'completed_at_ms': completed ? nowMs : null,
      });
      return;
    }

    final existing = existingRows.first;
    final prevCompleted = existing['completed'] == 1;
    final mergedCompleted = prevCompleted || completed;

    // Repair any corrupt negative values before taking min().
    final rawPrevTime = existing['best_time_seconds'];
    final int? prevTime =
        rawPrevTime is int && rawPrevTime >= 0 ? rawPrevTime : null;
    final int? mergedTime = prevTime == null
        ? safeBestTime
        : safeBestTime == null
            ? prevTime
            : math.min(prevTime, safeBestTime);

    final rawPrevHints = existing['best_hints_used'];
    final int? prevHints =
        rawPrevHints is int && rawPrevHints >= 0 ? rawPrevHints : null;
    final int? mergedHints = prevHints == null
        ? safeBestHints
        : safeBestHints == null
            ? prevHints
            : math.min(prevHints, safeBestHints);

    final rawPrevPlayCount = existing['play_count'];
    final prevPlayCount =
        rawPrevPlayCount is int && rawPrevPlayCount >= 1 ? rawPrevPlayCount : 1;
    final nextPlayCount =
        incrementPlayCountOnWin && completed ? prevPlayCount + 1 : prevPlayCount;

    final rawCompletedAt = existing['completed_at_ms'];
    final mergedCompletedAt = rawCompletedAt is int && rawCompletedAt > 0
        ? rawCompletedAt
        : (mergedCompleted ? nowMs : null);

    await txn.update(
      _tableLevelRecords,
      <String, Object?>{
        'completed': mergedCompleted ? 1 : 0,
        'best_time_seconds': mergedTime,
        'best_hints_used': mergedHints,
        'play_count': nextPlayCount,
        'completed_at_ms': mergedCompletedAt,
      },
      where: 'level_number = ?',
      whereArgs: <Object?>[levelNumber],
    );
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

          await _upsertLevelRecord(
            txn,
            levelNumber: levelNum,
            completed: isCompleted,
            bestTime: bestTime,
            bestHints: bestHints,
            nowMs: nowMs,
            // Only increment play_count on genuine post-sync record changes,
            // not when flushing an unprimed full snapshot before loadProgress().
            incrementPlayCountOnWin: _hasSyncedRecordsCache,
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
