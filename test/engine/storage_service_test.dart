import 'dart:io';

import 'package:dots/engine/game_controller.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/sqlite_storage_service.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_levels.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('StorageService (InMemory, SharedPreferences, and ACID SQLite)', () {
    test('InMemoryStorageService saves, loads, and clears progress', () async {
      final storage = InMemoryStorageService();
      final initial = await storage.loadProgress();
      expect(initial.currentLevel, 1);
      expect(initial.highestUnlockedLevel, 1);
      expect(initial.completedLevels, isEmpty);
      expect(initial.soundEnabled, isTrue);
      expect(initial.hapticsEnabled, isTrue);

      final updated = initial.copyWith(
        currentLevel: 4,
        highestUnlockedLevel: 4,
        completedLevels: const {1, 2, 3},
        bestTimesSeconds: const {1: 12, 2: 19},
        bestHintsUsed: const {1: 0, 2: 1},
        inProgress: InProgressSnapshot(
          levelNumber: 4,
          path: const [GridCoord(0, 0), GridCoord(0, 1)],
          elapsedSeconds: 9,
          hintsUsed: 1,
        ),
        soundEnabled: false,
      );
      await storage.saveProgress(updated);

      final reloaded = await storage.loadProgress();
      expect(reloaded, equals(updated));
      expect(reloaded.effectiveHighestUnlocked(totalLevels: 500), 4);

      await storage.clear();
      final cleared = await storage.loadProgress();
      expect(cleared.completedLevels, isEmpty);
      expect(cleared.currentLevel, 1);
      expect(cleared.inProgress, isNull);
    });

    test('SharedPreferencesStorageService persists v2 fields and falls back to v1 legacy keys', () async {
      // Legacy v1 keys only -> seamlessly upgrades to v2 LevelProgress!
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dots_completed_campaign_levels': <String>['1', '2', '3'],
        'dots_best_times_seconds': '{"1": 9, "3": 24}',
        'dots_sound_enabled': false,
        'dots_haptics_enabled': true,
      });
      final legacyStorage = SharedPreferencesStorageService();
      final migrated = await legacyStorage.loadProgress();
      expect(migrated.completedLevels, const {1, 2, 3});
      expect(migrated.bestTimesSeconds, const {1: 9, 3: 24});
      expect(migrated.currentLevel, 4);
      expect(migrated.highestUnlockedLevel, 4);
      expect(migrated.soundEnabled, isFalse);
      expect(migrated.hapticsEnabled, isTrue);

      // Full v2 round-trip including inProgress and bestHintsUsed.
      final snap = InProgressSnapshot(
        levelNumber: 4,
        path: const [GridCoord(0, 0), GridCoord(0, 1), GridCoord(0, 2)],
        elapsedSeconds: 19,
        hintsUsed: 1,
      );
      final v2Progress = migrated.copyWith(
        bestHintsUsed: const {1: 0, 3: 2},
        inProgress: snap,
      );
      await legacyStorage.saveProgress(v2Progress);

      final loaded = await legacyStorage.loadProgress();
      expect(loaded, equals(v2Progress));
      expect(loaded.inProgress, equals(snap));

      await legacyStorage.clear();
      final afterClear = await legacyStorage.loadProgress();
      expect(afterClear.completedLevels, isEmpty);
      expect(afterClear.currentLevel, 1);
      expect(afterClear.inProgress, isNull);
      expect(afterClear.soundEnabled, isTrue);
    });

    test('SqliteStorageService survives full process/DB reboot at Level 47 with exact mid-level path and timer', () async {
      final tempDir = await Directory.systemTemp.createTemp('nokto_sqlite_reboot_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dbPath = p.join(tempDir.path, 'nokto.db');
      final repo = TestLevels.repo(count: 60);

      // Session 1: unlock up to Level 47, draw 4 cells, advance timer to 19s, use 1 hint, flush & close DB!
      final storage1 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: () async => null,
      );
      final priorCompleted = <int>{for (var i = 1; i <= 46; i++) i};
      final priorTimes = <int, int>{for (var i = 1; i <= 46; i++) i: 10 + i};
      await storage1.saveProgress(
        LevelProgress(
          currentLevel: 47,
          highestUnlockedLevel: 47,
          completedLevels: priorCompleted,
          bestTimesSeconds: priorTimes,
          bestHintsUsed: const {46: 0},
          soundEnabled: false,
          hapticsEnabled: true,
        ),
      );

      var now = DateTime(2026, 12, 30, 12, 0, 0);
      final loaded1 = await storage1.loadProgress();
      final ctrl1 = GameController(
        repository: repo,
        storage: storage1,
        initialProgress: loaded1,
        autoStartTimer: false,
        now: () => now,
      );

      expect(ctrl1.currentLevelNumber, 47);
      final level47 = repo.levelByNumber(47);
      ctrl1.beginDragAt(level47.canonicalSolution[0]);
      ctrl1.dragEnter(level47.canonicalSolution[1]);
      ctrl1.dragEnter(level47.canonicalSolution[2]);
      ctrl1.dragEnter(level47.canonicalSolution[3]);
      ctrl1.endDrag();
      ctrl1.requestHint(maxSteps: 1);

      // Simulate 19 seconds passing before OS suspends / reboots phone!
      now = now.add(const Duration(seconds: 19));
      await ctrl1.persistInProgressNow();
      ctrl1.dispose();
      await storage1.close();

      // Session 2 (cold reboot): brand-new SqliteStorageService + brand-new GameController!
      final storage2 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: () async => null,
      );
      addTearDown(storage2.close);

      final loaded2 = await storage2.loadProgress();
      final ctrl2 = GameController(
        repository: repo,
        storage: storage2,
        initialProgress: loaded2,
        autoStartTimer: false,
      );
      addTearDown(ctrl2.dispose);

      expect(ctrl2.currentLevelNumber, 47);
      expect(ctrl2.highestUnlockedLevel, 47);
      expect(ctrl2.progress.completedCount, 46);
      expect(ctrl2.progress.bestTimeForLevel(46), 56);
      expect(ctrl2.path, level47.canonicalSolution.sublist(0, 4));
      expect(ctrl2.elapsedSeconds, 19);
      expect(ctrl2.hintsUsed, 1);
      expect(ctrl2.soundEnabled, isFalse);
      expect(ctrl2.hapticsEnabled, isTrue);
    });

    test('SqliteStorageService performs one-time v1 SharedPreferences migration transactionally', () async {
      final tempDir = await Directory.systemTemp.createTemp('nokto_sqlite_mig_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbPath = p.join(tempDir.path, 'nokto.db');

      var legacyReadCount = 0;
      Future<LegacyV1Progress?> mockLegacyReader() async {
        legacyReadCount++;
        return const LegacyV1Progress(
          completedLevels: {1, 2, 3, 4},
          bestTimesSeconds: {1: 7, 4: 28},
          soundEnabled: false,
          hapticsEnabled: true,
        );
      }

      final storage1 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: mockLegacyReader,
      );
      final loaded = await storage1.loadProgress();
      expect(legacyReadCount, 1);
      expect(loaded.completedLevels, const {1, 2, 3, 4});
      expect(loaded.bestTimesSeconds, const {1: 7, 4: 28});
      expect(loaded.currentLevel, 5);
      expect(loaded.highestUnlockedLevel, 5);
      expect(loaded.soundEnabled, isFalse);
      expect(loaded.hapticsEnabled, isTrue);
      await storage1.close();

      // Re-opening the same DB must NEVER re-run legacy migration!
      final storage2 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: mockLegacyReader,
      );
      addTearDown(storage2.close);
      final reloaded = await storage2.loadProgress();
      expect(legacyReadCount, 1);
      expect(reloaded, equals(loaded));
    });

    test('SqliteStorageService ignores corrupt in_progress_path_json without losing unlocked levels', () async {
      final tempDir = await Directory.systemTemp.createTemp('nokto_sqlite_corrupt_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbPath = p.join(tempDir.path, 'nokto.db');

      final storage = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: () async => null,
      );
      await storage.saveProgress(
        LevelProgress(
          currentLevel: 8,
          highestUnlockedLevel: 8,
          completedLevels: const {1, 2, 3, 4, 5, 6, 7},
          bestTimesSeconds: const {7: 15},
        ),
      );
      await storage.close();

      // Inject malformed JSON directly into app_state.in_progress_path_json
      final rawDb = await databaseFactoryFfi.openDatabase(dbPath);
      await rawDb.update(
        'app_state',
        <String, Object?>{
          'in_progress_level': 8,
          'in_progress_path_json': '{not-valid-json[[[',
        },
        where: 'id = 1',
      );
      await rawDb.close();

      final storage2 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: () async => null,
      );
      addTearDown(storage2.close);

      final loaded = await storage2.loadProgress();
      expect(loaded.inProgress, isNull);
      expect(loaded.currentLevel, 8);
      expect(loaded.highestUnlockedLevel, 8);
      expect(loaded.completedLevels, const {1, 2, 3, 4, 5, 6, 7});
      expect(loaded.bestTimeForLevel(7), 15);
    });

    test('P4-H1 & P4-M1: transient legacyReader error does not disable migration, and negative DB stats are repaired without inflating play_count', () async {
      final tempDir = await Directory.systemTemp.createTemp('nokto_sqlite_p4_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbPath = p.join(tempDir.path, 'nokto.db');

      var shouldFail = true;
      var attempts = 0;
      Future<LegacyV1Progress?> flakyLegacyReader() async {
        attempts++;
        if (shouldFail) {
          throw StateError('Transient SharedPreferences failure');
        }
        return const LegacyV1Progress(
          completedLevels: {1, 2},
          bestTimesSeconds: {1: 8, 2: 14},
          soundEnabled: false,
          hapticsEnabled: true,
        );
      }

      final storage = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: flakyLegacyReader,
      );
      addTearDown(storage.close);

      // First attempt fails -> must propagate error and NOT set migrated_from_prefs=1!
      await expectLater(storage.loadProgress(), throwsStateError);
      expect(attempts, 1);

      // Second attempt succeeds -> runs migration cleanly!
      shouldFail = false;
      final migrated = await storage.loadProgress();
      expect(attempts, 2);
      expect(migrated.completedLevels, const {1, 2});
      expect(migrated.bestTimeForLevel(2), 14);
      expect(migrated.soundEnabled, isFalse);
      await storage.close();

      // Inject corrupt negative best_time_seconds & best_hints_used into level 2
      final rawDb = await databaseFactoryFfi.openDatabase(dbPath);
      await rawDb.update(
        'level_records',
        <String, Object?>{'best_time_seconds': -99, 'best_hints_used': -5},
        where: 'level_number = 2',
      );
      await rawDb.close();

      // Unprimed saveProgress should repair negative stats to positive values
      // and must NOT spuriously bump play_count from 1 to 2!
      final storage2 = SqliteStorageService(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
        legacyReader: () async => null,
      );
      addTearDown(storage2.close);
      await storage2.saveProgress(
        LevelProgress(
          currentLevel: 3,
          highestUnlockedLevel: 3,
          completedLevels: const {1, 2},
          bestTimesSeconds: const {1: 8, 2: 16},
          bestHintsUsed: const {2: 1},
        ),
      );
      final repaired = await storage2.loadProgress();
      expect(repaired.bestTimeForLevel(2), 16);
      expect(repaired.bestHintsForLevel(2), 1);

      await storage2.close();
      final checkDb = await databaseFactoryFfi.openDatabase(dbPath);
      final row = (await checkDb.query('level_records', where: 'level_number = 2')).first;
      expect(row['play_count'], 1);
      await checkDb.close();
    });

    test('P4-H3: SharedPreferencesStorageService preserves v1 progress on partial split v2 keys and stores atomic nokto_progress_v2', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dots_completed_campaign_levels': <String>['1', '2', '3'],
        'dots_best_times_seconds': '{"1": 6, "3": 18}',
        'nokto_v2_sound_enabled': false, // Partial split v2 key only!
      });

      final storage = SharedPreferencesStorageService();
      final merged = await storage.loadProgress();
      expect(merged.completedLevels, const {1, 2, 3});
      expect(merged.bestTimeForLevel(1), 6);
      expect(merged.bestTimeForLevel(3), 18);
      expect(merged.highestUnlockedLevel, 4);
      expect(merged.soundEnabled, isFalse);

      // Saving persists one atomic JSON key and serializes concurrent load behind save.
      final saveFuture = storage.saveProgress(
        merged.copyWith(currentLevel: 4, hapticsEnabled: false),
      );
      final loadFuture = storage.loadProgress();
      await saveFuture;
      final afterSave = await loadFuture;
      expect(afterSave.currentLevel, 4);
      expect(afterSave.hapticsEnabled, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('nokto_progress_v2'), isNotNull);
    });

    test('GameController keeps strictly best times & hints across replays and persists settings', () {
      fakeAsync((async) {
        final repo = TestLevels.repo(count: 5);
        final storage = InMemoryStorageService();
        final ctrl = GameController(
          repository: repo,
          storage: storage,
          autoStartTimer: true,
        );

        // First clear of Level 1 in 10s with 1 hint
        ctrl.requestHint(maxSteps: 1);
        async.elapse(const Duration(seconds: 10));
        final sol = ctrl.level.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForLevel(1), 10);
        expect(ctrl.progress.bestHintsForLevel(1), 1);

        // Replay slower (15s, 2 hints) -> keeps best 10s & 1 hint!
        ctrl.loadLevel(1);
        ctrl.requestHint(maxSteps: 1);
        ctrl.requestHint(maxSteps: 1);
        async.elapse(const Duration(seconds: 15));
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForLevel(1), 10);
        expect(ctrl.progress.bestHintsForLevel(1), 1);

        // Replay faster (6s, 0 hints) -> updates best to 6s & 0 hints!
        ctrl.loadLevel(1);
        async.elapse(const Duration(seconds: 6));
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForLevel(1), 6);
        expect(ctrl.progress.bestHintsForLevel(1), 0);

        // Settings persist across controller reload
        ctrl.setSoundEnabled(false);
        ctrl.setHapticsEnabled(false);
        async.flushMicrotasks();

        final reloadedCtrl = GameController(
          repository: repo,
          storage: storage,
          autoStartTimer: false,
        );
        reloadedCtrl.loadProgress();
        async.flushMicrotasks();

        expect(reloadedCtrl.soundEnabled, isFalse);
        expect(reloadedCtrl.hapticsEnabled, isFalse);
        expect(reloadedCtrl.progress.bestTimeForLevel(1), 6);
        expect(reloadedCtrl.progress.bestHintsForLevel(1), 0);

        ctrl.dispose();
        reloadedCtrl.dispose();
      });
    });
  });
}
