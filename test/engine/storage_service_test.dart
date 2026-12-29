import 'package:dots/engine/game_controller.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('StorageService', () {
    test('InMemoryStorageService saves, loads, and clears progress', () async {
      final storage = InMemoryStorageService();
      final initial = await storage.loadProgress();
      expect(initial.completedCampaignLevels, isEmpty);
      expect(initial.soundEnabled, isTrue);
      expect(initial.hapticsEnabled, isTrue);

      final updated = initial.copyWith(
        completedCampaignLevels: const {1, 2, 3},
        bestTimesSeconds: const {1: 12, 2: 19},
        endlessCompletedCount: 4,
        soundEnabled: false,
      );
      await storage.saveProgress(updated);

      final reloaded = await storage.loadProgress();
      expect(reloaded, equals(updated));
      expect(reloaded.highestUnlockedCampaignLevel(10), 4);

      await storage.clear();
      final cleared = await storage.loadProgress();
      expect(cleared.completedCampaignLevels, isEmpty);
      expect(cleared.endlessCompletedCount, 0);
    });

    test('SharedPreferencesStorageService persists all fields cleanly', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = SharedPreferencesStorageService();

      final progress = LevelProgress(
        completedCampaignLevels: const {1, 4, 6},
        bestTimesSeconds: const {1: 9, 4: 24, 6: 41},
        endlessCompletedCount: 7,
        soundEnabled: false,
        hapticsEnabled: true,
      );

      await storage.saveProgress(progress);
      final loaded = await storage.loadProgress();
      expect(loaded, equals(progress));
      expect(loaded.bestTimeForCampaignLevel(6), 41);

      await storage.clear();
      final afterClear = await storage.loadProgress();
      expect(afterClear.completedCampaignLevels, isEmpty);
      expect(afterClear.bestTimesSeconds, isEmpty);
      expect(afterClear.endlessCompletedCount, 0);
      expect(afterClear.soundEnabled, isTrue);
      expect(afterClear.hapticsEnabled, isTrue);
    });

    test('GameController persists best campaign times, endless count, and audio/haptics settings', () {
      fakeAsync((async) {
        final storage = InMemoryStorageService();
        final ctrl = GameController(storage: storage, autoStartTimer: true);

        // First clear of Level 1 in 10 seconds
        async.elapse(const Duration(seconds: 10));
        final sol = ctrl.level.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForCampaignLevel(1), 10);

        // Replay Level 1 slower (15s) -> best time stays 10s!
        ctrl.loadCampaignLevel(0);
        async.elapse(const Duration(seconds: 15));
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForCampaignLevel(1), 10);

        // Replay Level 1 faster (6s) -> best time updates to 6s!
        ctrl.loadCampaignLevel(0);
        async.elapse(const Duration(seconds: 6));
        for (var i = 1; i < sol.length; i++) {
          ctrl.tapCell(sol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.bestTimeForCampaignLevel(1), 6);

        // Endless win increments endlessCompletedCount
        ctrl.startEndlessLevel(gridSize: 3, seed: 55);
        final endlessSol = ctrl.level.canonicalSolution;
        for (var i = 1; i < endlessSol.length; i++) {
          ctrl.tapCell(endlessSol[i]);
        }
        async.flushMicrotasks();
        expect(ctrl.progress.endlessCompletedCount, 1);

        // Settings persist across controller reload
        ctrl.setSoundEnabled(false);
        ctrl.setHapticsEnabled(false);
        async.flushMicrotasks();

        final reloadedCtrl = GameController(storage: storage, autoStartTimer: false);
        reloadedCtrl.loadProgress();
        async.flushMicrotasks();

        expect(reloadedCtrl.soundEnabled, isFalse);
        expect(reloadedCtrl.hapticsEnabled, isFalse);
        expect(reloadedCtrl.progress.bestTimeForCampaignLevel(1), 6);
        expect(reloadedCtrl.progress.endlessCompletedCount, 1);

        ctrl.dispose();
        reloadedCtrl.dispose();
      });
    });
  });
}
