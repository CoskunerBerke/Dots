import 'dart:async';

import 'package:dots/engine/game_controller.dart';
import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/hint_engine.dart';
import 'package:dots/engine/level_generator.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ControlledStorageService implements StorageService {
  _ControlledStorageService(this.diskProgress);

  LevelProgress diskProgress;
  Completer<LevelProgress>? loadGate;
  final List<LevelProgress> savedSnapshots = <LevelProgress>[];
  int activeSaves = 0;
  int maxConcurrentSaves = 0;
  bool failNextSave = false;
  bool failLoad = false;
  Duration saveDelay = Duration.zero;

  @override
  Future<LevelProgress> loadProgress() {
    if (failLoad) {
      return Future<LevelProgress>.error(StateError('Simulated disk read error'));
    }
    if (loadGate != null) {
      return loadGate!.future;
    }
    return Future<LevelProgress>.value(diskProgress);
  }

  @override
  Future<void> saveProgress(LevelProgress progress) async {
    activeSaves++;
    if (activeSaves > maxConcurrentSaves) {
      maxConcurrentSaves = activeSaves;
    }
    try {
      if (saveDelay > Duration.zero) {
        await Future<void>.delayed(saveDelay);
      }
      if (failNextSave) {
        failNextSave = false;
        throw StateError('Simulated transient disk write error');
      }
      diskProgress = progress;
      savedSnapshots.add(progress);
    } finally {
      activeSaves--;
    }
  }

  @override
  Future<void> clear() async {
    diskProgress = LevelProgress();
  }
}

