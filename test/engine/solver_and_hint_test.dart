import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/hint_engine.dart';
import 'package:dots/levels/campaign_levels.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HamiltonianSolver', () {
    test('validates legal and illegal prefixes accurately', () {
      final level = CampaignLevels.all[0]; // 3x3, 1=(0,0), 2=(0,2), 3=(1,2), 4=(1,1), 5=(2,2)

      expect(HamiltonianSolver.isValidPrefix(level, []), isFalse);
      expect(HamiltonianSolver.isValidPrefix(level, [const GridCoord(0, 1)]), isFalse);
      expect(HamiltonianSolver.isValidPrefix(level, [const GridCoord(0, 0)]), isTrue);
      // Diagonal jump
      expect(
        HamiltonianSolver.isValidPrefix(
          level,
          [const GridCoord(0, 0), const GridCoord(1, 1)],
        ),
        isFalse,
      );
      // Duplicate cell
      expect(
        HamiltonianSolver.isValidPrefix(
          level,
          [const GridCoord(0, 0), const GridCoord(0, 1), const GridCoord(0, 0)],
        ),
        isFalse,
      );
      // Out-of-order checkpoint: (0,0)=1 -> (1,0) -> (1,1)=4 (skipping 2 and 3)
      expect(
        HamiltonianSolver.isValidPrefix(
          level,
          [const GridCoord(0, 0), const GridCoord(1, 0), const GridCoord(1, 1)],
        ),
        isFalse,
      );
    });

    test('solves rectangular boards cleanly (3x4)', () {
      final rectLevel = PuzzleLevel(
        id: 'rect_3x4',
        levelNumber: 1,
        rows: 3,
        cols: 4,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(0, 3): 2,
          const GridCoord(1, 1): 3,
          const GridCoord(2, 3): 4,
        },
        canonicalSolution: const <GridCoord>[
          GridCoord(0, 0),
          GridCoord(0, 1),
          GridCoord(0, 2),
          GridCoord(0, 3),
          GridCoord(1, 3),
          GridCoord(1, 2),
          GridCoord(1, 1),
          GridCoord(1, 0),
          GridCoord(2, 0),
          GridCoord(2, 1),
          GridCoord(2, 2),
          GridCoord(2, 3),
        ],
      );

      expect(rectLevel.isValidStructure, isTrue);
      final result = HamiltonianSolver.solveFromPrefix(
        rectLevel,
        const [GridCoord(0, 0), GridCoord(0, 1)],
      );
      expect(result.isSolved, isTrue);
      expect(HamiltonianSolver.isValidFullSolution(rectLevel, result.solution!), isTrue);
    });

    test('detects disconnected dead-ends and early end-checkpoint landings', () {
      final level = CampaignLevels.all[5]; // Level 6 (5x5)
      // Starting at (4,2)=1, going left to (4,1) isolates (4,3)/(4,4) or blocks spiral:
      // Actually let's test an explicit known dead-end on Level 1:
      // Level 1: 1=(0,0), 2=(0,2), 3=(1,2), 4=(1,1), 5=(2,2).
      // Going (0,0) -> (1,0) -> (2,0) leaves (0,1) isolated unless returning via 4 which isn't allowed yet!
      final l1 = CampaignLevels.all[0];
      final deadEnd = HamiltonianSolver.solveFromPrefix(
        l1,
        const [GridCoord(0, 0), GridCoord(1, 0), GridCoord(2, 0)],
      );
      expect(deadEnd.isSolved, isFalse);

      // Early landing on final number (2,2)=5 on a tiny 3x3 custom level:
      final earlyEndLevel = PuzzleLevel(
        id: 'early_end',
        levelNumber: 1,
        rows: 3,
        cols: 3,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(0, 1): 2,
          const GridCoord(0, 2): 3,
        },
        canonicalSolution: const <GridCoord>[
          GridCoord(0, 0),
          GridCoord(1, 0),
          GridCoord(2, 0),
          GridCoord(2, 1),
          GridCoord(1, 1),
          GridCoord(0, 1),
          GridCoord(1, 2), // Wait: make valid orthogonal canonical
        ],
      );
      // Verify invalid canonical returns false on isValidStructure:
      expect(earlyEndLevel.isValidStructure, isFalse);

      // Valid level where player lands on final checkpoint 2 early:
      final validEarlyEnd = PuzzleLevel(
        id: 'valid_early_end',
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
      expect(validEarlyEnd.isValidStructure, isTrue);

      final prematureEnd = HamiltonianSolver.solveFromPrefix(
        validEarlyEnd,
        const [
          GridCoord(0, 0),
          GridCoord(1, 0),
          GridCoord(1, 1),
          GridCoord(1, 2),
          GridCoord(2, 2), // Reached 3 with 4 cells empty!
        ],
      );
      expect(prematureEnd.isSolved, isFalse);

      // Level 6 solves fast from start
      final l6Res = HamiltonianSolver.solveFromPrefix(level, [level.startCoord]);
      expect(l6Res.isSolved, isTrue);
      expect(l6Res.hitBudget, isFalse);
    });

    test('respects maxNodes budget without hanging on sparse 6x6 board', () {
      // Sparse 6x6 with only 2 checkpoints (adversarial search space if unconstrained).
      final sparse6x6 = PuzzleLevel(
        id: 'sparse_6x6',
        levelNumber: 1,
        rows: 6,
        cols: 6,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(5, 5): 2, // Wait: 6x6 has 36 cells (even), (0,0) even -> must end on ODD!
        },
        canonicalSolution: const <GridCoord>[],
      );

      // Impossible parity on 6x6 -> pruned instantly in 0 nodes!
      final parityRes = HamiltonianSolver.solveFromPrefix(
        sparse6x6,
        const [GridCoord(0, 0)],
        maxNodes: 500,
      );
      expect(parityRes.isSolved, isFalse);
      expect(parityRes.nodesVisited, 0);

      // Solvable/budget-bounded 6x6 with valid opposite parity:
      final validParity6x6 = PuzzleLevel(
        id: 'valid_6x6',
        levelNumber: 1,
        rows: 6,
        cols: 6,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(5, 0): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );
      final budgetRes = HamiltonianSolver.solveFromPrefix(
        validParity6x6,
        const [GridCoord(0, 0)],
        maxNodes: 1500,
      );
      expect(budgetRes.nodesVisited, lessThanOrEqualTo(1501));
    });
  });

  group('HintEngine', () {
    test('uses O(n) canonical fast path when player is on canonical prefix', () {
      final level = CampaignLevels.all[5]; // Level 6
      final prefix = level.canonicalSolution.sublist(0, 5);

      final hint = HintEngine.computeHint(level, prefix, maxSteps: 3);
      expect(hint.requiresRewind, isFalse);
      expect(hint.rewindToIndex, 4);
      expect(hint.isFromCanonical, isTrue);
      expect(hint.suggestedNextCells, level.canonicalSolution.sublist(5, 8));
    });

    test('respects a player creative alternate route when still solvable', () {
      // Build a 3x3 level with TWO distinct valid Hamiltonian solutions from (0,0) to (2,2):
      // Solution A (canonical): (0,0)-(0,1)-(0,2)-(1,2)-(1,1)-(1,0)-(2,0)-(2,1)-(2,2)
      // Solution B (alternate): (0,0)-(1,0)-(2,0)-(2,1)-(1,1)-(0,1)-(0,2)-(1,2)-(2,2)
      final multiSolLevel = PuzzleLevel(
        id: 'multi_sol_3x3',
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

      expect(HamiltonianSolver.countSolutions(multiSolLevel, limit: 5), greaterThanOrEqualTo(2));

      // Player goes DOWN first instead of RIGHT (alternate route!).
      const alternatePrefix = <GridCoord>[
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
      ];
      final hint = HintEngine.computeHint(multiSolLevel, alternatePrefix, maxSteps: 3);

      expect(hint.requiresRewind, isFalse);
      expect(hint.isFromCanonical, isFalse);
      expect(hint.rewindToIndex, 2);
      expect(hint.suggestedNextCells.length, 3);
      expect(hint.suggestedNextCells.first, const GridCoord(2, 1));
      expect(hint.fullSolutionFromPrefix, isNotNull);
      expect(
        HamiltonianSolver.isValidFullSolution(
          multiSolLevel,
          hint.fullSolutionFromPrefix!,
        ),
        isTrue,
      );
      expect(hint.fullSolutionFromPrefix!.sublist(0, 3), alternatePrefix);
    });

    test('finds exact longest solvable prefix on dead-end and suggests rewind', () {
      final level = CampaignLevels.all[0]; // Level 1 (unique solution)
      // Canonical: (0,0)-(0,1)-(0,2)-(1,2)-(1,1)-(1,0)-(2,0)-(2,1)-(2,2)
      // Player goes right 2 steps? Wait: from (0,0)->(1,0)->(2,0)->(2,1) is dead-end right at index 1!
      const deadEnd1 = <GridCoord>[
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(2, 1),
      ];
      final hint1 = HintEngine.computeHint(level, deadEnd1, maxSteps: 2);
      expect(hint1.requiresRewind, isTrue);
      expect(hint1.rewindToIndex, 0); // Only (0,0) is solvable!
      expect(hint1.suggestedNextCells, const [GridCoord(0, 1), GridCoord(0, 2)]);

      // Also test diverging AFTER a valid alternate prefix!
      // On multiSolLevel above, (0,0)-(1,0)-(2,0)-(2,1)-(1,1) is valid,
      // then stepping to (1,2) instead of (0,1) creates a dead end!
      final multiSolLevel = PuzzleLevel(
        id: 'multi_sol_dead_end',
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
        GridCoord(1, 1), // Valid alternate prefix through index 4!
        GridCoord(1, 2), // Wrong turn: strands (0,1) & (0,2)
        GridCoord(2, 2), // Lands on 3 early!
      ];
      final hint2 = HintEngine.computeHint(multiSolLevel, alternateDeadEnd, maxSteps: 3);
      expect(hint2.requiresRewind, isTrue);
      // Must keep player's creative alternate prefix up to index 4 ((1,1)) rather than rewinding all the way to 0!
      expect(hint2.rewindToIndex, 4);
      expect(
        hint2.suggestedNextCells,
        const [GridCoord(0, 1), GridCoord(0, 2), GridCoord(1, 2)],
      );
    });

    test('returns empty suggestion with no rewind when puzzle is already complete', () {
      final level = CampaignLevels.all[0];
      final hint = HintEngine.computeHint(level, level.canonicalSolution);
      expect(hint.requiresRewind, isFalse);
      expect(hint.suggestedNextCells, isEmpty);
      expect(hint.nextCell, isNull);
    });
  });
}
