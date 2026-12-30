import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/hint_engine.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_levels.dart';

void main() {
  group('HamiltonianSolver', () {
    test('validates legal and illegal prefixes accurately', () {
      final level = TestLevels.level3x3Unique();

      expect(HamiltonianSolver.isValidPrefix(level, []), isFalse);
      expect(
        HamiltonianSolver.isValidPrefix(level, [const GridCoord(0, 1)]),
        isFalse,
      );
      expect(
        HamiltonianSolver.isValidPrefix(level, [const GridCoord(0, 0)]),
        isTrue,
      );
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
      // Out-of-order checkpoint: (0,0)=1 -> (1,0) -> (1,1)=4
      expect(
        HamiltonianSolver.isValidPrefix(
          level,
          [const GridCoord(0, 0), const GridCoord(1, 0), const GridCoord(1, 1)],
        ),
        isFalse,
      );
    });

    test('solves 2x2, rectangular 3x4, 6x6, and 7x7 boards cleanly', () {
      final level2x2 = TestLevels.level2x2();
      expect(
        HamiltonianSolver.solveFromPrefix(level2x2, [level2x2.startCoord]).isSolved,
        isTrue,
      );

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
      expect(
        HamiltonianSolver.isValidFullSolution(rectLevel, result.solution!),
        isTrue,
      );

      // 6x6 and 7x7 boards solve cleanly within recommended largeBoardMaxNodes!
      final level6x6 = TestLevels.serpentineSquare(size: 6, checkpointStride: 4);
      final level7x7 = TestLevels.serpentineSquare(size: 7, checkpointStride: 4);
      expect(
        HamiltonianSolver.recommendedMaxNodesForLevel(level6x6),
        HamiltonianSolver.largeBoardMaxNodes,
      );
      expect(
        HamiltonianSolver.recommendedMaxNodesForLevel(level7x7),
        HamiltonianSolver.largeBoardMaxNodes,
      );

      final res6 = HamiltonianSolver.solveFromPrefix(level6x6, [level6x6.startCoord]);
      final res7 = HamiltonianSolver.solveFromPrefix(level7x7, [level7x7.startCoord]);
      expect(res6.isSolved, isTrue);
      expect(res7.isSolved, isTrue);
      expect(HamiltonianSolver.isValidFullSolution(level6x6, res6.solution!), isTrue);
      expect(HamiltonianSolver.isValidFullSolution(level7x7, res7.solution!), isTrue);
    });

    test('detects disconnected dead-ends and early end-checkpoint landings', () {
      final l1 = TestLevels.level3x3Unique();
      final deadEnd = HamiltonianSolver.solveFromPrefix(
        l1,
        const [GridCoord(0, 0), GridCoord(1, 0), GridCoord(2, 0)],
      );
      expect(deadEnd.isSolved, isFalse);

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
          GridCoord(2, 2),
        ],
      );
      expect(prematureEnd.isSolved, isFalse);

      final spiral = TestLevels.level5x5Spiral();
      final spiralRes = HamiltonianSolver.solveFromPrefix(spiral, [spiral.startCoord]);
      expect(spiralRes.isSolved, isTrue);
      expect(spiralRes.hitBudget, isFalse);
    });

    test('respects maxNodes budget without hanging on sparse 6x6 and 7x7 boards', () {
      final sparse6x6 = PuzzleLevel(
        id: 'sparse_6x6',
        levelNumber: 1,
        rows: 6,
        cols: 6,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(5, 5): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );

      final parityRes = HamiltonianSolver.solveFromPrefix(
        sparse6x6,
        const [GridCoord(0, 0)],
        maxNodes: 500,
      );
      expect(parityRes.isSolved, isFalse);
      expect(parityRes.nodesVisited, 0);

      final validParity7x7 = PuzzleLevel(
        id: 'sparse_7x7',
        levelNumber: 1,
        rows: 7,
        cols: 7,
        checkpoints: <GridCoord, int>{
          const GridCoord(0, 0): 1,
          const GridCoord(6, 6): 2,
        },
        canonicalSolution: const <GridCoord>[],
      );
      final budgetRes = HamiltonianSolver.solveFromPrefix(
        validParity7x7,
        const [GridCoord(0, 0)],
        maxNodes: 1500,
      );
      expect(budgetRes.nodesVisited, lessThanOrEqualTo(1501));
    });
  });

  group('HintEngine', () {
    test('uses O(n) canonical fast path when player is on canonical prefix', () {
      final level = TestLevels.level5x5Spiral();
      final prefix = level.canonicalSolution.sublist(0, 5);

      final hint = HintEngine.computeHint(level, prefix, maxSteps: 3);
      expect(hint.requiresRewind, isFalse);
      expect(hint.rewindToIndex, 4);
      expect(hint.isFromCanonical, isTrue);
      expect(hint.suggestedNextCells, level.canonicalSolution.sublist(5, 8));
    });

    test('respects a player creative alternate route when still solvable', () {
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

      expect(
        HamiltonianSolver.countSolutions(multiSolLevel, limit: 5),
        greaterThanOrEqualTo(2),
      );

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
      final level = TestLevels.level3x3Unique();
      const deadEnd1 = <GridCoord>[
        GridCoord(0, 0),
        GridCoord(1, 0),
        GridCoord(2, 0),
        GridCoord(2, 1),
      ];
      final hint1 = HintEngine.computeHint(level, deadEnd1, maxSteps: 2);
      expect(hint1.requiresRewind, isTrue);
      expect(hint1.rewindToIndex, 0);
      expect(hint1.suggestedNextCells, const [GridCoord(0, 1), GridCoord(0, 2)]);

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
        GridCoord(1, 1),
        GridCoord(1, 2),
        GridCoord(2, 2),
      ];
      final hint2 = HintEngine.computeHint(multiSolLevel, alternateDeadEnd, maxSteps: 3);
      expect(hint2.requiresRewind, isTrue);
      expect(hint2.rewindToIndex, 4);
      expect(
        hint2.suggestedNextCells,
        const [GridCoord(0, 1), GridCoord(0, 2), GridCoord(1, 2)],
      );
    });

    test('returns quickly and safely on 7x7 dead-ends under bounded budget', () {
      final level7 = TestLevels.serpentineSquare(size: 7, checkpointStride: 4);
      final deadEnd7 = <GridCoord>[
        const GridCoord(0, 0),
        const GridCoord(1, 0),
        const GridCoord(2, 0),
        const GridCoord(3, 0),
      ];
      final sw = Stopwatch()..start();
      final hint = HintEngine.computeHint(level7, deadEnd7, maxSteps: 3);
      sw.stop();

      expect(hint.suggestedNextCells, isNotEmpty);
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('returns empty suggestion with no rewind when puzzle is already complete', () {
      final level = TestLevels.level3x3Unique();
      final hint = HintEngine.computeHint(level, level.canonicalSolution);
      expect(hint.requiresRewind, isFalse);
      expect(hint.suggestedNextCells, isEmpty);
      expect(hint.nextCell, isNull);
    });
  });
}
