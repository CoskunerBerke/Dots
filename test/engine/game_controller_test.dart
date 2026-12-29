import 'package:dots/engine/game_controller.dart';
import 'package:dots/levels/campaign_levels.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GameController core rules & gestures', () {
    late GameController controller;

    setUp(() {
      controller = GameController(
        storage: InMemoryStorageService(),
        autoStartTimer: false,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    test('starts pre-anchored at checkpoint 1 and extends by drag or tap', () {
      final start = controller.level.startCoord;
      expect(controller.path, [start]);
      expect(controller.highestVisitedCheckpoint, 1);
      expect(controller.nextExpectedCheckpoint, 2);
      expect(controller.isCompleted, isFalse);

      // Drag from 1 -> (0,1) -> (0,2)[2]
      expect(controller.beginDragAt(start), MoveOutcome.noop);
      expect(controller.dragEnter(const GridCoord(0, 1)), MoveOutcome.advanced);
      expect(controller.dragEnter(const GridCoord(0, 2)), MoveOutcome.checkpointReached);
      controller.endDrag();

      expect(controller.path, const [
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);
      expect(controller.highestVisitedCheckpoint, 2);
      expect(controller.nextExpectedCheckpoint, 3);

      // Tap adjacent cell (1,2)[3]
      expect(controller.tapCell(const GridCoord(1, 2)), MoveOutcome.checkpointReached);
      expect(controller.highestVisitedCheckpoint, 3);
    });

    test('enforces strict checkpoint ordering and emits wrongOrder event', () {
      // Level 1: 1=(0,0), 4=(1,1)
      expect(controller.tapCell(const GridCoord(1, 0)), MoveOutcome.advanced);
      final outcome = controller.tapCell(const GridCoord(1, 1)); // checkpoint 4!
      expect(outcome, MoveOutcome.wrongNumberOrder);
      expect(controller.lastEvent?.type, MoveEventType.wrongOrder);
      expect(controller.lastEvent?.checkpointNumber, 4);
      expect(controller.lastEvent?.expectedCheckpoint, 2);
      expect(controller.path.length, 2);
    });

    test('allows landing on final checkpoint early, flags empty cells, and blocks further extension', () {
      // Custom 3x3 level where reaching 3 early is possible:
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
        campaignLevels: [customLevel],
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

      // Cannot extend past final checkpoint 3!
      expect(ctrl.tapCell(const GridCoord(2, 1)), MoveOutcome.blocked);

      // Backtracking off 3 clears reachedEndWithEmptyCells cleanly.
      expect(ctrl.tapCell(const GridCoord(1, 2)), MoveOutcome.backtracked);
      expect(ctrl.reachedEndWithEmptyCells, isFalse);
    });

    test('completes level when full board is covered and ends on maxNumber', () async {
      final emitted = <MoveEvent>[];
      final sub = controller.events.listen(emitted.add);
      addTearDown(sub.cancel);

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

      await Future<void>.delayed(Duration.zero);
      expect(emitted.any((e) => e.type == MoveEventType.levelWon), isTrue);
      expect(controller.progress.isCampaignLevelCompleted(1), isTrue);
    });

    test('supports 1-step drag backtrack, 2-step tail backtrack, tap rewind, and prevents accidental full wipe', () {
      // Build path along Level 1 canonical up to index 6:
      // (0,0)-(0,1)-(0,2)-(1,2)-(1,1)-(1,0)-(2,0)
      final sol = controller.level.canonicalSolution;
      controller.beginDragAt(sol[0]);
      for (var i = 1; i <= 5; i++) {
        controller.dragEnter(sol[i]);
      }
      // Head is now (1,0), directly adjacent to path[0]=(0,0)!
      // Brushing (0,0) during drag must NOT accidentally wipe the entire path!
      expect(controller.dragEnter(const GridCoord(0, 0)), MoveOutcome.blocked);
      expect(controller.path.length, 6);

      // 1-step backtrack onto path[4]=(1,1) works cleanly.
      expect(controller.dragEnter(const GridCoord(1, 1)), MoveOutcome.backtracked);
      expect(controller.path.length, 5);

      // Fast 2-step diagonal backtrack from (1,1) to path[2]=(0,2) works cleanly.
      expect(controller.dragEnter(const GridCoord(0, 2)), MoveOutcome.backtracked);
      expect(controller.path.length, 3);
      controller.endDrag();

      // Tapping an earlier cell (0,0) intentionally rewinds all the way to index 0!
      expect(controller.tapCell(const GridCoord(0, 0)), MoveOutcome.backtracked);
      expect(controller.path, const [GridCoord(0, 0)]);
    });

    test('supports fast corner-cutting assist only when bridge is unique, plus straight 2-cell skip', () {
      // Level 1: 1=(0,0), 2=(0,2), 3=(1,2), 4=(1,1), 5=(2,2)
      // At (0,0), straight 2-cell skip to (0,2) via (0,1) should succeed!
      controller.beginDragAt(const GridCoord(0, 0));
      final skipOutcome = controller.dragEnter(const GridCoord(0, 2));
      expect(skipOutcome, MoveOutcome.checkpointReached);
      expect(controller.path, const [
        GridCoord(0, 0),
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);

      // Now at (0,2), diagonal move to (1,1)[4]:
      // Bridge b1=(0,1) is ALREADY VISITED!
      // Bridge b2=(1,2)[3] is valid nextExpected (3), and then (1,1)[4] is valid nextExpected (4)!
      // Exactly ONE bridge is valid -> corner-cut steps through (1,2) AND (1,1)!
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

      // Now test AMBIGUOUS diagonal (2 valid bridges): must be rejected!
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
        campaignLevels: [openLevel],
        autoStartTimer: false,
      );
      addTearDown(openCtrl.dispose);

      openCtrl.beginDragAt(const GridCoord(0, 0));
      // From (0,0) to (1,1), BOTH (0,1) and (1,0) are valid bridges -> ambiguous -> blocked!
      expect(openCtrl.dragEnter(const GridCoord(1, 1)), MoveOutcome.blocked);
      expect(openCtrl.path.length, 1);
      openCtrl.endDrag();
    });

    test('groups drag strokes for undo, drops no-op strokes, and allows undoing reset', () {
      // Stroke 1: drag 3 cells in one stroke
      controller.beginDragAt(const GridCoord(0, 0));
      controller.dragEnter(const GridCoord(0, 1));
      controller.dragEnter(const GridCoord(0, 2));
      controller.dragEnter(const GridCoord(1, 2));
      controller.endDrag();
      expect(controller.path.length, 4);
      expect(controller.canUndo, isTrue);

      // Stroke 2: drag forward then drag back to exact same cell -> no-op stroke!
      controller.beginDragAt(const GridCoord(1, 2));
      controller.dragEnter(const GridCoord(1, 1));
      controller.dragEnter(const GridCoord(1, 2));
      controller.endDrag();
      expect(controller.path.length, 4);

      // Single undo restores all of Stroke 1!
      expect(controller.undo(), isTrue);
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.canUndo, isFalse);

      // Tap forward twice, then Reset, then Undo restores pre-reset path!
      controller.tapCell(const GridCoord(0, 1));
      controller.tapCell(const GridCoord(0, 2));
      expect(controller.reset(), isTrue);
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.undo(), isTrue);
      expect(controller.path.length, 3);
    });

    test('requestHint illuminates next steps, consumes them, and rewinds dead-ends automatically', () {
      // Dead-end on Level 1: (0,0) -> (1,0) -> (2,0)
      controller.tapCell(const GridCoord(1, 0));
      controller.tapCell(const GridCoord(2, 0));
      expect(controller.path.length, 3);

      final hint = controller.requestHint(maxSteps: 2);
      expect(hint, isNotNull);
      expect(hint!.requiresRewind, isTrue);
      expect(controller.hintsUsed, 1);
      // Dead-end tail automatically rewound to (0,0)!
      expect(controller.path, const [GridCoord(0, 0)]);
      expect(controller.activeHint?.suggestedNextCells, const [
        GridCoord(0, 1),
        GridCoord(0, 2),
      ]);

      // Following step 1 trims activeHint to remaining step 2.
      controller.tapCell(const GridCoord(0, 1));
      expect(controller.activeHint?.suggestedNextCells, const [GridCoord(0, 2)]);

      // Following step 2 clears activeHint automatically!
      controller.tapCell(const GridCoord(0, 2));
      expect(controller.activeHint, isNull);

      // Deviating from an active hint clears it immediately.
      controller.requestHint(maxSteps: 2);
      expect(controller.activeHint, isNotNull);
      controller.tapCell(const GridCoord(0, 1)); // backtrack away from suggestion
      expect(controller.activeHint, isNull);
    });

    test('navigates campaign levels and transitions seamlessly into Endless Mode', () {
      expect(controller.mode, GameMode.campaign);
      expect(controller.campaignIndex, 0);
      expect(controller.hasNextCampaignLevel, isTrue);

      controller.loadCampaignLevel(CampaignLevels.all.length - 1);
      expect(controller.campaignIndex, 9);
      expect(controller.level.id, 'campaign_10');
      expect(controller.hasNextCampaignLevel, isFalse);

      // Advancing past final campaign level starts Endless Mode.
      controller.nextLevel();
      expect(controller.mode, GameMode.endless);
      expect(controller.endlessIndex, 1);
      expect(controller.level.isValidStructure, isTrue);

      controller.startEndlessLevel(gridSize: 5, seed: 9999);
      expect(controller.level.rows, 5);
      expect(controller.level.cols, 5);
      expect(controller.level.seed, 9999);
    });

    test('manages timer start, pause, resume, and stop on win safely', () {
      fakeAsync((async) {
        final timedCtrl = GameController(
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

        // Win stops the timer immediately.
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
