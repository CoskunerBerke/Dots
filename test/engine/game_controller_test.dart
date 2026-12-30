import 'package:dots/engine/game_controller.dart';
import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_levels.dart';

void main() {
  group('GameController 1-500 Saga rules & gestures', () {
    late GameController controller;
    late SagaLevelRepository repo;

    setUp(() {
      repo = TestLevels.repo(count: 5);
      controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    test('starts pre-anchored at checkpoint 1 and extends by drag or tap', () {
      final start = controller.level.startCoord;
      expect(controller.currentLevelNumber, 1);
      expect(controller.totalLevels, 5);
      expect(controller.highestUnlockedLevel, 1);
      expect(controller.path, [start]);
      expect(controller.highestVisitedCheckpoint, 1);
      expect(controller.nextExpectedCheckpoint, 2);
      expect(controller.isCompleted, isFalse);

      expect(controller.beginDragAt(start), MoveOutcome.noop);
      expect(controller.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
      expect(
        controller.dragEnter(const GridCoord(0, 2)),
        MoveOutcome.checkpointReached,
      );
      controller.endDrag();

      expect(controller.path, const [
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);
      expect(controller.highestVisitedCheckpoint, 2);
      expect(controller.nextExpectedCheckpoint, 3);

      expect(
        controller.tapCell(const GridCoord(1, 2)),
        MoveOutcome.checkpointReached,
      );
      expect(controller.highestVisitedCheckpoint, 3);
    });

    test('enforces strict checkpoint ordering and emits wrongOrder event', () {
      expect(controller.tapCell(const GridCoord(1, 0)), MoveOutcome.advanced);
      final outcome = controller.tapCell(const GridCoord(1, 1));
      expect(outcome, MoveOutcome.wrongNumberOrder);
      expect(controller.lastEvent?.type, MoveEventType.wrongOrder);
      expect(controller.lastEvent?.checkpointNumber, 4);
      expect(controller.lastEvent?.expectedCheckpoint, 2);
      expect(controller.path.length, 2);
    });

    test('allows landing on final checkpoint early, flags empty cells, and blocks further extension', () {
      final customLevel = PuzzleLevel(
        id: 'early_3',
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
      final ctrl = GameController(
        repository: SagaLevelRepository.fromLevels([customLevel]),
        autoStartTimer: false,
      );
      addTearDown(ctrl.dispose);

      expect(ctrl.tapCell(const GridCoord(1, 0)), MoveOutcome.advanced);
      expect(ctrl.tapCell(const GridCoord(1, 1)), MoveOutcome.checkpointReached);
      expect(ctrl.tapCell(const GridCoord(1, 2)), MoveOutcome.advanced);
      expect(
        ctrl.tapCell(const GridCoord(2, 2)),
        MoveOutcome.reachedEndWithEmptyCells,
      );

      expect(ctrl.isCompleted, isFalse);
      expect(ctrl.reachedEndWithEmptyCells, isTrue);
      expect(ctrl.unfilledCells.length, 4);
      expect(ctrl.lastEvent?.type, MoveEventType.reachedEndIncomplete);
      expect(ctrl.tapCell(const GridCoord(2, 1)), MoveOutcome.blocked);

      expect(ctrl.tapCell(const GridCoord(1, 2)), MoveOutcome.backtracked);
      expect(ctrl.reachedEndWithEmptyCells, isFalse);
    });

    test('completes level, unlocks next sequential level, records best hints, and handles final level', () async {
      final emitted = <MoveEvent>[];
      final sub = controller.events.listen(emitted.add);
      addTearDown(sub.cancel);

      // Level 2 is locked before winning Level 1.
      expect(controller.isLevelUnlocked(2), isFalse);
      expect(controller.loadLevel(2), isFalse);
      expect(controller.currentLevelNumber, 1);

      final sol = controller.level.canonicalSolution;
      controller.beginDragAt(sol.first);
      for (var i = 1; i < sol.length - 1; i++) {
        final out = controller.dragEnter(sol[i]);
        expect(
          out == MoveOutcome.advanced || out == MoveOutcome.checkpointReached,
          isTrue,
        );
      }
      final winOut = controller.dragEnter(sol.last);
      controller.endDrag();

      expect(winOut, MoveOutcome.won);
      expect(controller.isCompleted, isTrue);
      expect(controller.fillProgress, 1.0);
      expect(controller.remainingCellsCount, 0);
      expect(controller.lastEvent?.type, MoveEventType.levelWon);
      expect(controller.isLevelCompleted(1), isTrue);
      expect(controller.isLevelUnlocked(2), isTrue);
      expect(controller.highestUnlockedLevel, 2);
      expect(controller.progress.currentLevel, 2);
      expect(controller.progress.inProgress, isNull);
      expect(controller.progress.bestHintsForLevel(1), 0);

      await Future<void>.delayed(Duration.zero);
      expect(emitted.any((e) => e.type == MoveEventType.levelWon), isTrue);

      // nextLevel loads unlocked Level 2 cleanly.
      expect(controller.nextLevel(), isTrue);
      expect(controller.currentLevelNumber, 2);

      // Final level behavior (Level 5 of 5):
      expect(controller.loadLevel(5, allowLocked: true), isTrue);
      expect(controller.isFinalLevel, isTrue);
      expect(controller.hasNextLevel, isFalse);
      expect(controller.nextLevel(), isFalse);
    });

    test('supports 1-step drag backtrack, 2-step tail backtrack, tap rewind, and prevents accidental full wipe', () {
      final sol = controller.level.canonicalSolution;
      controller.beginDragAt(sol[0]);
      for (var i = 1; i <= 5; i++) {
        controller.dragEnter(sol[i]);
      }
      expect(controller.dragEnter(const GridCoord(0, 0)), MoveOutcome.blocked);
      expect(controller.path.length, 6);

      expect(controller.dragEnter(const GridCoord(1, 1)), MoveOutcome.backtracked);
      expect(controller.path.length, 5);

      expect(controller.dragEnter(const GridCoord(0, 2)), MoveOutcome.backtracked);
      expect(controller.path.length, 3);
      controller.endDrag();

      expect(controller.tapCell(const GridCoord(0, 0)), MoveOutcome.backtracked);
      expect(controller.path, const [GridCoord(0, 0)]);
    });

    test('supports fast corner-cutting assist only when bridge is unique, plus straight 2-cell skip', () {
      controller.beginDragAt(const GridCoord(0, 0));
      final skipOutcome = controller.dragEnter(const GridCoord(0, 2));
      expect(skipOutcome, MoveOutcome.checkpointReached);
      expect(controller.path, const [
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);

      final cornerOutcome = controller.dragEnter(const GridCoord(1, 1));
      expect(cornerOutcome, MoveOutcome.checkpointReached);
      expect(controller.path, const [
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
        GridCoord(1, 2),
        GridCoord(1, 1),
      ]);
      expect(controller.highestVisitedCheckpoint, 4);
      controller.endDrag();

      final openLevel = PuzzleLevel(
        id: 'open_3x3',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(2, 2): 2,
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
      final openCtrl = GameController(
        repository: SagaLevelRepository.fromLevels([openLevel]),
        autoStartTimer: false,
      );
      addTearDown(openCtrl.dispose);

      openCtrl.beginDragAt(const GridCoord(0, 0));
      expect(openCtrl.dragEnter(const GridCoord(1, 1)), MoveOutcome.blocked);
      expect(openCtrl.path.length, 1);
      openCtrl.endDrag();
    });

    test('groups drag strokes for undo, drops no-op strokes, and allows undoing reset', () {
      controller.beginDragAt(const GridCoord(0, 0));
      controller.dragEnter(const GridCoord(0, 1));
      controller.dragEnter(const GridCoord(0, 2));
      controller.dragEnter(const GridCoord(1, 2));
      controller.endDrag();
      expect(controller.path.length, 4);
      expect(controller.canUndo, isTrue);

      controller.beginDragAt(const GridCoord(1, 2));
      controller.dragEnter(const GridCoord(1, 1));
      controller.dragEnter(const GridCoord(1, 2));
      controller.endDrag();
      expect(controller.path.length, 4);

      expect(controller.undo(), isTrue);
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.canUndo, isFalse);

      controller.tapCell(const GridCoord(0, 1));
      controller.tapCell(const GridCoord(0, 2));
      expect(controller.reset(), isTrue);
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.undo(), isTrue);
      expect(controller.path.length, 3);
    });

    test('requestHint illuminates next steps, consumes them, and rewinds dead-ends automatically', () {
      controller.tapCell(const GridCoord(1, 0));
      controller.tapCell(const GridCoord(2, 0));
      expect(controller.path.length, 3);

      final hint = controller.requestHint(maxSteps: 2);
      expect(hint, isNotNull);
      expect(hint!.requiresRewind, isTrue);
      expect(controller.hintsUsed, 1);
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.activeHint?.suggestedNextCells, const [
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);

      controller.tapCell(const GridCoord(0, 1));
      expect(controller.activeHint?.suggestedNextCells, const [GridCoord(0, 2)]);

      controller.tapCell(const GridCoord(0, 2));
      expect(controller.activeHint, isNull);

      controller.requestHint(maxSteps: 2);
      expect(controller.activeHint, isNotNull);
      controller.tapCell(const GridCoord(0, 1));
      expect(controller.activeHint, isNull);
    });

    test('starts immediately on initialProgress.currentLevel and restores valid inProgress (ignoring corrupt snapshot)', () {
      final level3 = repo.levelByNumber(3);
      final validSnap = InProgressSnapshot(
        levelNumber: 3,
        path: level3.canonicalSolution.sublist(0, 4),
        elapsedSeconds: 19,
        hintsUsed: 2,
      );
      final preloaded = LevelProgress(
        currentLevel: 3,
        highestUnlockedLevel: 3,
        completedLevels: const {1, 2},
        bestTimesSeconds: const {1: 8, 2: 11},
        inProgress: validSnap,
      );

      final resumed = GameController(
        repository: repo,
        initialProgress: preloaded,
        autoStartTimer: false,
      );
      addTearDown(resumed.dispose);

      expect(resumed.currentLevelNumber, 3);
      expect(resumed.path, level3.canonicalSolution.sublist(0, 4));
      expect(resumed.elapsedSeconds, 19);
      expect(resumed.hintsUsed, 2);
      expect(resumed.highestVisitedCheckpoint, 3);

      // Corrupt inProgress (diagonal illegal jump) must be safely ignored without
      // losing currentLevel or unlocked levels!
      final corruptSnap = InProgressSnapshot(
        levelNumber: 3,
        path: const [GridCoord(0, 0), GridCoord(2, 2)],
        elapsedSeconds: 50,
        hintsUsed: 3,
      );
      final safeCtrl = GameController(
        repository: repo,
        initialProgress: preloaded.copyWith(inProgress: corruptSnap),
        autoStartTimer: false,
      );
      addTearDown(safeCtrl.dispose);

      expect(safeCtrl.currentLevelNumber, 3);
      expect(safeCtrl.highestUnlockedLevel, 3);
      expect(safeCtrl.path, [level3.startCoord]);
      expect(safeCtrl.elapsedSeconds, 0);
      expect(safeCtrl.hintsUsed, 0);
    });

    test('manages timer start, pause, resume, and stop on win safely', () {
      fakeAsync((async) {
        final timedCtrl = GameController(
          repository: repo,
          storage: InMemoryStorageService(),
          autoStartTimer: true,
        );

        expect(timedCtrl.isTimerRunning, isTrue);
        expect(timedCtrl.elapsedSeconds, 0);

        async.elapse(const Duration(seconds: 4));
        expect(timedCtrl.elapsedSeconds, 4);

        timedCtrl.pauseTimer();
        expect(timedCtrl.isTimerRunning, isFalse);
        async.elapse(const Duration(seconds: 5));
        expect(timedCtrl.elapsedSeconds, 4);

        timedCtrl.resumeTimer();
        expect(timedCtrl.isTimerRunning, isTrue);
        async.elapse(const Duration(seconds: 3));
        expect(timedCtrl.elapsedSeconds, 7);

        final sol = timedCtrl.level.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          timedCtrl.tapCell(sol[i]);
        }
        expect(timedCtrl.isCompleted, isTrue);
        expect(timedCtrl.isTimerRunning, isFalse);
        async.elapse(const Duration(seconds: 10));
        expect(timedCtrl.elapsedSeconds, 7);

        timedCtrl.dispose();
      });
    });
  });
}
