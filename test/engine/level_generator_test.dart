import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/level_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LevelGenerator', () {
    test('generates 45+ valid, solvable, winding levels across 3x3, 4x4, and 5x5', () {
      final stopwatch = Stopwatch()..start();

      // 15 seeds of 3x3 (5 dots)
      for (var seed = 100; seed < 115; seed++) {
        final level = LevelGenerator.generate(rows: 3, cols: 3, seed: seed);
        expect(level.rows, 3);
        expect(level.cols, 3);
        expect(level.maxNumber, 5);
        expect(level.isValidStructure, isTrue, reason: '3x3 seed=$seed invalid');
        expect(
          HamiltonianSolver.isValidFullSolution(level, level.canonicalSolution),
          isTrue,
        );
        final solved = HamiltonianSolver.solveFromPrefix(level, [level.startCoord]);
        expect(solved.isSolved, isTrue, reason: '3x3 seed=$seed unsolvable');
      }

      // 15 seeds of 4x4 (6..8 dots)
      for (var seed = 200; seed < 215; seed++) {
        final level = LevelGenerator.generate(rows: 4, cols: 4, seed: seed);
        expect(level.rows, 4);
        expect(level.cols, 4);
        expect(level.maxNumber, inInclusiveRange(6, 8));
        expect(level.isValidStructure, isTrue, reason: '4x4 seed=$seed invalid');
        final solved = HamiltonianSolver.solveFromPrefix(level, [level.startCoord]);
        expect(solved.isSolved, isTrue, reason: '4x4 seed=$seed unsolvable');
      }

      // 15 seeds of 5x5 (7..10 dots)
      for (var seed = 300; seed < 315; seed++) {
        final level = LevelGenerator.generate(rows: 5, cols: 5, seed: seed);
        expect(level.rows, 5);
        expect(level.cols, 5);
        expect(level.maxNumber, inInclusiveRange(7, 10));
        expect(level.isValidStructure, isTrue, reason: '5x5 seed=$seed invalid');
        final solved = HamiltonianSolver.solveFromPrefix(level, [level.startCoord]);
        expect(solved.isSolved, isTrue, reason: '5x5 seed=$seed unsolvable');

        // Confirm winding bends on 5x5
        var turns = 0;
        final sol = level.canonicalSolution;
        for (var i = 1; i < sol.length - 1; i++) {
          final dr1 = sol[i].row - sol[i - 1].row;
          final dc1 = sol[i].col - sol[i - 1].col;
          final dr2 = sol[i + 1].row - sol[i].row;
          final dc2 = sol[i + 1].col - sol[i].col;
          if (dr1 != dr2 || dc1 != dc2) turns++;
        }
        expect(turns, greaterThanOrEqualTo(6), reason: '5x5 seed=$seed too straight');
      }

      stopwatch.stop();
      // 45 generated & solved levels should complete rapidly.
      expect(stopwatch.elapsedMilliseconds, lessThan(10000));
    });

    test('supports rectangular grids and deterministic seeding', () {
      final a = LevelGenerator.generate(
        rows: 3,
        cols: 4,
        checkpointCount: 6,
        seed: 4242,
      );
      final b = LevelGenerator.generate(
        rows: 3,
        cols: 4,
        checkpointCount: 6,
        seed: 4242,
      );
      expect(a, equals(b));
      expect(a.isValidStructure, isTrue);
      expect(a.totalCells, 12);
      expect(a.maxNumber, 6);
    });

    test('generateForEndlessIndex scales grid sizes and respects gridSize override', () {
      final e1 = LevelGenerator.generateForEndlessIndex(1);
      final e2 = LevelGenerator.generateForEndlessIndex(2);
      final e4 = LevelGenerator.generateForEndlessIndex(4);
      final forced4 = LevelGenerator.generateForEndlessIndex(10, gridSize: 4, seed: 777);

      expect(e1.rows, 3);
      expect(e2.rows, 4);
      expect(e4.rows, 5);
      expect(forced4.rows, 4);
      expect(forced4.cols, 4);
      expect(forced4.seed, 777);
      expect(forced4.isValidStructure, isTrue);
    });

    test('rejects invalid dimensions or checkpoint counts', () {
      expect(
        () => LevelGenerator.generate(rows: 1, cols: 3, seed: 1),
        throwsArgumentError,
      );
      expect(
        () => LevelGenerator.generate(rows: 3, cols: 3, checkpointCount: 1, seed: 1),
        throwsArgumentError,
      );
      expect(
        () => LevelGenerator.generate(rows: 3, cols: 3, checkpointCount: 10, seed: 1),
        throwsArgumentError,
      );
    });
  });
}
