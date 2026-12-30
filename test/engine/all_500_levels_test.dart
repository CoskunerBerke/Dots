import 'dart:io';

import 'package:dots/engine/game_controller.dart';
import 'package:dots/engine/hamiltonian_solver.dart';
import 'package:dots/engine/hint_engine.dart';
import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SagaLevelRepository repo;

  setUpAll(() {
    final file = File('assets/levels/levels_500.json');
    expect(
      file.existsSync(),
      isTrue,
      reason: 'assets/levels/levels_500.json must exist',
    );
    repo = SagaLevelRepository.fromJsonString(
      file.readAsStringSync(),
      expectedCount: 500,
    );
  });

  group('All 500 bundled Saga levels (assets/levels/levels_500.json)', () {
    test('loads all 500 levels with exact tier grid progression, <= 16 checkpoints, and monotonic difficulty', () {
      expect(repo.totalLevels, 500);
      expect(repo.maxCheckpointNumber, lessThanOrEqualTo(16));

      var previousDifficulty = 0;
      for (var n = 1; n <= 500; n++) {
        final level = repo.levelByNumber(n);
        expect(level.levelNumber, n);

        final int expectedSize;
        if (n <= 8) {
          expectedSize = 2;
        } else if (n <= 40) {
          expectedSize = 3;
        } else if (n <= 125) {
          expectedSize = 4;
        } else if (n <= 275) {
          expectedSize = 5;
        } else if (n <= 420) {
          expectedSize = 6;
        } else {
          expectedSize = 7;
        }

        expect(level.rows, expectedSize, reason: 'Level $n rows');
        expect(level.cols, expectedSize, reason: 'Level $n cols');
        expect(
          level.maxNumber,
          inInclusiveRange(2, 16),
          reason: 'Level $n checkpoint count out of 2..16',
        );
        expect(
          level.difficulty,
          inInclusiveRange(1, 100),
          reason: 'Level $n difficulty out of 1..100',
        );
        expect(
          level.difficulty,
          greaterThanOrEqualTo(previousDifficulty),
          reason: 'Level $n difficulty regressed ($previousDifficulty -> ${level.difficulty})',
        );
        previousDifficulty = level.difficulty;
      }

      // Paginated range slicing works cleanly across boundaries.
      expect(repo.levelsInRange(1, 50).length, 50);
      expect(repo.levelsInRange(451, 500).length, 50);
      expect(repo.levelsInRange(490, 520).length, 11);
    });

    test('every single level 1..500 is structurally valid, Hamiltonian-verified, and has zero duplicate fingerprints', () {
      final cpFingerprints = <String>{};
      final solFingerprints = <String>{};

      for (var n = 1; n <= 500; n++) {
        final level = repo.levelByNumber(n);
        expect(
          level.isValidStructure,
          isTrue,
          reason: 'Level $n failed isValidStructure',
        );
        expect(
          HamiltonianSolver.isValidFullSolution(level, level.canonicalSolution),
          isTrue,
          reason: 'Level $n canonicalSolution failed Hamiltonian validation',
        );

        final cpPairs = level.coordByNumber.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        final cpKey =
            '${level.rows}x${level.cols}|${cpPairs.map((e) => '${e.key}:${e.value.toIndex(level.cols)}').join(',')}';
        expect(
          cpFingerprints.add(cpKey),
          isTrue,
          reason: 'Duplicate checkpoint layout detected at Level $n',
        );

        final solKey =
            '${level.rows}x${level.cols}|${level.canonicalSolution.map((c) => c.toIndex(level.cols)).join(',')}';
        expect(
          solFingerprints.add(solKey),
          isTrue,
          reason: 'Duplicate canonical solution detected at Level $n',
        );
      }

      expect(cpFingerprints.length, 500);
      expect(solFingerprints.length, 500);
    });

    test('HintEngine produces fast, valid start, mid-path, and dead-end hints across every tier (2x2..7x7)', () {
      const sampleLevels = <int>[
        1, 5, 8, // 2x2
        9, 25, 40, // 3x3
        41, 80, 125, // 4x4
        126, 200, 275, // 5x5
        276, 350, 420, // 6x6
        421, 460, 500, // 7x7
      ];

      for (final levelNum in sampleLevels) {
        final level = repo.levelByNumber(levelNum);
        final sol = level.canonicalSolution;

        // 1. Start hint (O(n) canonical fast path)
        final startHint = HintEngine.computeHint(level, [sol.first], maxSteps: 3);
        expect(startHint.requiresRewind, isFalse, reason: 'L$levelNum start');
        expect(startHint.suggestedNextCells.first, sol[1], reason: 'L$levelNum start step');

        // 2. Mid-path canonical hint
        final midIdx = sol.length ~/ 2;
        final midHint = HintEngine.computeHint(
          level,
          sol.sublist(0, midIdx),
          maxSteps: 3,
        );
        expect(midHint.requiresRewind, isFalse, reason: 'L$levelNum mid');
        expect(midHint.suggestedNextCells.first, sol[midIdx], reason: 'L$levelNum mid step');

        // 3. Dead-end / wrong-branch hint: step off canonical from start if another valid neighbor exists
        final startNeighbors = sol.first.orthogonalNeighbors(level.rows, level.cols);
        final altNeighbor = startNeighbors.where((nb) {
          if (nb == sol[1]) return false;
          final cp = level.checkpointAt(nb);
          return cp == null || cp == 2;
        }).firstOrNull;
        if (altNeighbor != null) {
          final sw = Stopwatch()..start();
          final branchHint = HintEngine.computeHint(
            level,
            [sol.first, altNeighbor],
            maxSteps: 3,
          );
          sw.stop();
          expect(
            branchHint.suggestedNextCells,
            isNotEmpty,
            reason: 'L$levelNum branch hint empty',
          );
          expect(
            sw.elapsedMilliseconds,
            lessThan(1500),
            reason: 'L$levelNum hint took too long (${sw.elapsedMilliseconds}ms)',
          );
          final keptPrefix = [sol.first, altNeighbor].sublist(0, branchHint.rewindToIndex + 1);
          expect(
            keptPrefix.last.isOrthogonallyAdjacentTo(branchHint.suggestedNextCells.first),
            isTrue,
            reason: 'L$levelNum hint next cell not adjacent to kept prefix',
          );
        }
      }
    });

    test('GameController plays and completes Level 500 finale cleanly', () {
      final ctrl = GameController(
        repository: repo,
        initialProgress: LevelProgress(
          currentLevel: 500,
          highestUnlockedLevel: 500,
          completedLevels: <int>{for (var i = 1; i <= 499; i++) i},
        ),
        autoStartTimer: false,
      );
      addTearDown(ctrl.dispose);

      expect(ctrl.currentLevelNumber, 500);
      expect(ctrl.isFinalLevel, isTrue);
      expect(ctrl.hasNextLevel, isFalse);
      expect(ctrl.level.rows, 7);
      expect(ctrl.level.cols, 7);

      final sol = ctrl.level.canonicalSolution;
      for (var i = 1; i < sol.length; i++) {
        final out = ctrl.tapCell(sol[i]);
        if (i == sol.length - 1) {
          expect(out, MoveOutcome.won);
        } else {
          expect(
            out == MoveOutcome.advanced || out == MoveOutcome.checkpointReached,
            isTrue,
          );
        }
      }

      expect(ctrl.isCompleted, isTrue);
      expect(ctrl.progress.completedCount, 500);
      expect(ctrl.progress.currentLevel, 500);
      expect(ctrl.progress.highestUnlockedLevel, 500);
      expect(ctrl.nextLevel(), isFalse);
    });
  });
}
