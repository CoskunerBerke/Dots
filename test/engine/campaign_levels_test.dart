import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/levels/campaign_levels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CampaignLevels', () {
    test('contains 10 progressive levels with exact dimensions and checkpoint counts', () {
      expect(CampaignLevels.all.length, 10);

      final expectedSpecs = <(int, int, int)>[
        (3, 3, 5), // Level 1
        (3, 3, 5), // Level 2
        (4, 4, 6), // Level 3
        (4, 4, 7), // Level 4
        (4, 4, 8), // Level 5
        (5, 5, 7), // Level 6 (mockup homage)
        (5, 5, 8), // Level 7
        (5, 5, 9), // Level 8
        (5, 5, 10), // Level 9
        (5, 5, 10), // Level 10
      ];

      for (var i = 0; i < expectedSpecs.length; i++) {
        final level = CampaignLevels.all[i];
        final (rows, cols, maxNum) = expectedSpecs[i];
        expect(level.levelNumber, i + 1, reason: 'Level ${i + 1} number');
        expect(level.rows, rows, reason: 'Level ${i + 1} rows');
        expect(level.cols, cols, reason: 'Level ${i + 1} cols');
        expect(level.maxNumber, maxNum, reason: 'Level ${i + 1} maxNumber');
        expect(level.checkpoints.length, maxNum);
      }
    });

    test('every campaign level is structurally valid, solvable, and non-trivial', () {
      for (final level in CampaignLevels.all) {
        expect(
          level.isValidStructure,
          isTrue,
          reason: '${level.id} failed isValidStructure',
        );
        expect(
          HamiltonianSolver.isValidFullSolution(level, level.canonicalSolution),
          isTrue,
          reason: '${level.id} canonicalSolution failed validation',
        );

        final solverResult = HamiltonianSolver.solveFromPrefix(
          level,
          [level.startCoord],
        );
        expect(
          solverResult.isSolved,
          isTrue,
          reason: '${level.id} could not be solved by HamiltonianSolver',
        );
        expect(
          HamiltonianSolver.isValidFullSolution(level, solverResult.solution!),
          isTrue,
          reason: '${level.id} solver solution failed validation',
        );

        // Ensure level has multiple bends (non-trivial layout).
        var turns = 0;
        final sol = level.canonicalSolution;
        for (var i = 1; i < sol.length - 1; i++) {
          final dr1 = sol[i].row - sol[i - 1].row;
          final dc1 = sol[i].col - sol[i - 1].col;
          final dr2 = sol[i + 1].row - sol[i].row;
          final dc2 = sol[i + 1].col - sol[i].col;
          if (dr1 != dr2 || dc1 != dc2) {
            turns++;
          }
        }
        expect(
          turns,
          greaterThanOrEqualTo(3),
          reason: '${level.id} should have winding bends',
        );

        // Verify solution count is positive and reasonably constrained.
        final solutions = HamiltonianSolver.countSolutions(level, limit: 25);
        expect(solutions, greaterThanOrEqualTo(1));
      }
    });
  });
}
