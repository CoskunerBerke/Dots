import 'dart:io';

import 'package:dots/engine/game_controller.dart';
import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/sqlite_storage_service.dart';
import 'package:dots/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late SagaLevelRepository repo;

  setUpAll(() {
    sqfliteFfiInit();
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

  group('Exhaustive 1 → 500 Sequential Playthrough & Persistence', () {
    test(
      'plays Levels 1 through 500 sequentially with real drags, hints, and SQLite cold-reboot resumes',
      () async {
        final sw = Stopwatch()..start();
        final tempDir = await Directory.systemTemp.createTemp(
          'nokto_full_500_playthrough_',
        );
        final dbPath = p.join(tempDir.path, 'nokto_500.db');

        var fakeNow = DateTime(2026, 12, 30, 12, 0, 0);

        SqliteStorageService openStorage() => SqliteStorageService(
              databaseFactory: databaseFactoryFfi,
              databasePath: dbPath,
              legacyReader: () async => null,
            );

        var storage = openStorage();
        var controller = GameController(
          repository: repo,
          storage: storage,
          autoStartTimer: false,
          now: () => fakeNow,
        );

        addTearDown(() async {
          controller.dispose();
          await storage.close();
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        await controller.loadProgress();
        expect(controller.currentLevelNumber, 1);
        expect(controller.isCompleted, isFalse);
        expect(controller.progress.completedCountInRange(500), 0);

        const rebootMilestones = <int>{50, 100, 200, 300, 400, 499};
        const explicitHintLevels = <int>{1, 100, 200, 300, 400, 421, 500};

        var totalDragSteps = 0;
        var totalBoardCellsSolved = 0;
        var totalHintsVerified = 0;
        var totalColdRebootsVerified = 0;
        final hintedLevels = <int>{};

        for (var levelNum = 1; levelNum <= 500; levelNum++) {
          expect(
            controller.currentLevelNumber,
            levelNum,
            reason: 'Expected controller to be on Level $levelNum',
          );
          expect(
            controller.isCompleted,
            isFalse,
            reason: 'Level $levelNum should start incomplete',
          );

          final level = controller.level;
          expect(level.levelNumber, levelNum);
          final sol = level.canonicalSolution;
          expect(sol.length, level.totalCells);

          // Test smart HintEngine before solving on every 25th level and key milestones.
          final shouldTestHint =
              levelNum % 25 == 0 || explicitHintLevels.contains(levelNum);
          if (shouldTestHint) {
            final expectedNextCell = sol[controller.path.length];
            final hint = controller.requestHint(maxSteps: 3);
            expect(
              hint,
              isNotNull,
              reason: 'requestHint() returned null on Level $levelNum',
            );
            expect(
              hint!.requiresRewind,
              isFalse,
              reason: 'Valid prefix unexpectedly required rewind on L$levelNum',
            );
            expect(
              hint.suggestedNextCells,
              isNotEmpty,
              reason: 'Empty hint suggestions on Level $levelNum',
            );
            expect(
              hint.suggestedNextCells.first,
              expectedNextCell,
              reason: 'Hint first step mismatch on Level $levelNum',
            );
            expect(controller.activeHint, equals(hint));
            expect(controller.hintsUsed, 1);
            totalHintsVerified++;
            hintedLevels.add(levelNum);
          }

          // Simulate a real player drag from the current path head through the final cell.
          final startIndex = controller.path.length - 1;
          expect(
            controller.path[startIndex],
            sol[startIndex],
            reason: 'Path head diverged from canonical solution on L$levelNum',
          );
          expect(
            controller.beginDragAt(sol[startIndex]),
            MoveOutcome.noop,
            reason: 'beginDragAt(head) should return noop on L$levelNum',
          );

          for (var i = startIndex + 1; i < sol.length; i++) {
            if (i == sol.length - 1) {
              fakeNow = fakeNow.add(const Duration(seconds: 3));
            }
            final out = controller.dragEnter(sol[i]);
            totalDragSteps++;
            if (i == sol.length - 1) {
              expect(
                out,
                MoveOutcome.won,
                reason: 'Final cell drag did not win Level $levelNum',
              );
            } else {
              expect(
                out == MoveOutcome.advanced ||
                    out == MoveOutcome.checkpointReached,
                isTrue,
                reason:
                    'Unexpected dragEnter outcome $out at step $i of L$levelNum',
              );
            }
          }
          controller.endDrag();
          totalBoardCellsSolved += sol.length;

          expect(
            controller.isCompleted,
            isTrue,
            reason: 'Level $levelNum should be marked completed',
          );
          expect(
            controller.isLevelCompleted(levelNum),
            isTrue,
            reason: 'Progress should record Level $levelNum as completed',
          );
          expect(
            controller.path,
            equals(sol),
            reason: 'Completed path should equal canonicalSolution on L$levelNum',
          );
          expect(
            controller.progress.completedCountInRange(500),
            levelNum,
            reason: 'Completed count mismatch after Level $levelNum',
          );

          if (levelNum < 500) {
            expect(
              controller.hasNextLevel,
              isTrue,
              reason: 'Level $levelNum should have a next level',
            );
            expect(
              controller.nextLevel(),
              isTrue,
              reason: 'nextLevel() failed after Level $levelNum',
            );
            expect(controller.currentLevelNumber, levelNum + 1);

            // At milestones, draw half of the next board, flush to SQLite,
            // kill controller + DB handle, reopen fresh from disk, and assert
            // exact mid-level restoration before the next iteration finishes it.
            if (rebootMilestones.contains(levelNum)) {
              final nextLevelNum = levelNum + 1;
              final nextSol = controller.level.canonicalSolution;
              final halfLen = nextSol.length ~/ 2;
              expect(halfLen, greaterThanOrEqualTo(2));
              expect(halfLen, lessThan(nextSol.length));

              expect(controller.beginDragAt(nextSol[0]), MoveOutcome.noop);
              for (var i = 1; i < halfLen; i++) {
                final out = controller.dragEnter(nextSol[i]);
                totalDragSteps++;
                expect(
                  out == MoveOutcome.advanced ||
                      out == MoveOutcome.checkpointReached,
                  isTrue,
                  reason:
                      'Unexpected mid-board drag outcome $out at step $i of L$nextLevelNum',
                );
              }
              fakeNow = fakeNow.add(const Duration(seconds: 7));
              controller.endDrag();

              final expectedMidPath = List<GridCoord>.of(controller.path);
              final expectedElapsed = controller.elapsedSeconds;
              expect(expectedMidPath, equals(nextSol.sublist(0, halfLen)));
              expect(expectedElapsed, greaterThanOrEqualTo(7));
              expect(controller.isCompleted, isFalse);

              final persisted = await controller.persistInProgressNow();
              expect(
                persisted,
                isTrue,
                reason:
                    'persistInProgressNow() returned false at milestone L$levelNum -> L$nextLevelNum',
              );

              // Simulate cold app kill & SQLite close.
              controller.dispose();
              await storage.close();

              // Reopen fresh SQLite DB + fresh GameController on the exact same file.
              storage = openStorage();
              controller = GameController(
                repository: repo,
                storage: storage,
                autoStartTimer: false,
                now: () => fakeNow,
              );
              await controller.loadProgress();

              expect(
                controller.currentLevelNumber,
                nextLevelNum,
                reason:
                    'Cold reboot should restore exact milestone Level $nextLevelNum',
              );
              expect(controller.isCompleted, isFalse);
              expect(
                controller.path,
                equals(expectedMidPath),
                reason:
                    'Cold reboot should restore exact mid-board path on L$nextLevelNum',
              );
              expect(
                controller.elapsedSeconds,
                expectedElapsed,
                reason:
                    'Cold reboot should restore exact elapsedSeconds on L$nextLevelNum',
              );
              expect(controller.progress.completedCountInRange(500), levelNum);
              expect(controller.highestUnlockedLevel, nextLevelNum);
              expect(controller.isLevelCompleted(levelNum), isTrue);
              expect(controller.isLevelCompleted(nextLevelNum), isFalse);
              totalColdRebootsVerified++;
            }
          } else {
            // Level 500 Grandmaster Finale assertions.
            expect(controller.isFinalLevel, isTrue);
            expect(controller.hasNextLevel, isFalse);
            expect(controller.progress.completedCountInRange(500), 500);
            expect(controller.progress.completedCount, 500);
            expect(controller.highestUnlockedLevel, 500);
            expect(controller.nextLevel(), isFalse);
          }
        }

        // Flush final Level 500 win and verify full 500/500 state survives one final cold DB reopen.
        final finalPersisted = await controller.persistInProgressNow();
        expect(finalPersisted, isTrue);
        controller.dispose();
        await storage.close();

        storage = openStorage();
        controller = GameController(
          repository: repo,
          storage: storage,
          autoStartTimer: false,
          now: () => fakeNow,
        );
        await controller.loadProgress();

        expect(controller.currentLevelNumber, 500);
        expect(controller.isFinalLevel, isTrue);
        expect(controller.highestUnlockedLevel, 500);
        expect(controller.progress.completedCountInRange(500), 500);
        expect(controller.progress.inProgress, isNull);
        expect(controller.nextLevel(), isFalse);

        for (var levelNum = 1; levelNum <= 500; levelNum++) {
          expect(
            controller.isLevelCompleted(levelNum),
            isTrue,
            reason: 'SQLite lost completion for Level $levelNum after reboot',
          );
          expect(
            controller.progress.bestTimesSeconds[levelNum],
            isNotNull,
            reason: 'SQLite lost bestTime for Level $levelNum after reboot',
          );
          expect(
            controller.progress.bestHintsUsed[levelNum],
            hintedLevels.contains(levelNum) ? 1 : 0,
            reason: 'SQLite bestHintsUsed mismatch for Level $levelNum',
          );
        }

        // Also confirm the final 500/500 snapshot round-trips cleanly through the
        // Web atomic SharedPreferences storage backend (`nokto_progress_v2`).
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final webStorage = SharedPreferencesStorageService();
        await webStorage.saveProgress(controller.progress);
        final webReloaded = await webStorage.loadProgress();
        expect(webReloaded, equals(controller.progress));
        expect(webReloaded.completedCountInRange(500), 500);

        sw.stop();
        expect(totalColdRebootsVerified, rebootMilestones.length);
        expect(totalHintsVerified, 22);
        expect(totalDragSteps, totalBoardCellsSolved - 500);

        // Emit concise stats in test output for audit/reporting visibility.
        // ignore: avoid_print
        print(
          'FULL_500_PLAYTHROUGH_STATS: '
          'levels=500, '
          'boardCells=$totalBoardCellsSolved, '
          'dragSteps=$totalDragSteps, '
          'hintsVerified=$totalHintsVerified, '
          'coldReboots=$totalColdRebootsVerified+1, '
          'elapsedMs=${sw.elapsedMilliseconds}',
        );
      },
    );
  });
}
