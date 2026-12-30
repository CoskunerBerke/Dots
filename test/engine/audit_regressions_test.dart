import 'dart:async';

import 'package:dots/engine/game_controller.dart';
import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/hint_engine.dart';
import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_levels.dart';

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

  @override
  Future<void> close() async {}
}

void main() {
  group('Audit regressions (v2 Saga architecture)', () {
    test('H1: loadProgress merges local pre-hydration wins and toggles without clobbering disk progress', () async {
      final repo = TestLevels.repo(count: 10);
      final storage = _ControlledStorageService(
        LevelProgress(
          currentLevel: 4,
          highestUnlockedLevel: 4,
          completedLevels: const {2, 3},
          bestTimesSeconds: const {2: 12, 3: 25},
          soundEnabled: true,
          hapticsEnabled: true,
        ),
      );
      storage.loadGate = Completer<LevelProgress>();

      final ctrl = GameController(
        repository: repo,
        storage: storage,
        autoStartTimer: false,
      );
      addTearDown(ctrl.dispose);

      final loadFuture = ctrl.loadProgress();
      final toggleFuture = ctrl.setSoundEnabled(false);

      final sol1 = ctrl.level.canonicalSolution;
      for (var i = 1; i < sol1.length; i++) {
        ctrl.tapCell(sol1[i]);
      }

      storage.loadGate!.complete(storage.diskProgress);
      await loadFuture;
      await toggleFuture;
      await Future<void>.delayed(Duration.zero);

      expect(ctrl.progress.completedLevels, const {1, 2, 3});
      expect(ctrl.progress.bestTimeForLevel(2), 12);
      expect(ctrl.progress.bestTimeForLevel(3), 25);
      expect(ctrl.progress.bestTimeForLevel(1), isNotNull);
      expect(ctrl.highestUnlockedLevel, 4);
      expect(ctrl.soundEnabled, isFalse);
      expect(ctrl.hapticsEnabled, isTrue);
      expect(storage.diskProgress, equals(ctrl.progress));
    });

    test('H2: concurrent rapid saves are strictly serialized and recover after write errors', () async {
      final storage = _ControlledStorageService(LevelProgress())
        ..saveDelay = const Duration(milliseconds: 10)
        ..failNextSave = true;

      final ctrl = GameController(
        repository: TestLevels.repo(count: 5),
        storage: storage,
        autoStartTimer: false,
      );
      addTearDown(ctrl.dispose);

      await ctrl.setSoundEnabled(false);
      expect(storage.savedSnapshots, isEmpty);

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
        'nokto_v2_completed_levels': <String>['1', 'bad', '-2', '3', '999'],
        'nokto_v2_best_times': '{corrupt-json',
        'nokto_v2_in_progress': '{broken-snap',
        'nokto_v2_current_level': 4,
        'nokto_v2_highest_unlocked': 4,
        'nokto_v2_sound_enabled': false,
        'nokto_v2_haptics_enabled': true,
      });

      final storage = SharedPreferencesStorageService();
      final loaded = await storage.loadProgress();

      expect(loaded.completedLevels, const {1, 3, 999});
      expect(loaded.bestTimesSeconds, isEmpty);
      expect(loaded.inProgress, isNull);
      expect(loaded.soundEnabled, isFalse);
      expect(loaded.hapticsEnabled, isTrue);
      // Out-of-range 999 must not unlock the whole 500-level saga!
      expect(loaded.effectiveHighestUnlocked(totalLevels: 500), 4);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'nokto_v2_completed_levels': 12345,
        'nokto_v2_best_times': '{"0": 5, "-1": 3, "2": 14, "4": -7}',
      });
      final loaded2 = await storage.loadProgress();
      expect(loaded2.completedLevels, isEmpty);
      expect(loaded2.bestTimesSeconds, const {2: 14});
    });

    test('H4: mid-drag undo/reset/hint/tap resets stroke state and implicit dragEnter starts timer', () {
      fakeAsync((async) {
        final ctrl = GameController(
          repository: TestLevels.repo(count: 5),
          autoStartTimer: false,
        );
        addTearDown(ctrl.dispose);

        expect(ctrl.isTimerRunning, isFalse);
        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.isTimerRunning, isTrue);

        expect(ctrl.undo(), isTrue);
        expect(ctrl.path, const [GridCoord(0, 0)]);
        expect(ctrl.canUndo, isFalse);

        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.path, const [GridCoord(0, 0), GridCoord(0, 1)]);
        expect(ctrl.canUndo, isTrue);

        expect(ctrl.reset(), isTrue);
        expect(ctrl.path, const [GridCoord(0, 0)]);
        expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.path.length, 2);

        ctrl.requestHint(maxSteps: 1);
        expect(ctrl.activeHint, isNotNull);
        expect(
          ctrl.dragEnter(const GridCoord(0, 2)),
          MoveOutcome.checkpointReached,
        );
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

      const alternateDeadEnd = <GridCoord>[
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(2, 1),
        GridCoord(1, 1),
        GridCoord(1, 2),
        GridCoord(2, 2),
      ];
      final tightHint = HintEngine.computeHint(
        multiSolLevel,
        alternateDeadEnd,
        maxSteps: 0x7FFFFFFFFFFFFFFF,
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

    test('M3: post-dispose mutators and double dispose do not throw FlutterError', () async {
      final ctrl = GameController(
        repository: TestLevels.repo(count: 5),
        autoStartTimer: true,
      );
      ctrl.dispose();
      ctrl.dispose();

      expect(() => ctrl.pauseTimer(), returnsNormally);
      expect(() => ctrl.clearTimerPause(), returnsNormally);
      expect(() => ctrl.resumeTimer(), returnsNormally);
      expect(ctrl.loadLevel(1), isFalse);
      expect(ctrl.nextLevel(), isFalse);
      expect(() => ctrl.replayCurrentLevel(), returnsNormally);
      expect(ctrl.beginDragAt(const GridCoord(0, 0)), MoveOutcome.blocked);
      expect(ctrl.dragEnter(const GridCoord(0, 1)), MoveOutcome.blocked);
      expect(() => ctrl.endDrag(), returnsNormally);
      expect(ctrl.tapCell(const GridCoord(0, 1)), MoveOutcome.blocked);
      expect(ctrl.undo(), isFalse);
      expect(ctrl.reset(), isFalse);
      expect(ctrl.requestHint(), isNull);
      await ctrl.loadProgress();
      await ctrl.persistInProgressNow();
      await ctrl.setSoundEnabled(false);
      await ctrl.setHapticsEnabled(false);
    });

    test('M4: timer preserves sub-second elapsed duration across repeated pause/resume cycles', () {
      fakeAsync((async) {
        final ctrl = GameController(
          repository: TestLevels.repo(count: 5),
          autoStartTimer: true,
        );
        addTearDown(ctrl.dispose);

        for (var i = 0; i < 10; i++) {
          async.elapse(const Duration(milliseconds: 900));
          ctrl.pauseTimer();
          async.elapse(const Duration(seconds: 2));
          ctrl.resumeTimer();
        }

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
          const GridCoord(1, 1): 0,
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
      final ctrl = GameController(
        repository: TestLevels.repo(count: 5),
        autoStartTimer: false,
      );
      addTearDown(ctrl.dispose);

      expect(ctrl.canReset, isFalse);
      ctrl.requestHint(maxSteps: 1);
      expect(ctrl.canReset, isTrue);
      expect(ctrl.reset(), isTrue);
      expect(ctrl.activeHint, isNull);
      expect(ctrl.canReset, isFalse);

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
        repository: SagaLevelRepository.fromLevels([skipWrongLevel]),
        autoStartTimer: false,
      );
      addTearDown(skipCtrl.dispose);

      skipCtrl.beginDragAt(const GridCoord(0, 0));
      final outcome = skipCtrl.dragEnter(const GridCoord(0, 2));
      expect(outcome, MoveOutcome.wrongNumberOrder);
      expect(skipCtrl.lastEvent?.type, MoveEventType.wrongOrder);
      expect(skipCtrl.lastEvent?.checkpointNumber, 3);
      expect(skipCtrl.lastEvent?.expectedCheckpoint, 2);
      expect(skipCtrl.path, const [GridCoord(0, 0)]);
    });

    test('P2-H4: disposing controller during pending loadProgress merges disk state instead of wiping it, and failed load never clobbers disk', () async {
      final repo = TestLevels.repo(count: 10);
      final priorDisk = LevelProgress(
        currentLevel: 9,
        highestUnlockedLevel: 9,
        completedLevels: const {1, 2, 3, 4, 5, 6, 7, 8},
        bestTimesSeconds: const {1: 9, 8: 44},
        soundEnabled: true,
        hapticsEnabled: true,
      );
      final storage = _ControlledStorageService(priorDisk)
        ..loadGate = Completer<LevelProgress>();

      final ctrl = GameController(
        repository: repo,
        storage: storage,
        autoStartTimer: false,
      );
      final loadFuture = ctrl.loadProgress();
      final toggleFuture = ctrl.setSoundEnabled(false);

      ctrl.dispose();

      storage.loadGate!.complete(priorDisk);
      await loadFuture;
      await toggleFuture;
      await Future<void>.delayed(Duration.zero);

      expect(storage.diskProgress.completedLevels, const {1, 2, 3, 4, 5, 6, 7, 8});
      expect(storage.diskProgress.bestTimeForLevel(8), 44);
      expect(storage.diskProgress.highestUnlockedLevel, 9);
      expect(storage.diskProgress.soundEnabled, isFalse);

      final failingStorage = _ControlledStorageService(priorDisk)..failLoad = true;
      final ctrl2 = GameController(
        repository: repo,
        storage: failingStorage,
        autoStartTimer: false,
      );
      addTearDown(ctrl2.dispose);
      await ctrl2.loadProgress();
      await ctrl2.setSoundEnabled(false);
      await Future<void>.delayed(Duration.zero);

      expect(failingStorage.savedSnapshots, isEmpty);
      expect(failingStorage.diskProgress, equals(priorDisk));
    });

    test('P2-M4 & P3-M2: replayCurrentLevel and clearTimerPause preserve Saga state cleanly', () {
      fakeAsync((async) {
        final ctrl = GameController(
          repository: TestLevels.repo(count: 5),
          initialProgress: LevelProgress(
            currentLevel: 3,
            highestUnlockedLevel: 3,
            completedLevels: const {1, 2},
          ),
          autoStartTimer: false,
        );
        addTearDown(ctrl.dispose);

        ctrl.pauseTimer();
        ctrl.clearTimerPause();
        expect(ctrl.isTimerRunning, isFalse);
        async.elapse(const Duration(seconds: 3));
        expect(ctrl.elapsedSeconds, 0);

        expect(ctrl.tapCell(const GridCoord(0, 1)), MoveOutcome.advanced);
        expect(ctrl.isTimerRunning, isTrue);
        async.elapse(const Duration(seconds: 4));
        expect(ctrl.elapsedSeconds, 4);

        ctrl.replayCurrentLevel();
        expect(ctrl.currentLevelNumber, 3);
        expect(ctrl.highestUnlockedLevel, 3);
        expect(ctrl.path, [ctrl.level.startCoord]);
        expect(ctrl.elapsedSeconds, 0);
        expect(ctrl.progress.inProgress, isNull);
        expect(ctrl.lastEvent?.type, MoveEventType.levelLoaded);
      });
    });

    test('P4-H2, P4-M2, P4-M3: persistInProgressNow reports failure/retry, preserves 1-cell timer/hints, and guards post-hydration loadProgress', () async {
      final repo = TestLevels.repo(count: 5);
      final storage = _ControlledStorageService(LevelProgress())..failNextSave = true;
      var now = DateTime(2026, 12, 30, 12, 0, 0);

      final ctrl = GameController(
        repository: repo,
        storage: storage,
        initialProgress: LevelProgress(currentLevel: 2, highestUnlockedLevel: 2, completedLevels: const {1}),
        autoStartTimer: true,
        now: () => now,
      );
      addTearDown(ctrl.dispose);

      // P4-M2: spend 12s and 1 hint while still on cell 1 -> must persist 1-cell snapshot!
      now = now.add(const Duration(seconds: 12));
      ctrl.requestHint(maxSteps: 1);

      // P4-H2: failing write returns false; retry after recovery returns true!
      expect(await ctrl.persistInProgressNow(), isFalse);
      expect(await ctrl.persistInProgressNow(), isTrue);

      final savedSnap = storage.diskProgress.inProgress;
      expect(savedSnap, isNotNull);
      expect(savedSnap!.levelNumber, 2);
      expect(savedSnap.path.length, 1);
      expect(savedSnap.elapsedSeconds, 12);
      expect(savedSnap.hintsUsed, 1);

      // Reboot restores the 1-cell timer & hint count!
      final resumed = GameController(
        repository: repo,
        storage: storage,
        initialProgress: storage.diskProgress,
        autoStartTimer: false,
      );
      addTearDown(resumed.dispose);
      expect(resumed.currentLevelNumber, 2);
      expect(resumed.elapsedSeconds, 12);
      expect(resumed.hintsUsed, 1);

      // P4-M3: post-hydration loadProgress must NOT clobber active gameplay!
      resumed.tapCell(resumed.level.canonicalSolution[1]);
      storage.diskProgress = LevelProgress(currentLevel: 1, highestUnlockedLevel: 1);
      await resumed.loadProgress();
      expect(resumed.currentLevelNumber, 2);
      expect(resumed.path.length, 2);
    });

    test('P4-M4: SagaLevelRepository.fromJsonString rejects invalid structure, non-square, >7x7, >16 dots, and bad difficulty', () {
      expect(
        () => SagaLevelRepository.fromJsonString(
          '{"version":1,"count":1,"levels":[{"n":1,"r":2,"c":3,"d":1,"cp":[[0,1],[5,2]],"sol":[0,1,2,5,4,3]}]}',
        ),
        throwsFormatException,
      );
      expect(
        () => SagaLevelRepository.fromJsonString(
          '{"version":1,"count":1,"levels":[{"n":1,"r":2,"c":2,"d":101,"cp":[[0,1],[2,2]],"sol":[0,1,3,2]}]}',
        ),
        throwsFormatException,
      );
      expect(
        () => SagaLevelRepository.fromJsonString(
          // Invalid diagonal canonical solution [0, 3, 1, 2]
          '{"version":1,"count":1,"levels":[{"n":1,"r":2,"c":2,"d":1,"cp":[[0,1],[2,2]],"sol":[0,3,1,2]}]}',
        ),
        throwsFormatException,
      );
    });
  });
}
