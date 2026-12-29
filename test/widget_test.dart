import 'package:dots/audio/sound_engine.dart';
import 'package:dots/engine/game_controller.dart';
import 'package:dots/main.dart';
import 'package:dots/models/puzzle_models.dart';
import 'package:dots/services/storage_service.dart';
import 'package:dots/theme/dots_motion.dart';
import 'package:dots/theme/dots_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Computes the global center [Offset] of cell [coord] inside the rendered
/// `dots_puzzle_canvas` widget.
Offset cellCenterGlobal(
  WidgetTester tester,
  PuzzleLevel level,
  GridCoord coord,
) {
  final Finder canvasFinder = find.byKey(const ValueKey<String>('dots_puzzle_canvas'));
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
  Widget buildTestableApp({
    required GameController controller,
    required SoundEngine soundEngine,
    Size surfaceSize = const Size(393, 852),
    bool showStudioSplash = false,
  }) {
    return MediaQuery(
      data: MediaQueryData(size: surfaceSize),
      child: DotsApp(
        controller: controller,
        soundEngine: soundEngine,
        enableAmbientAnimations: false,
        showStudioSplash: showStudioSplash,
      ),
    );
  }

  testWidgets('Launches straight into Level 1 with clean HUD and zero overflow across viewports', (
    WidgetTester tester,
  ) async {
    final List<Size> viewports = <Size>[
      const Size(375, 667), // iPhone SE
      const Size(393, 852), // iPhone 15 Pro
      const Size(1280, 800), // Desktop Web
    ];

    for (final Size viewport in viewports) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final GameController controller = GameController(
        storage: InMemoryStorageService(),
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

      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Nokto');
      expect(find.text('SEVİYE 1'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('1/9'), findsOneWidget);
      expect(find.text(DotsCopy.levelOnePrompt), findsOneWidget);
      expect(find.text(DotsCopy.hintLabel), findsOneWidget);
      expect(find.text(DotsCopy.undoLabel), findsOneWidget);
      expect(find.text(DotsCopy.resetLabel), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    }
  });

  testWidgets('Continuous drag gesture solves Level 1 and advances to Level 2', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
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

    // Drag smoothly through the full canonical solution of Level 1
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
    expect(find.byKey(const ValueKey<String>('victory_overlay_card')), findsNothing);

    // Wait past victory cascade beat (~550ms) so celebration overlay glides up
    await tester.pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 420));

    expect(find.byKey(const ValueKey<String>('victory_overlay_card')), findsOneWidget);
    expect(find.text(DotsCopy.newRecord), findsOneWidget);
    expect(find.text(DotsCopy.nextLevelCta), findsOneWidget);

    // Tap primary CTA -> loads Level 2
    await tester.tap(find.byKey(const ValueKey<String>('victory_next_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(controller.level.levelNumber, 2);
    expect(find.text('SEVİYE 2'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('victory_overlay_card')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Tap stepping, rewind, Hint, Undo, Reset, and wrong-order toast work cleanly', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
      autoStartTimer: false,
    );
    final SoundEngine sound = SoundEngine(enableAudio: false);

    await tester.pumpWidget(
      buildTestableApp(controller: controller, soundEngine: sound),
    );
    await tester.pump();

    final PuzzleLevel level = controller.level;
    // Level 1: (0,0)=1, (0,1)=empty, (0,2)=2, (1,1)=4
    // Tap (0,1) to advance, then attempt (1,1) which is checkpoint 4 -> wrongOrder!
    await tester.tapAt(cellCenterGlobal(tester, level, const GridCoord(0, 1)));
    await tester.pump();
    expect(controller.path.length, 2);
    expect(find.text('2/9'), findsOneWidget);

    await tester.tapAt(cellCenterGlobal(tester, level, const GridCoord(1, 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text(DotsCopy.wrongOrderToast(2)), findsOneWidget);

    // Tap Hint button -> illuminates hint and shows calm confirmation
    await tester.tap(find.byKey(const ValueKey<String>('dock_hint_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(controller.activeHint, isNotNull);
    expect(find.text(DotsCopy.hintApplied), findsOneWidget);

    // Tap Undo button -> reverts back to start
    await tester.tap(find.byKey(const ValueKey<String>('dock_undo_btn')));
    await tester.pump();
    expect(controller.path.length, 1);

    // Advance two cells then tap Reset button
    await tester.tapAt(cellCenterGlobal(tester, level, const GridCoord(0, 1)));
    await tester.pump();
    await tester.tapAt(cellCenterGlobal(tester, level, const GridCoord(0, 2)));
    await tester.pump();
    expect(controller.path.length, 3);

    await tester.tap(find.byKey(const ValueKey<String>('dock_reset_btn')));
    await tester.pump();
    expect(controller.path.length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Level Picker switches to Level 6 (5x5) and launches Endless Mode', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
      autoStartTimer: false,
    );
    final SoundEngine sound = SoundEngine(enableAudio: false);

    await tester.pumpWidget(
      buildTestableApp(controller: controller, soundEngine: sound),
    );
    await tester.pump();

    // Open Level Picker via top SEVİYE 1 pill
    await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text(DotsCopy.levelsTitle), findsOneWidget);
    expect(find.text(DotsCopy.endlessTitle), findsOneWidget);

    // Pick Level 6 (5x5 rainbow homage)
    final Finder level6Card = find.byKey(const ValueKey<String>('level_card_6'));
    await tester.ensureVisible(level6Card);
    await tester.tap(level6Card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(controller.level.levelNumber, 6);
    expect(controller.level.rows, 5);
    expect(find.text('SEVİYE 6'), findsOneWidget);
    expect(find.text('1/25'), findsOneWidget);

    // Re-open Level Picker and start 4x4 Endless Mode
    await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final Finder endless4 = find.byKey(const ValueKey<String>('endless_size_4'));
    await tester.ensureVisible(endless4);
    await tester.tap(endless4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(controller.mode, GameMode.endless);
    expect(controller.level.rows, 4);
    expect(find.text('SONSUZ #1'), findsOneWidget);
    expect(find.text('1/16'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('How-to-Play sheet, Sound/Haptics toggles, and lifecycle pause/resume work', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
      autoStartTimer: true,
    );
    final SoundEngine sound = SoundEngine(enableAudio: false);

    await tester.pumpWidget(
      buildTestableApp(controller: controller, soundEngine: sound),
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

    // Open How-to-Play sheet
    await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text(DotsCopy.howToPlayTitle), findsOneWidget);
    expect(find.text('Sayıları sırayla birleştir'), findsOneWidget);
    expect(find.text('Tüm kareleri doldur'), findsOneWidget);
    expect(find.text('Nokto · Connect Games'), findsOneWidget);
    expect(find.text(DotsCopy.studioSignature), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('how_to_play_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Lifecycle pause/resume stops and restarts the timer
    expect(controller.isTimerRunning, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(controller.isTimerRunning, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(controller.isTimerRunning, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Self-owned DotsApp disposes internal timer and subscriptions cleanly', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final SoundEngine sound = SoundEngine(enableAudio: false);
    await tester.pumpWidget(
      DotsApp(
        storage: InMemoryStorageService(),
        soundEngine: sound,
        enableAmbientAnimations: false,
        showStudioSplash: false,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('SEVİYE 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await sound.dispose();
  });

  testWidgets('Top SEVİYE pill is dead-center and modal rapid double-taps never pop root route', (
    WidgetTester tester,
  ) async {
    const Size mobileSize = Size(430, 860);
    tester.view.physicalSize = mobileSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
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

    // Verify SEVİYE 1 pill sits symmetrically dead-center above the board
    final Rect pillRect =
        tester.getRect(find.byKey(const ValueKey<String>('hud_level_pill')));
    final Rect boardRect =
        tester.getRect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')));
    expect((pillRect.center.dx - boardRect.center.dx).abs(), lessThanOrEqualTo(1.5));

    // Open Level Picker: verify Endless buttons fit cleanly inside 430x860 viewport
    await tester.tap(find.byKey(const ValueKey<String>('hud_level_pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final Rect endlessRect =
        tester.getRect(find.byKey(const ValueKey<String>('endless_size_4')));
    expect(endlessRect.bottom, lessThanOrEqualTo(mobileSize.height));

    // Rapid double-tap on level card must NEVER pop root GameScreen
    final Finder level3 = find.byKey(const ValueKey<String>('level_card_3'));
    await tester.tap(level3);
    await tester.tap(level3, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('SEVİYE 3'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')), findsOneWidget);

    // Rapid double-tap on How-to-Play close button must NEVER pop root GameScreen
    await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final Finder closeBtn =
        find.byKey(const ValueKey<String>('how_to_play_close_btn'));
    await tester.tap(closeBtn);
    await tester.tap(closeBtn, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('SEVİYE 3'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')), findsOneWidget);

    // Verify top HUD icon pills have >= 44x44 mobile touch targets
    final Size soundBtnSize =
        tester.getSize(find.byKey(const ValueKey<String>('hud_sound_btn')));
    expect(soundBtnSize.width, greaterThanOrEqualTo(44.0));
    expect(soundBtnSize.height, greaterThanOrEqualTo(44.0));

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Compact landscape viewports render cleanly with zero overflow including VictoryOverlay', (
    WidgetTester tester,
  ) async {
    final List<Size> landscapeViewports = <Size>[
      const Size(667, 375), // iPhone SE landscape
      const Size(640, 360), // Android compact landscape
      const Size(568, 320), // Ultra-compact landscape
    ];

    for (final Size viewport in landscapeViewports) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final GameController controller = GameController(
        storage: InMemoryStorageService(),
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

      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Nokto');
      expect(find.text('SEVİYE 1'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('dots_puzzle_canvas')), findsOneWidget);
      // Verify stacked landscape HUD gives SEVİYE 1 generous untruncated pill width
      final Rect levelPillRect =
          tester.getRect(find.byKey(const ValueKey<String>('hud_level_pill')));
      expect(levelPillRect.width, greaterThanOrEqualTo(110.0));
      expect(tester.takeException(), isNull);

      // Complete Level 1 and verify VictoryOverlay + both CTAs fit above the fold
      final List<GridCoord> sol = controller.level.canonicalSolution;
      for (var i = 1; i < sol.length; i++) {
        controller.tapCell(sol[i]);
      }
      await tester.pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byKey(const ValueKey<String>('victory_overlay_card')), findsOneWidget);
      final Rect nextRect =
          tester.getRect(find.byKey(const ValueKey<String>('victory_next_btn')));
      final Rect replayRect =
          tester.getRect(find.byKey(const ValueKey<String>('victory_replay_btn')));
      expect(nextRect.bottom, lessThanOrEqualTo(viewport.height));
      expect(replayRect.bottom, lessThanOrEqualTo(viewport.height));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await sound.dispose();
    }
  });

  testWidgets('Endless replay preserves SONSUZ index via replayCurrentLevel and reduced motion settles', (
    WidgetTester tester,
  ) async {
    const Size size = Size(393, 852);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
      autoStartTimer: false,
    );
    controller.startEndlessLevel(gridSize: 3, seed: 42);
    final SoundEngine sound = SoundEngine(enableAudio: false);

    // Enable ambient animations but set disableAnimations=true via MediaQuery
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: size, disableAnimations: true),
        child: DotsApp(
          controller: controller,
          soundEngine: sound,
          enableAmbientAnimations: true,
          showStudioSplash: false,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('SONSUZ #1'), findsOneWidget);
    final String initialLevelId = controller.level.id;

    // Solve endless level
    final List<GridCoord> sol = controller.level.canonicalSolution;
    for (var i = 1; i < sol.length; i++) {
      controller.tapCell(sol[i]);
    }
    await tester.pump(DotsMotion.winModalDelay + const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 420));

    expect(find.byKey(const ValueKey<String>('victory_overlay_card')), findsOneWidget);

    // Tap Tekrar Oyna -> replays same puzzle while preserving SONSUZ #1
    await tester.tap(find.byKey(const ValueKey<String>('victory_replay_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(controller.mode, GameMode.endless);
    expect(controller.endlessIndex, 1);
    expect(controller.level.id, initialLevelId);
    expect(controller.isCompleted, isFalse);
    expect(find.text('SONSUZ #1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Connect Games studio splash pauses timer while visible, auto-dismisses, and supports tap-to-skip', (
    WidgetTester tester,
  ) async {
    const Size size = Size(393, 852);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. Auto-dismiss flow: timer stays at 00:00 during splash and starts once dismissed
    final GameController controller = GameController(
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

    // Advance through enter (340ms) + part of hold (500ms): splash still visible & timer still 00:00
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsOneWidget,
    );
    expect(controller.isTimerRunning, isFalse);
    expect(controller.elapsedSeconds, 0);

    // Finish hold (350ms left) + exit fade (320ms)
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsNothing,
    );
    expect(controller.isTimerRunning, isTrue);
    expect(controller.elapsedSeconds, 0);

    await tester.pump(const Duration(seconds: 2));
    expect(controller.elapsedSeconds, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();

    // 2. Tap-to-skip flow & clean early disposal with zero leaked timers
    final GameController skipCtrl = GameController(
      storage: InMemoryStorageService(),
      autoStartTimer: true,
    );
    final SoundEngine skipSound = SoundEngine(enableAudio: false);

    await tester.pumpWidget(
      buildTestableApp(
        controller: skipCtrl,
        soundEngine: skipSound,
        surfaceSize: size,
        showStudioSplash: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('studio_splash_overlay')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsNothing,
    );
    expect(skipCtrl.isTimerRunning, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    skipCtrl.dispose();
    await skipSound.dispose();
  });

  testWidgets('In-app PrivacyPolicySheet opens from HowToPlaySheet and closes cleanly on rapid taps', (
    WidgetTester tester,
  ) async {
    const Size size = Size(393, 852);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final GameController controller = GameController(
      storage: InMemoryStorageService(),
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

    await tester.tap(find.byKey(const ValueKey<String>('hud_help_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final Finder privacyBtn =
        find.byKey(const ValueKey<String>('how_to_play_privacy_btn'));
    expect(privacyBtn, findsOneWidget);
    await tester.ensureVisible(privacyBtn);
    await tester.tap(privacyBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.byKey(const ValueKey<String>('privacy_policy_title')),
      findsOneWidget,
    );
    expect(find.textContaining('Nokto, hiçbir kişisel verinizi'), findsOneWidget);
    expect(find.textContaining('support@connectgames.studio'), findsOneWidget);

    // Rapid double-tap on Privacy close returns cleanly to HowToPlaySheet without popping GameScreen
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

    await tester.tap(find.byKey(const ValueKey<String>('how_to_play_close_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('SEVİYE 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await sound.dispose();
  });

  testWidgets('Reduced-motion splash early disposal leaks zero timers; background splash & autoStartTimer:false behave safely', (
    WidgetTester tester,
  ) async {
    const Size size = Size(393, 852);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. Reduced-motion early disposal (must leave ZERO orphaned 850ms timers)
    final GameController rmCtrl = GameController(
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

    // 2. App backgrounded while splash hold timer is pending -> splash completes
    //    in background and MUST NOT start timer until app returns to foreground!
    final GameController bgCtrl = GameController(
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

    // Hold timer (450ms) fires _onSplashCompleted while app is inactive (frames still paint)
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsNothing,
    );
    expect(bgCtrl.isTimerRunning, isFalse);

    // Returning to foreground resumes timer cleanly
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(bgCtrl.isTimerRunning, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    bgCtrl.dispose();
    await bgSound.dispose();

    // 3. autoStartTimer: false + showStudioSplash: true -> stays 00:00 after splash
    //    and starts ticking immediately on first player tap (clearTimerPause).
    final GameController lazyCtrl = GameController(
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
    await tester.tap(find.byKey(const ValueKey<String>('studio_splash_overlay')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('studio_splash_overlay')),
      findsNothing,
    );
    expect(lazyCtrl.isTimerRunning, isFalse);

    // First tap on adjacent cell (0,1) starts timer cleanly!
    await tester.tapAt(
      cellCenterGlobal(tester, lazyCtrl.level, const GridCoord(0, 1)),
    );
    await tester.pump();
    expect(lazyCtrl.path.length, 2);
    expect(lazyCtrl.isTimerRunning, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    lazyCtrl.dispose();
    await lazySound.dispose();
  });
}