void main() {
  group('Codex Phase 1 audit regressions', () {
    test('H1: loadProgress merges local pre-hydration wins and toggles without clobbering disk progress', () async {
      final storage = _ControlledStorageService(
        LevelProgress(
          completedCampaignLevels: const {2, 3},
          bestTimesSeconds: const {2: 12, 3: 25},
          endlessCompletedCount: 5,
          soundEnabled: true,
          hapticsEnabled: true,
        ),
      );
      storage.loadGate = Completer<LevelProgress>();

      final ctrl = GameController(storage: storage, autoStartTimer: false);
      addTearDown(ctrl.dispose);

      // Start hydration (still pending on slow disk).
      final loadFuture = ctrl.loadProgress();

      // Player toggles sound & completes Level 1 + 1 Endless level while load is in flight!
      final toggleFuture = ctrl.setSoundEnabled(false);
      final sol1 = ctrl.level.canonicalSolution;
      for (var i = 1; i < sol1.length; i++) {
        ctrl.tapCell(sol1[i]);
      }

      ctrl.startEndlessLevel(gridSize: 3, seed: 123);
      final endlessSol = ctrl.level.canonicalSolution;
      for (var i = 1; i < endlessSol.length; i++) {
        ctrl.tapCell(endlessSol[i]);
      }

      // Now disk load resolves!
      storage.loadGate!.complete(storage.diskProgress);
      await loadFuture;
      await toggleFuture;
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.progress.completedCampaignLevels, const {1, 2, 3});
      expect(ctrl.progress.bestTimeForCampaignLevel(2), 12);
      expect(ctrl.progress.bestTimeForCampaignLevel(3), 25);
      expect(ctrl.progress.bestTimeForCampaignLevel(1), isNotNull);
      expect(ctrl.progress.endlessCompletedCount, 6);
      expect(ctrl.soundEnabled, isFalse);
      expect(ctrl.hapticsEnabled, isTrue);

      // Disk must also hold the merged snapshot!
      expect(storage.diskProgress, equals(ctrl.progress));
    });

    test('H2: concurrent rapid saves are strictly serialized and recover after write errors', () async {
      final storage = _ControlledStorageService(LevelProgress())
        ..saveDelay = const Duration(milliseconds: 10)
        ..failNextSave = true;

      final ctrl = GameController(storage: storage, autoStartTimer: false);
      addTearDown(ctrl.dispose);

      // Trigger first failing save and wait for queue drain.
      await ctrl.setSoundEnabled(false);
      expect(storage.savedSnapshots, isEmpty);

      // Burst overlapping updates: queue must serialize and persist final state.
      final f1 = ctrl.setHapticsEnabled(false);
      final f2 = ctrl.setSoundEnabled(true);
      final f3 = ctrl.setHapticsEnabled(true);
      await Future.wait(<Future<void>>[f1, f2, f3]);

      expect(storage.maxConcurrentSaves, 1);
      expect(storage.diskProgress.soundEnabled, isTrue);
      expect(storage.diskProgress.hapticsEnabled, isTrue);
    });

    test('H3: single corrupt SharedPreferences key does not wipe valid progress, and out-of-range levels are ignored', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dots_completed_campaign_levels': <String>['1', 'bad', '-2', '3', '999'],
        'dots_best_times_seconds': '{corrupt-json',
        'dots_endless_completed_count': 4,
        'dots_sound_enabled': false,
        'dots_haptics_enabled': true,
      });

      final storage = SharedPreferencesStorageService();
      final loaded = await storage.loadProgress();

      expect(loaded.completedCampaignLevels, const {1, 3, 999});
      expect(loaded.bestTimesSeconds, isEmpty);
      expect(loaded.endlessCompletedCount, 4);
      expect(loaded.soundEnabled, isFalse);
      expect(loaded.hapticsEnabled, isTrue);
      // Out-of-range 999 must not unlock the whole 10-level campaign!
      expect(loaded.highestUnlockedCampaignLevel(10), 4);

      // Also verify non-positive level keys in bestTimes JSON are ignored.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dots_completed_campaign_levels': 12345, // wrong type
        'dots_best_times_seconds': '{"0": 5, "-1": 3, "2": 14, "4": -7}',
      });
      final loaded2 = await storage.loadProgress();
      expect(loaded2.completedCampaignLevels, isEmpty);
      expect(loaded2.bestTimesSeconds, const {2: 14});
    });

    test('H4: mid-drag undo/reset/hint/tap resets stroke state and implicit dragEnter starts timer', () {
      fakeAsync((async) {
        final ctrl = GameController(autoStartTimer: false);
        addTearDown(ctrl.dispose);

        // Implicit dragEnter activation (without beginDragAt) must start timer.
        expect(ctrl.isTimerRunning, isFalse);
        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.isTimerRunning, isTrue);

        // Undo mid-drag (before endDrag): must clear stroke flags so re-entering (0,1)
        // works immediately and pushes a fresh undo snapshot!
        expect(ctrl.undo(), isTrue);
        expect(ctrl.path, const [GridCoord(0, 0)]);
        expect(ctrl.canUndo, isFalse);

        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.path, const [GridCoord(0, 0), GridCoord(0, 1)]);
        expect(ctrl.canUndo, isTrue);

        // Reset mid-drag clears stroke flags cleanly.
        expect(ctrl.reset(), isTrue);
        expect(ctrl.path, const [GridCoord(0, 0)]);
        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.path.length, 2);

        // requestHint mid-drag clears stroke flags cleanly.
        ctrl.requestHint(maxSteps: 1);
        expect(ctrl.activeHint, isNotNull);
        expect(ctrl.dragEnter(const GridCoord(0, 2)), MoveOutcome.checkpointReached);
        expect(ctrl.path.length, 3);
      });
    });

    test('M1: HintEngine handles tight maxNodes budget, huge maxSteps, empty canonical, and wrong start safely', () {
      final multiSolLevel = PuzzleLevel(
        id: 'multi_sol_budget',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(1, 1): 2,
          const GridCoord(2, 2): 3,
        },
        canonicalSolution: const <GridCoord>[
          GridCoord(0, 0),
          GridCoord(0, 1),
          GridCoord(0, 2),
          GridCoord(1, 2),
          GridCoord(1, 1),
          GridCoord(1, 0),
          GridCoord(2, 0),
          GridCoord(2, 1),
          GridCoord(2, 2),
        ],
      );

      // Repro from Codex M1: alternate dead-end with tight maxNodes: 4.
      const alternateDeadEnd = <GridCoord>[
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(2, 1),
        GridCoord(1, 1), // Valid alternate prefix through index 4
        GridCoord(1, 2), // Dead end
        GridCoord(2, 2),
      ];
      final tightHint = HintEngine.computeHint(
        multiSolLevel,
        alternateDeadEnd,
        maxSteps: 0x7FFFFFFFFFFFFFFF, // Must not overflow!
        maxNodes: 4,
      );
      expect(tightHint.requiresRewind, isTrue);
      expect(tightHint.rewindToIndex, 4);
      expect(
        tightHint.suggestedNextCells,
        const [
          GridCoord(0, 1),
          GridCoord(0, 2),
          GridCoord(1, 2),
          GridCoord(2, 2),
        ],
      );

      // Empty canonicalSolution + wrong start coord must never throw RangeError.
      final noCanonicalLevel = PuzzleLevel(
        id: 'no_canonical',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(1, 1): 2,
          const GridCoord(2, 2): 3,
        },
        canonicalSolution: const <GridCoord>[],
      );
      final wrongStartHint = HintEngine.computeHint(
        noCanonicalLevel,
        const [GridCoord(2, 0)],
      );
      expect(wrongStartHint.requiresRewind, isTrue);
      expect(wrongStartHint.suggestedNextCells.first, const GridCoord(0, 0));
    });

    test('M2: LevelGenerator handles elongated grids without null crash, clamps 2x2 defaults, enforces bounds', () {
      // Exact Codex repro: previously crashed with null check on bestPath!
      final elongated = LevelGenerator.generate(rows: 2, cols: 40, seed: 26);
      expect(elongated.isValidStructure, isTrue);
      expect(elongated.totalCells, 80);

      // 2x2 default checkpoints must be non-trivial (2..3, not 4/4).
      for (var seed = 0; seed < 10; seed++) {
        final tiny = LevelGenerator.generate(rows: 2, cols: 2, seed: seed);
        expect(tiny.isValidStructure, isTrue);
        expect(tiny.maxNumber, inInclusiveRange(2, 3));
      }

      // Excessively large dimensions must be rejected cleanly.
      expect(
        () => LevelGenerator.generate(rows: 100, cols: 100, seed: 1),
        throwsArgumentError,
      );
      expect(
        () => LevelGenerator.generate(rows: 20, cols: 20, seed: 1),
        throwsArgumentError,
      );

      // countSolutionsDetailed exposes hitBudget cleanly.
      final sparse6x6 = PuzzleLevel(
        id: 'sparse_6x6_count',
        levelNumber: 1,
        rows: 6,
        cols: 6,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(5, 0): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );
      final detailed = HamiltonianSolver.countSolutionsDetailed(
        sparse6x6,
        limit: 5,
        maxNodes: 25,
      );
      expect(detailed.hitBudget, isTrue);
    });

    test('M3: post-dispose mutators and double dispose do not throw FlutterError', () async {
      final ctrl = GameController(autoStartTimer: true);
      ctrl.dispose();
      ctrl.dispose(); // Double dispose safe.

      expect(() => ctrl.pauseTimer(), returnsNormally);
      expect(() => ctrl.resumeTimer(), returnsNormally);
      expect(() => ctrl.loadCampaignLevel(0), returnsNormally);
      expect(() => ctrl.startEndlessLevel(), returnsNormally);
      expect(() => ctrl.nextLevel(), returnsNormally);
      expect(ctrl.beginDragAt(const GridCoord(0, 0)), MoveOutcome.blocked);
      expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.blocked);
      expect(() => ctrl.endDrag(), returnsNormally);
      expect(ctrl.tapCell(const GridCoord(0, 1)), MoveOutcome.blocked);
      expect(ctrl.undo(), isFalse);
      expect(ctrl.reset(), isFalse);
      expect(ctrl.requestHint(), isNull);
      await ctrl.loadProgress();
      await ctrl.setSoundEnabled(false);
      await ctrl.setHapticsEnabled(false);
    });

    test('M4: timer preserves sub-second elapsed duration across repeated pause/resume cycles', () {
      fakeAsync((async) {
        final ctrl = GameController(autoStartTimer: true);
        addTearDown(ctrl.dispose);

        for (var i = 0; i < 10; i++) {
          async.elapse(const Duration(milliseconds: 900));
          ctrl.pauseTimer();
          async.elapse(const Duration(seconds: 2)); // Paused time must not count.
          ctrl.resumeTimer();
        }

        // 10 * 900ms = 9.0 seconds exact!
        expect(ctrl.elapsedSeconds, 9);
      });
    });

    test('M5: solver rejects checkpoint 0 aliasing and out-of-bounds layouts safely', () {
      final zeroCheckpointLevel = PuzzleLevel(
        id: 'bad_zero_cp',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(1, 1): 0, // Invalid checkpoint 0!
          const GridCoord(2, 2): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );
      expect(HamiltonianSolver.hasValidBoardLayout(zeroCheckpointLevel), isFalse);
      expect(
        HamiltonianSolver.solveFromPrefix(
          zeroCheckpointLevel,
          const [GridCoord(0, 0)],
        ).isSolved,
        isFalse,
      );
      expect(HamiltonianSolver.countSolutions(zeroCheckpointLevel), 0);

      final outOfBoundsLevel = PuzzleLevel(
        id: 'bad_oob_cp',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(9, 9): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );
      expect(HamiltonianSolver.hasValidBoardLayout(outOfBoundsLevel), isFalse);
      expect(
        HamiltonianSolver.solveFromPrefix(
          outOfBoundsLevel,
          const [GridCoord(0, 0)],
        ).isSolved,
        isFalse,
      );
    });

    test('L1, L2, L3: endDrag notifies on no-op cleanup, canReset aligns with reset, straight 2-cell skip emits wrongOrder', () {
      final ctrl = GameController(autoStartTimer: false);
      addTearDown(ctrl.dispose);

      // L2: fresh board with active hint has canReset == true and reset() clears it!
      expect(ctrl.canReset, isFalse);
      ctrl.requestHint(maxSteps: 1);
      expect(ctrl.canReset, isTrue);
      expect(ctrl.reset(), isTrue);
      expect(ctrl.activeHint, isNull);
      expect(ctrl.canReset, isFalse);

      // L1: dragging out and all the way back before endDrag notifies listeners when canUndo flips false!
      var notifications = 0;
      ctrl.addListener(() => notifications++);
      ctrl.beginDragAt(const GridCoord(0, 0));
      ctrl.dragEnter(const GridCoord(0, 1));
      expect(ctrl.canUndo, isTrue);
      ctrl.dragEnter(const GridCoord(0, 0));
      final beforeEnd = notifications;
      ctrl.endDrag();
      expect(ctrl.canUndo, isFalse);
      expect(notifications, greaterThan(beforeEnd));

      // L3: straight 2-cell skip onto an out-of-order checkpoint emits wrongOrder!
      // Build a 3x3 level where (0,0)=1, (0,1)=empty, (0,2)=3, (2,2)=2
      final skipWrongLevel = PuzzleLevel(
        id: 'skip_wrong_order',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(2, 0): 2,
          const GridCoord(0, 2): 3,
        },
        canonicalSolution: const <GridCoord>[
          GridCoord(0, 0),
          GridCoord(1, 0),
          GridCoord(2, 0),
          GridCoord(2, 1),
          GridCoord(2, 2),
          GridCoord(1, 2),
          GridCoord(1, 1),
          GridCoord(0, 1),
          GridCoord(0, 2),
        ],
      );
      final skipCtrl = GameController(
        campaignLevels: [skipWrongLevel],
        autoStartTimer: false,
      );
      addTearDown(skipCtrl.dispose);

      skipCtrl.beginDragAt(const GridCoord(0, 0));
      final outcome = skipCtrl.dragEnter(const GridCoord(0, 2)); // checkpoint 3 when expecting 2!
      expect(outcome, MoveOutcome.wrongNumberOrder);
      expect(skipCtrl.lastEvent?.type, MoveEventType.wrongOrder);
      expect(skipCtrl.lastEvent?.checkpointNumber, 3);
      expect(skipCtrl.lastEvent?.expectedCheckpoint, 2);
      expect(skipCtrl.path, const [GridCoord(0, 0)]);
    });

    test('P2-H4: disposing controller during pending loadProgress merges disk state instead of wiping it, and failed load never clobbers disk', () async {
      final priorDisk = LevelProgress(
        completedCampaignLevels: const {1, 2, 3, 4, 5, 6, 7, 8},
        bestTimesSeconds: const {1: 9, 8: 44},
        endlessCompletedCount: 3,
        soundEnabled: true,
        hapticsEnabled: true,
      );
      final storage = _ControlledStorageService(priorDisk)
        ..loadGate = Completer<LevelProgress>();

      final ctrl = GameController(storage: storage, autoStartTimer: false);
      final loadFuture = ctrl.loadProgress();
      final toggleFuture = ctrl.setSoundEnabled(false);

      // Dispose BEFORE storage load resolves!
      ctrl.dispose();

      // Now disk load resolves.
      storage.loadGate!.complete(priorDisk);
      await loadFuture;
      await toggleFuture;
      await Future<void>.delayed(Duration.zero);

      // Must preserve all 8 completed levels AND apply soundEnabled: false!
      expect(storage.diskProgress.completedCampaignLevels, const {1, 2, 3, 4, 5, 6, 7, 8});
      expect(storage.diskProgress.bestTimeForCampaignLevel(8), 44);
      expect(storage.diskProgress.endlessCompletedCount, 3);
      expect(storage.diskProgress.soundEnabled, isFalse);

      // Failed load must NEVER overwrite prior disk progress with empty state.
      final failingStorage = _ControlledStorageService(priorDisk)..failLoad = true;
      final ctrl2 = GameController(storage: failingStorage, autoStartTimer: false);
      addTearDown(ctrl2.dispose);
      await ctrl2.loadProgress();
      await ctrl2.setSoundEnabled(false);
      await Future<void>.delayed(Duration.zero);

      expect(failingStorage.savedSnapshots, isEmpty);
      expect(failingStorage.diskProgress, equals(priorDisk));
    });

    test('P2-M4: replayCurrentLevel resets board and timer while preserving mode, campaignIndex, and endlessIndex', () {
      fakeAsync((async) {
        final ctrl = GameController(autoStartTimer: true);
        addTearDown(ctrl.dispose);

        // Endless replay must NOT increment endlessIndex or change puzzle seed.
        ctrl.startEndlessLevel(gridSize: 4, seed: 54321);
        final originalLevel = ctrl.level;
        expect(ctrl.mode, GameMode.endless);
        expect(ctrl.endlessIndex, 1);

        async.elapse(const Duration(seconds: 7));
        final sol = originalLevel.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        expect(ctrl.isCompleted, isTrue);
        expect(ctrl.elapsedSeconds, 7);

        ctrl.replayCurrentLevel();
        expect(ctrl.mode, GameMode.endless);
        expect(ctrl.endlessIndex, 1);
        expect(ctrl.level, equals(originalLevel));
        expect(ctrl.isCompleted, isFalse);
        expect(ctrl.path, [originalLevel.startCoord]);
        expect(ctrl.elapsedSeconds, 0);
        expect(ctrl.isTimerRunning, isTrue);
        expect(ctrl.lastEvent?.type, MoveEventType.levelLoaded);

        // Campaign replay preserves campaignIndex too.
        ctrl.loadCampaignLevel(3);
        ctrl.requestHint(maxSteps: 2);
        async.elapse(const Duration(seconds: 4));
        ctrl.replayCurrentLevel();
        expect(ctrl.mode, GameMode.campaign);
        expect(ctrl.campaignIndex, 3);
        expect(ctrl.hintsUsed, 0);
        expect(ctrl.activeHint, isNull);
        expect(ctrl.elapsedSeconds, 0);
      });
    });

    test('P3-M2: clearTimerPause unblocks first-gesture timer start without starting clock early', () {
      fakeAsync((async) {
        final ctrl = GameController(autoStartTimer: false);
        addTearDown(ctrl.dispose);

        // Simulate studio splash pausing while autoStartTimer is false.
        ctrl.pauseTimer();
        expect(ctrl.isTimerRunning, isFalse);

        // Splash ends: clearTimerPause must NOT start timer prematurely.
        ctrl.clearTimerPause();
        expect(ctrl.isTimerRunning, isFalse);
        async.elapse(const Duration(seconds: 3));
        expect(ctrl.elapsedSeconds, 0);

        // Player's first gesture now starts the clock cleanly!
        expect(ctrl.tapCell(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.isTimerRunning, isTrue);
        async.elapse(const Duration(seconds: 2));
        expect(ctrl.elapsedSeconds, 2);
      });
    });
  });
}
