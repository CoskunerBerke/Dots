import 'dart:async';
import 'dart:io';

import 'package:dots/audio/sound_engine.dart';
import 'package:dots/engine/game_controller.dart';
import 'package:dots/levels/saga_level_repository.dart';
import 'package:dots/main.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:dots/theme/dots_motion.dart';
import 'package:dots/theme/dots_theme.dart';
import 'package:dots/theme/dots_tokens.dart';
import 'package:dots/widgets/how_to_play_sheet.dart';
import 'package:dots/widgets/level_picker_sheet.dart';
import 'package:dots/widgets/privacy_policy_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Computes the global center [Offset] of cell [coord] inside the rendered
/// `dots_puzzle_canvas` widget.
Offset cellCenterGlobal(
  WidgetTester tester,
  PuzzleLevel level,
  GridCoord coord,
) {
  final Finder canvasFinder =
      find.byKey(const ValueKey<String>('dots_puzzle_canvas'));
  final Rect rect = tester.getRect(canvasFinder);
  final int maxDim = level.rows > level.cols ? level.rows : level.cols;
  final double cellSize = rect.width / maxDim;
  final double originX = rect.left + (rect.width - cellSize * level.cols) / 2.0;
  final double originY = rect.top + (rect.height - cellSize * level.rows) / 2.0;
  return Offset(
    originX + (coord.col + 0.5) * cellSize,
    originY + (coord.row + 0.5) * cellSize,
  );
}

void main() {
  late SagaLevelRepository repo;

  setUpAll(() {
    final String rawJson =
        File('assets/levels/levels_500.json').readAsStringSync();
    repo = SagaLevelRepository.fromJsonString(rawJson, expectedCount: 500);
  });

  Widget buildTestableApp({
    required GameController controller,
    required SoundEngine soundEngine,
    Size surfaceSize = const Size(393, 852),
    bool showStudioSplash = false,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    return MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        textScaler: textScaler,
      ),
      child: DotsApp(
        controller: controller,
        soundEngine: soundEngine,
        enableAmbientAnimations: false,
        showStudioSplash: showStudioSplash,
      ),
    );
  }

  testWidgets(
    'Launches cleanly into Level 1 (2x2) with Nokto title and zero overflow across viewports',
    (WidgetTester tester) async {
      expect(DotsColors.checkpointPalette.length, 16);
      expect(
        DotsColors.checkpointPalette.map((CheckpointColorSet c) => c.face).toSet().length,
        16,
      );

      final List<Size> viewports = <Size>[
        const Size(375, 667), // iPhone SE
        const Size(430, 860), // iPhone 15 Pro Max
        const Size(1280, 800), // Desktop Web
      ];

      for (final Size viewport in viewports) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final GameController controller = GameController(
          repository: repo,
          storage: InMemoryStorageService(),
          autoStartTimer: false,
        );
        final SoundEngine sound = SoundEngine(enableAudio: false);

        await tester.pumpWidget(
          buildTestableApp(
            controller: controller,
            soundEngine: sound,
            surfaceSize: viewport,
            textScaler: const TextScaler.linear(2.5),
          ),
        );
        await tester.pump();

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
          'Nokto',
        );
        expect(find.text('SEVİYE 1'), findsOneWidget);
        expect(find.text('00:00'), findsOneWidget);
        expect(find.text('1/4'), findsOneWidget);
        expect(find.text(DotsCopy.levelOnePrompt), findsOneWidget);
        expect(find.text(DotsCopy.hintLabel), findsOneWidget);
        expect(find.text(DotsCopy.undoLabel), findsOneWidget);
        expect(find.text(DotsCopy.resetLabel), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        await sound.dispose();
      }
    },
  );

  testWidgets(
    'Zero-flash boot restores Level 47 mid-level path and timer directly without Level 1 flash',
    (WidgetTester tester) async {
      const Size size = Size(430, 860);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final PuzzleLevel level47 = repo.levelByNumber(47);
      final List<GridCoord> partialPath =
          level47.canonicalSolution.sublist(0, 4);
      final LevelProgress savedProgress = LevelProgress(
        currentLevel: 47,
        highestUnlockedLevel: 47,
        completedLevels: <int>{for (var i = 1; i <= 46; i++) i},
        bestTimesSeconds: const <int, int>{1: 5, 46: 22},
        inProgress: InProgressSnapshot(
          levelNumber: 47,
          path: partialPath,
          elapsedSeconds: 19,
          hintsUsed: 1,
        ),
      );

      final SoundEngine sound = SoundEngine(enableAudio: false);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: size),
          child: DotsApp(
            repository: repo,
            storage: InMemoryStorageService(savedProgress),
            initialProgress: savedProgress,
            soundEngine: sound,
            autoStartTimer: false,
            enableAmbientAnimations: false,
            showStudioSplash: false,
          ),
        ),
      );
      await tester.pump();

      // Immediately opens on Level 47 with restored 4/16 progress and 00:19 timer!
      expect(find.text('SEVİYE 47'), findsOneWidget);
      expect(find.text('SEVİYE 1'), findsNothing);
      expect(find.text('00:19'), findsOneWidget);
      expect(find.text('4/${level47.totalCells}'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await sound.dispose();
    },
  );

  testWidgets(
    'Renders 2x2 (L1), 6x6 (L300), and 7x7 (L500 with 2-digit tiles) cleanly on portrait and landscape',
    (WidgetTester tester) async {
      final List<int> testLevels = <int>[1, 300, 500];
      final List<Size> viewports = <Size>[
        const Size(375, 667), // Compact portrait
        const Size(430, 860), // Standard portrait
        const Size(667, 375), // Standard landscape
        const Size(568, 320), // Ultra-compact landscape
      ];

      for (final int levelNum in testLevels) {
        final PuzzleLevel targetLevel = repo.levelByNumber(levelNum);
        for (final Size viewport in viewports) {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final GameController controller = GameController(
            repository: repo,
            storage: InMemoryStorageService(),
            initialLevelNumber: levelNum,
            autoStartTimer: false,
          );
          final SoundEngine sound = SoundEngine(enableAudio: false);

          await tester.pumpWidget(
            buildTestableApp(
              controller: controller,
              soundEngine: sound,
              surfaceSize: viewport,
            ),
          );
          await tester.pump();

          expect(find.text('SEVİYE $levelNum'), findsOneWidget);
          expect(find.text('1/${targetLevel.totalCells}'), findsOneWidget);
          expect(
            find.byKey(const ValueKey<String>('dots_puzzle_canvas')),
            findsOneWidget,
          );
          if (viewport.height < 470 && viewport.width > viewport.height) {
            final Rect levelPillRect = tester
                .getRect(find.byKey(const ValueKey<String>('hud_level_pill')));
            expect(levelPillRect.width, greaterThanOrEqualTo(110.0));
          }
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          await sound.dispose();
        }
      }
    },
  );

  testWidgets(
    'Continuous drag gesture solves Level 1 and advances to Level 2',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final GameController controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: false,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(controller: controller, soundEngine: sound),
      );
      await tester.pump();

      final PuzzleLevel level = controller.level;
      final List<GridCoord> solution = level.canonicalSolution;

      // Drag smoothly through the full canonical solution of Level 1 (2x2)
      final TestGesture gesture = await tester.startGesture(
        cellCenterGlobal(tester, level, solution.first),
      );
      for (var i = 1; i < solution.length; i++) {
        await gesture.moveTo(cellCenterGlobal(tester, level, solution[i]));
        await tester.pump(const Duration(milliseconds: 24));
      }
      await gesture.up();
      await tester.pump();

      expect(controller.isCompleted, isTrue);
      expect(
        find.byKey(const ValueKey<String>('victory_overlay_card')),
        findsNothing,
      );

      // Wait past victory cascade beat (~550ms) so celebration overlay glides up
      await tester
          .pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 420));

      expect(
        find.byKey(const ValueKey<String>('victory_overlay_card')),
        findsOneWidget,
      );
      expect(find.text('Seviye 1 · 2×2'), findsOneWidget);
      expect(find.text(DotsCopy.newRecord), findsOneWidget);
      expect(find.text(DotsCopy.nextLevelCta), findsOneWidget);

      // Tap primary CTA -> loads Level 2
      await tester.tap(find.byKey(const ValueKey<String>('victory_next_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(controller.currentLevelNumber, 2);
      expect(find.text('SEVİYE 2'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('victory_overlay_card')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    },
  );

  testWidgets(
    'Tap stepping, wrong-order toast, Hint, Undo, and Reset work cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Pick a level whose start cell (or second cell) has an adjacent wrong-order checkpoint
      late PuzzleLevel chosenLevel;
      late int chosenIndex;
      late GridCoord wrongNeighbor;
      var found = false;
      for (var n = 9; n <= 40 && !found; n++) {
        final PuzzleLevel cand = repo.levelByNumber(n);
        final GridCoord head0 = cand.canonicalSolution[0];
        for (final GridCoord nb
            in head0.orthogonalNeighbors(cand.rows, cand.cols)) {
          final int? cp = cand.checkpointAt(nb);
          if (cp != null && cp > 2) {
            chosenLevel = cand;
            chosenIndex = n;
            wrongNeighbor = nb;
            found = true;
            break;
          }
        }
      }
      expect(found, isTrue);

      final GameController controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        initialLevelNumber: chosenIndex,
        autoStartTimer: false,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(controller: controller, soundEngine: sound),
      );
      await tester.pump();

      // Tapping an adjacent checkpoint > 2 triggers wrongOrder toast
      await tester.tapAt(cellCenterGlobal(tester, chosenLevel, wrongNeighbor));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(find.text(DotsCopy.wrongOrderToast(2)), findsOneWidget);

      // Tap Hint button -> illuminates hint and shows calm confirmation
      await tester.tap(find.byKey(const ValueKey<String>('dock_hint_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(controller.activeHint, isNotNull);
      expect(find.text(DotsCopy.hintApplied), findsOneWidget);

      // Step forward via tap, then Undo back to start
      final GridCoord secondCell = chosenLevel.canonicalSolution[1];
      final GridCoord thirdCell = chosenLevel.canonicalSolution[2];
      await tester.tapAt(cellCenterGlobal(tester, chosenLevel, secondCell));
      await tester.pump();
      expect(controller.path.length, 2);

      await tester.tap(find.byKey(const ValueKey<String>('dock_undo_btn')));
      await tester.pump();
      expect(controller.path.length, 1);

      // Advance two cells then tap Reset button
      await tester.tapAt(cellCenterGlobal(tester, chosenLevel, secondCell));
      await tester.pump();
      await tester.tapAt(cellCenterGlobal(tester, chosenLevel, thirdCell));
      await tester.pump();
      expect(controller.path.length, 3);

      await tester.tap(find.byKey(const ValueKey<String>('dock_reset_btn')));
      await tester.pump();
      expect(controller.path.length, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    },
  );

  testWidgets(
    '500-level Saga Picker switches chapters, respects locked levels, jumps to current, and prevents double-pop',
    (WidgetTester tester) async {
      const Size mobileSize = Size(430, 860);
      tester.view.physicalSize = mobileSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final LevelProgress progress = LevelProgress(
        currentLevel: 12,
        highestUnlockedLevel: 15,
        completedLevels: <int>{for (var i = 1; i <= 14; i++) i},
        bestTimesSeconds: const <int, int>{1: 4, 12: 18},
      );
      final GameController controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(progress),
        initialProgress: progress,
        autoStartTimer: false,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(
          controller: controller,
          soundEngine: sound,
          surfaceSize: mobileSize,
        ),
      );
      await tester.pump();

      // Verify dead-center SEVİYE pill alignment & >= 44x44 HUD touch targets
      final Rect pillRect =
          tester.getRect(find.byKey(const ValueKey<String>('hud_level_pill')));
      final Rect boardRect = tester
          .getRect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')));
      expect(
        (pillRect.center.dx - boardRect.center.dx).abs(),
        lessThanOrEqualTo(1.5),
      );
      final Size soundBtnSize =
          tester.getSize(find.byKey(const ValueKey<String>('hud_sound_btn')));
      expect(soundBtnSize.width, greaterThanOrEqualTo(44.0));
      expect(soundBtnSize.height, greaterThanOrEqualTo(44.0));

      // Open 500-level Saga Picker
      await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text(DotsCopy.levelsTitle), findsOneWidget);
      expect(find.text('14/500 Tamamlandı'), findsOneWidget);
      expect(find.text('1–50'), findsOneWidget);

      // Scroll chapter tabs to 451–500 (chapter index 9) and tap it
      final Finder chapter9 = find.byKey(const ValueKey<String>('chapter_tab_9'));
      await tester.scrollUntilVisible(
        chapter9,
        240.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(chapter9);
      await tester.pump();
      await tester.tap(chapter9);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // "Kaldığım Yer" jump chip appears when browsing a different chapter
      expect(
        find.byKey(const ValueKey<String>('picker_jump_current_btn')),
        findsOneWidget,
      );

      // Tapping locked level 451 shows calm locked toast and does NOT dismiss sheet
      final Finder lockedCard =
          find.byKey(const ValueKey<String>('level_card_451'));
      await tester.tap(lockedCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('picker_locked_toast')),
        findsOneWidget,
      );
      expect(DotsCopy.levelLockedToast(2), 'Önce 2. seviyeyi tamamla');
      expect(find.text('Önce 15. seviyeyi tamamla'), findsOneWidget);
      expect(controller.currentLevelNumber, 12);

      // Jump back to active chapter (1–50) via "Kaldığım Yer"
      await tester
          .tap(find.byKey(const ValueKey<String>('picker_jump_current_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));

      // Rapid double-tap on unlocked level 5 switches cleanly without popping root GameScreen
      final Finder level5 = find.byKey(const ValueKey<String>('level_card_5'));
      await tester.tap(level5);
      await tester.tap(level5, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(controller.currentLevelNumber, 5);
      expect(find.text('SEVİYE 5'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('dots_puzzle_canvas')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    },
  );

  testWidgets(
    'Completing Level 500 shows 500/500 Grandmaster Finale with Bölümler and Tekrar Oyna CTAs',
    (WidgetTester tester) async {
      const Size size = Size(430, 860);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final LevelProgress progress = LevelProgress(
        currentLevel: 500,
        highestUnlockedLevel: 500,
        completedLevels: <int>{for (var i = 1; i <= 499; i++) i},
      );
      final GameController controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(progress),
        initialProgress: progress,
        autoStartTimer: false,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(
          controller: controller,
          soundEngine: sound,
          surfaceSize: size,
        ),
      );
      await tester.pump();

      expect(find.text('SEVİYE 500'), findsOneWidget);

      // Complete Level 500 (7x7)
      final List<GridCoord> sol = controller.level.canonicalSolution;
      for (var i = 1; i < sol.length; i++) {
        controller.tapCell(sol[i]);
      }
      await tester
          .pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 420));

      expect(
        find.byKey(const ValueKey<String>('victory_overlay_card')),
        findsOneWidget,
      );
      expect(find.text(DotsCopy.grandmasterHeadline), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('victory_grandmaster_subtext')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('victory_levels_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('victory_next_btn')),
        findsNothing,
      );

      // Tap Replay -> replays Level 500 cleanly
      await tester.tap(find.byKey(const ValueKey<String>('victory_replay_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(controller.currentLevelNumber, 500);
      expect(controller.isCompleted, isFalse);
      expect(controller.path.length, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    },
  );

  testWidgets(
    'How-to-Play, in-app PrivacyPolicySheet, Sound/Haptics toggles, and lifecycle persistence work',
    (WidgetTester tester) async {
      const Size size = Size(393, 852);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStorageService storage = InMemoryStorageService();
      final GameController controller = GameController(
        repository: repo,
        storage: storage,
        autoStartTimer: true,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(
          controller: controller,
          soundEngine: sound,
          surfaceSize: size,
        ),
      );
      await tester.pump();

      // Sound & Haptics toggle sync
      expect(controller.soundEnabled, isTrue);
      expect(sound.soundEnabled, isTrue);
      await tester.tap(find.byKey(const ValueKey<String>('hud_sound_btn')));
      await tester.pump();
      expect(controller.soundEnabled, isFalse);
      expect(sound.soundEnabled, isFalse);

      expect(controller.hapticsEnabled, isTrue);
      expect(sound.hapticsEnabled, isTrue);
      await tester.tap(find.byKey(const ValueKey<String>('hud_haptics_btn')));
      await tester.pump();
      expect(controller.hapticsEnabled, isFalse);
      expect(sound.hapticsEnabled, isFalse);

      // Open How-to-Play sheet -> verify Nokto · Connect Games & PrivacyPolicySheet
      await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text(DotsCopy.howToPlayTitle), findsOneWidget);
      expect(find.text('Nokto · Connect Games'), findsOneWidget);

      final Finder privacyBtn =
          find.byKey(const ValueKey<String>('how_to_play_privacy_btn'));
      await tester.ensureVisible(privacyBtn);
      await tester.tap(privacyBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        find.byKey(const ValueKey<String>('privacy_policy_title')),
        findsOneWidget,
      );
      expect(find.textContaining('Nokto, hiçbir kişisel verinizi'), findsOneWidget);
      expect(find.textContaining('nokto.db'), findsOneWidget);
      expect(find.textContaining('kaldırdığınızda'), findsOneWidget);
      expect(find.textContaining('coskunerberke3@gmail.com'), findsOneWidget);
      expect(
        find.textContaining(
          'https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html',
        ),
        findsOneWidget,
      );

      final Finder closePrivacyBtn =
          find.byKey(const ValueKey<String>('privacy_policy_close_btn'));
      await tester.ensureVisible(closePrivacyBtn);
      await tester.tap(closePrivacyBtn);
      await tester.tap(closePrivacyBtn, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        find.byKey(const ValueKey<String>('privacy_policy_title')),
        findsNothing,
      );
      expect(find.text(DotsCopy.howToPlayTitle), findsOneWidget);

      final Finder closeHowTo =
          find.byKey(const ValueKey<String>('how_to_play_close_btn'));
      await tester.tap(closeHowTo);
      await tester.tap(closeHowTo, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Make a move, then pause lifecycle -> pauses timer AND persists in-progress path!
      controller.tapCell(controller.level.canonicalSolution[1]);
      await tester.pump(const Duration(seconds: 2));
      expect(controller.isTimerRunning, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.isTimerRunning, isFalse);

      final LevelProgress persisted = await storage.loadProgress();
      expect(persisted.inProgress, isNotNull);
      expect(persisted.inProgress!.levelNumber, 1);
      expect(persisted.inProgress!.path.length, 2);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.isTimerRunning, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    },
  );

  testWidgets(
    'Connect Games studio splash pauses timer, auto-dismisses, supports tap-to-skip, and handles reduced motion / background safely',
    (WidgetTester tester) async {
      const Size size = Size(393, 852);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1. Auto-dismiss flow: timer stays 00:00 during splash and starts once dismissed
      final GameController controller = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: true,
      );
      final SoundEngine sound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(
          controller: controller,
          soundEngine: sound,
          surfaceSize: size,
          showStudioSplash: true,
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('studio_splash_overlay')),
        findsOneWidget,
      );
      expect(controller.isTimerRunning, isFalse);
      expect(controller.elapsedSeconds, 0);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.isTimerRunning, isFalse);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('studio_splash_overlay')),
        findsNothing,
      );
      expect(controller.isTimerRunning, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();

      // 2. Reduced-motion early disposal leaves zero orphaned timers
      final GameController rmCtrl = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: false,
      );
      final SoundEngine rmSound = SoundEngine(enableAudio: false);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: size, disableAnimations: true),
          child: DotsApp(
            controller: rmCtrl,
            soundEngine: rmSound,
            enableAmbientAnimations: false,
            showStudioSplash: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox.shrink());
      rmCtrl.dispose();
      await rmSound.dispose();

      // 3. Inactive background during splash does not start timer until foreground resume
      final GameController bgCtrl = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: true,
      );
      final SoundEngine bgSound = SoundEngine(enableAudio: false);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: size, disableAnimations: true),
          child: DotsApp(
            controller: bgCtrl,
            soundEngine: bgSound,
            enableAmbientAnimations: false,
            showStudioSplash: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('studio_splash_overlay')),
        findsNothing,
      );
      expect(bgCtrl.isTimerRunning, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(bgCtrl.isTimerRunning, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      bgCtrl.dispose();
      await bgSound.dispose();

      // 4. Tap-to-skip with autoStartTimer:false clears pause gate so first tap starts clock
      final GameController lazyCtrl = GameController(
        repository: repo,
        storage: InMemoryStorageService(),
        autoStartTimer: false,
      );
      final SoundEngine lazySound = SoundEngine(enableAudio: false);
      await tester.pumpWidget(
        buildTestableApp(
          controller: lazyCtrl,
          soundEngine: lazySound,
          surfaceSize: size,
          showStudioSplash: true,
        ),
      );
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('studio_splash_overlay')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('studio_splash_overlay')),
        findsNothing,
      );
      expect(lazyCtrl.isTimerRunning, isFalse);

      await tester.tapAt(
        cellCenterGlobal(tester, lazyCtrl.level, lazyCtrl.level.canonicalSolution[1]),
      );
      await tester.pump();
      expect(lazyCtrl.path.length, 2);
      expect(lazyCtrl.isTimerRunning, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      lazyCtrl.dispose();
      await lazySound.dispose();
    },
  );

  testWidgets(
    'Phase 4 regressions: startup fallback, active-level picker resume, Level 500 incomplete gate, and 320px HUD stacking',
    (WidgetTester tester) async {
      // 1. P4-C2: bootstrapStartupStorage isolates throwing AND hung storage without deadlock
      final _FailingStorageService failingStorage = _FailingStorageService();
      final StartupStorageBootstrap bootstrap = await bootstrapStartupStorage(
        failingStorage,
        timeout: const Duration(milliseconds: 50),
      );
      expect(bootstrap.usedFallbackStorage, isTrue);
      expect(bootstrap.storage, isA<InMemoryStorageService>());
      expect(failingStorage.closeCalled, isTrue);

      final _HungStorageService hungStorage = _HungStorageService();
      final StartupStorageBootstrap? hungBootstrap = await tester.runAsync(
        () => bootstrapStartupStorage(
          hungStorage,
          timeout: const Duration(milliseconds: 30),
        ),
      );
      expect(hungBootstrap, isNotNull);
      expect(hungBootstrap!.usedFallbackStorage, isTrue);
      expect(hungBootstrap.storage, isA<InMemoryStorageService>());
      expect(hungStorage.closeInvoked, isTrue);
      hungStorage.release();

      // 2. P4-M6: Tapping currently active level in LevelPickerSheet preserves path & resumes timer
      const Size standardSize = Size(430, 860);
      tester.view.physicalSize = standardSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final LevelProgress p47 = LevelProgress(
        currentLevel: 47,
        highestUnlockedLevel: 47,
        completedLevels: <int>{for (var i = 1; i <= 46; i++) i},
      );
      final GameController activeCtrl = GameController(
        repository: repo,
        storage: InMemoryStorageService(p47),
        initialProgress: p47,
        autoStartTimer: true,
      );
      final SoundEngine activeSound = SoundEngine(enableAudio: false);

      await tester.pumpWidget(
        buildTestableApp(
          controller: activeCtrl,
          soundEngine: activeSound,
          surfaceSize: standardSize,
        ),
      );
      await tester.pump();

      // Advance 2 cells on Level 47 so path length == 3
      activeCtrl.tapCell(activeCtrl.level.canonicalSolution[1]);
      activeCtrl.tapCell(activeCtrl.level.canonicalSolution[2]);
      await tester.pump();
      expect(activeCtrl.path.length, 3);

      // Open LevelPickerSheet (auto-scrolls active tile 47 into view!) and tap tile 47
      await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final Finder activeCard =
          find.byKey(const ValueKey<String>('level_card_47'));
      await tester.ensureVisible(activeCard);
      await tester.tap(activeCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Path and running timer MUST remain intact!
      expect(activeCtrl.currentLevelNumber, 47);
      expect(activeCtrl.path.length, 3);
      expect(activeCtrl.isTimerRunning, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      activeCtrl.dispose();
      await activeSound.dispose();

      // 3. P4-H4: Completing Level 500 with earlier levels incomplete does NOT show 500/500 Grandmaster claim
      final LevelProgress incompleteL500 = LevelProgress(
        currentLevel: 500,
        highestUnlockedLevel: 500,
        completedLevels: const <int>{1, 2},
      );
      final GameController l500Ctrl = GameController(
        repository: repo,
        storage: InMemoryStorageService(incompleteL500),
        initialProgress: incompleteL500,
        autoStartTimer: false,
      );
      final SoundEngine l500Sound = SoundEngine(enableAudio: false);

      // Also verify P4-M7: ultra-narrow 320x568 auto-stacks HUD so SEVİYE 500 never truncates
      const Size narrowSize = Size(320, 568);
      tester.view.physicalSize = narrowSize;
      await tester.pumpWidget(
        buildTestableApp(
          controller: l500Ctrl,
          soundEngine: l500Sound,
          surfaceSize: narrowSize,
        ),
      );
      await tester.pump();

      expect(find.text('SEVİYE 500'), findsOneWidget);
      final Rect narrowPillRect =
          tester.getRect(find.byKey(const ValueKey<String>('hud_level_pill')));
      expect(narrowPillRect.width, greaterThanOrEqualTo(110.0));
      expect(tester.takeException(), isNull);

      final List<GridCoord> sol = l500Ctrl.level.canonicalSolution;
      for (var i = 1; i < sol.length; i++) {
        l500Ctrl.tapCell(sol[i]);
      }
      await tester
          .pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.text(DotsCopy.grandmasterHeadline), findsNothing);
      expect(find.text(DotsCopy.finalLevelHeadline), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('victory_levels_btn')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      l500Ctrl.dispose();
      await l500Sound.dispose();
    },
  );

  testWidgets(
    'iPad Portrait (1024x1366) and Landscape (1366x1024) scale board cleanly and center modal sheets',
    (WidgetTester tester) async {
      final List<Size> ipadSizes = <Size>[
        const Size(1024, 1366), // iPad Pro 12.9" / 13" Portrait
        const Size(1366, 1024), // iPad Pro 12.9" / 13" Landscape
      ];

      for (final Size ipadSize in ipadSizes) {
        tester.view.physicalSize = ipadSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final LevelProgress progress = LevelProgress(
          currentLevel: 500,
          highestUnlockedLevel: 500,
          completedLevels: <int>{for (var i = 1; i <= 499; i++) i},
        );
        final GameController controller = GameController(
          repository: repo,
          storage: InMemoryStorageService(progress),
          initialProgress: progress,
          autoStartTimer: false,
        );
        final SoundEngine sound = SoundEngine(enableAudio: false);

        await tester.pumpWidget(
          buildTestableApp(
            controller: controller,
            soundEngine: sound,
            surfaceSize: ipadSize,
          ),
        );
        await tester.pump();

        expect(find.text('SEVİYE 500'), findsOneWidget);
        final Rect boardRect = tester
            .getRect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')));
        // Commanding tablet board (560px outer frame -> ~537px inner canvas),
        // centered cleanly without sprawling 1300px wide.
        expect(boardRect.width, greaterThanOrEqualTo(480.0));
        expect(boardRect.width, lessThanOrEqualTo(560.0));
        expect(
          (boardRect.center.dx - ipadSize.width / 2.0).abs(),
          lessThanOrEqualTo(2.0),
        );
        expect(tester.takeException(), isNull);

        // Open 500-level Picker sheet -> verify centered <= 560px width
        await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final Rect sheetRect = tester.getRect(find.byType(LevelPickerSheet));
        expect(sheetRect.width, lessThanOrEqualTo(560.0));
        expect(
          (sheetRect.center.dx - ipadSize.width / 2.0).abs(),
          lessThanOrEqualTo(2.0),
        );
        expect(tester.takeException(), isNull);

        // Dismiss sheet cleanly and verify How-to-Play + Privacy Policy sheets
        await tester.tapAt(const Offset(20, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final Rect helpSheetRect = tester.getRect(find.byType(HowToPlaySheet));
        expect(helpSheetRect.width, lessThanOrEqualTo(560.0));
        expect(
          (helpSheetRect.center.dx - ipadSize.width / 2.0).abs(),
          lessThanOrEqualTo(2.0),
        );

        final Finder privacyBtn =
            find.byKey(const ValueKey<String>('how_to_play_privacy_btn'));
        await tester.ensureVisible(privacyBtn);
        await tester.tap(privacyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        final Rect privacySheetRect =
            tester.getRect(find.byType(PrivacyPolicySheet));
        expect(privacySheetRect.width, lessThanOrEqualTo(560.0));
        expect(find.textContaining('coskunerberke3@gmail.com'), findsOneWidget);
        expect(tester.takeException(), isNull);

        final Finder closePrivacyBtn =
            find.byKey(const ValueKey<String>('privacy_policy_close_btn'));
        await tester.ensureVisible(closePrivacyBtn);
        await tester.tap(closePrivacyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final Finder closeHowToBtn =
            find.byKey(const ValueKey<String>('how_to_play_close_btn'));
        await tester.ensureVisible(closeHowToBtn);
        await tester.tap(closeHowToBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Solve Level 500 -> verify centered VictoryOverlay on iPad with zero overflow
        final List<GridCoord> sol = controller.level.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          controller.tapCell(sol[i]);
        }
        await tester.pump(
          DotsMotion.winModalDelay + const Duration(milliseconds: 120),
        );
        await tester.pump(const Duration(milliseconds: 420));

        final Rect victoryRect = tester
            .getRect(find.byKey(const ValueKey<String>('victory_overlay_card')));
        expect(victoryRect.width, lessThanOrEqualTo(460.0));
        expect(
          (victoryRect.center.dx - ipadSize.width / 2.0).abs(),
          lessThanOrEqualTo(2.0),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        await sound.dispose();
      }
    },
  );

  testWidgets(
    'iOS Accessibility Large Dynamic Type (2.5x) renders zero overflow on 320x568 and 375x667 across game, modals, and victory',
    (WidgetTester tester) async {
      final List<Size> compactSizes = <Size>[
        const Size(320, 568), // iPhone SE (1st gen)
        const Size(375, 667), // iPhone SE (2nd/3rd gen)
      ];

      for (final Size viewport in compactSizes) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.5;
        addTearDown(() {
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.reset();
        });

        final GameController controller = GameController(
          repository: repo,
          storage: InMemoryStorageService(),
          autoStartTimer: false,
        );
        final SoundEngine sound = SoundEngine(enableAudio: false);

        await tester.pumpWidget(
          buildTestableApp(
            controller: controller,
            soundEngine: sound,
            surfaceSize: viewport,
            textScaler: const TextScaler.linear(2.5),
          ),
        );
        await tester.pump();

        // Confirm TextScaler.linear(2.5) is truly active inside MaterialApp
        final BuildContext scaffoldCtx =
            tester.element(find.byType(Scaffold).first);
        expect(
          MediaQuery.textScalerOf(scaffoldCtx).scale(14.0),
          closeTo(35.0, 0.1),
        );
        expect(tester.takeException(), isNull);

        // Trigger active hint toast pill at 2.5x Dynamic Type
        await tester.tap(find.byKey(const ValueKey<String>('dock_hint_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        // Open LevelPickerSheet -> test header, chapter switch, jump chip, locked toast, and tiles
        await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);

        final Finder chapter1Tab =
            find.byKey(const ValueKey<String>('chapter_tab_1'));
        await tester.ensureVisible(chapter1Tab);
        await tester.tap(chapter1Tab);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const ValueKey<String>('picker_jump_current_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        final Finder lockedCard =
            find.byKey(const ValueKey<String>('level_card_51'));
        await tester.ensureVisible(lockedCard);
        await tester.tap(lockedCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey<String>('picker_locked_toast')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Dismiss LevelPickerSheet cleanly
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);

        // Open HowToPlaySheet -> PrivacyPolicySheet at 2.5x Dynamic Type
        await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);

        final Finder privacyBtn =
            find.byKey(const ValueKey<String>('how_to_play_privacy_btn'));
        await tester.ensureVisible(privacyBtn);
        await tester.tap(privacyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.textContaining('nokto.db'), findsOneWidget);
        expect(find.textContaining('coskunerberke3@gmail.com'), findsOneWidget);
        expect(
          find.textContaining(
            'https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        final Finder closePrivacyBtn =
            find.byKey(const ValueKey<String>('privacy_policy_close_btn'));
        await tester.ensureVisible(closePrivacyBtn);
        await tester.tap(closePrivacyBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final Finder closeHowToBtn =
            find.byKey(const ValueKey<String>('how_to_play_close_btn'));
        await tester.ensureVisible(closeHowToBtn);
        await tester.tap(closeHowToBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Solve Level 1 -> verify VictoryOverlay with New Record badge at 2.5x
        final List<GridCoord> sol = controller.level.canonicalSolution;
        for (var i = 1; i < sol.length; i++) {
          controller.tapCell(sol[i]);
        }
        await tester.pump(
          DotsMotion.winModalDelay + const Duration(milliseconds: 120),
        );
        await tester.pump(const Duration(milliseconds: 420));
        expect(
          find.byKey(const ValueKey<String>('victory_overlay_card')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        await sound.dispose();
      }
    },
  );
}

class _FailingStorageService implements StorageService {
  bool closeCalled = false;

  @override
  Future<LevelProgress> loadProgress() async {
    throw StateError('Simulated SQLite disk error');
  }

  @override
  Future<void> saveProgress(LevelProgress progress) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> close() async {
    closeCalled = true;
  }
}

/// Simulates a hung SQLite operation whose queued `close()` cannot complete
/// until the hung `loadProgress()` resolves.
class _HungStorageService implements StorageService {
  final Completer<void> _hang = Completer<void>();
  bool closeInvoked = false;

  void release() {
    if (!_hang.isCompleted) {
      _hang.complete();
    }
  }

  @override
  Future<LevelProgress> loadProgress() async {
    await _hang.future;
    return LevelProgress();
  }

  @override
  Future<void> saveProgress(LevelProgress progress) async {}

  @override
  Future<void> clear() async {}

  @override
  Future<void> close() async {
    closeInvoked = true;
    await _hang.future;
  }
}
