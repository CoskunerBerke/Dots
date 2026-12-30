import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/sound_engine.dart';
import '../engine/game_controller.dart';
import '../levels/saga_level_repository.dart';
import '../models/puzzle_models.dart';
import '../services/storage_factory.dart';
import '../services/storage_service.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import '../widgets/ambient_sky_background.dart';
import '../widgets/how_to_play_sheet.dart';
import '../widgets/level_picker_sheet.dart';
import '../widgets/puzzle_board.dart';
import '../widgets/studio_splash_overlay.dart';
import '../widgets/tactile_button.dart';
import '../widgets/top_hud.dart';
import '../widgets/victory_overlay.dart';

/// Primary zero-friction playable game screen for Nokto's 1 → 500 Saga.
///
/// Supports zero-flash pre-hydrated boot (starting directly on the player's
/// saved level & mid-level path), ACID reboot-safe persistence on lifecycle
/// transitions, `SoundEngine` event routing, calm feedback toasts, responsive
/// portrait & landscape layouts, paginated 500-level Saga sheet, and victory
/// celebration sequence.
class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    this.repository,
    this.controller,
    this.storage,
    this.initialProgress,
    this.soundEngine,
    this.initialLevelNumber,
    this.autoStartTimer = true,
    this.enableAmbientAnimations = true,
    this.showStudioSplash = false,
  }) : assert(
          controller != null || repository != null,
          'Either controller or repository must be provided to GameScreen',
        );

  final SagaLevelRepository? repository;
  final GameController? controller;
  final StorageService? storage;
  final LevelProgress? initialProgress;
  final SoundEngine? soundEngine;
  final int? initialLevelNumber;
  final bool autoStartTimer;
  final bool enableAmbientAnimations;
  final bool showStudioSplash;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final GameController _controller;
  late final bool _ownsController;
  StorageService? _ownedStorage;
  late final SoundEngine _soundEngine;
  late final bool _ownsSoundEngine;

  StreamSubscription<MoveEvent>? _eventSub;
  Timer? _toastTimer;
  Timer? _victoryDelayTimer;

  String? _toastMessage;
  bool _toastIsWarmAccent = false;
  bool _showVictoryOverlay = false;
  bool _isNewRecord = false;
  int? _previousBestTime;
  bool _isSheetOpen = false;
  bool _wasTimerRunningBeforeSheet = false;
  bool _isAppForeground = true;
  bool _wasTimerRunningBeforeBackground = false;
  bool _handlingVictoryAction = false;
  late bool _showingSplash;
  bool _shouldStartTimerAfterSplash = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _showingSplash = widget.showStudioSplash;

    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
      _shouldStartTimerAfterSplash = _controller.isTimerRunning;
    } else {
      final StorageService storage;
      if (widget.storage != null) {
        storage = widget.storage!;
      } else {
        storage = createDefaultStorageService();
        _ownedStorage = storage;
      }
      _controller = GameController(
        repository: widget.repository!,
        storage: storage,
        initialProgress: widget.initialProgress,
        initialLevelNumber: widget.initialLevelNumber,
        autoStartTimer: widget.autoStartTimer,
      );
      _ownsController = true;
      _shouldStartTimerAfterSplash = widget.autoStartTimer;
    }

    // Keep the timer paused while the Connect Games studio splash is showing
    // so the player never starts with elapsed time already ticking.
    if (_showingSplash) {
      _controller.pauseTimer();
    }

    if (widget.soundEngine != null) {
      _soundEngine = widget.soundEngine!;
      _ownsSoundEngine = false;
    } else {
      _soundEngine = SoundEngine(
        soundEnabled: _controller.soundEnabled,
        hapticsEnabled: _controller.hapticsEnabled,
      );
      _ownsSoundEngine = true;
    }

    _syncSoundSettings();
    unawaited(_soundEngine.init());

    _controller.addListener(_onControllerUpdated);
    _eventSub = _controller.events.listen(_onMoveEvent);
    _snapshotPreviousBest();

    // Only hydrate asynchronously when initialProgress was not pre-loaded in main().
    if (_ownsController && widget.initialProgress == null) {
      unawaited(_hydrateProgress());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _toastTimer?.cancel();
    _victoryDelayTimer?.cancel();
    unawaited(_eventSub?.cancel());
    _controller.removeListener(_onControllerUpdated);
    if (_ownsController) {
      _controller.dispose();
    }
    if (_ownedStorage != null) {
      unawaited(_ownedStorage!.close());
    }
    if (_ownsSoundEngine) {
      unawaited(_soundEngine.dispose());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _isAppForeground = true;
        if (!_showingSplash && !_isSheetOpen && !_controller.isCompleted) {
          if (_wasTimerRunningBeforeBackground) {
            _controller.resumeTimer();
          } else {
            _controller.clearTimerPause();
          }
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        if (_isAppForeground) {
          _isAppForeground = false;
          _wasTimerRunningBeforeBackground = _controller.isTimerRunning ||
              (_showingSplash && _shouldStartTimerAfterSplash) ||
              (_isSheetOpen && _wasTimerRunningBeforeSheet);
        }
        _controller.pauseTimer();
        // Flush exact mid-level path & elapsed timer immediately so app kill
        // or device reboot resumes right on the player's current cell.
        unawaited(_controller.persistInProgressNow());
    }
  }

  void _onSplashCompleted() {
    if (!mounted || !_showingSplash) {
      return;
    }
    setState(() {
      _showingSplash = false;
    });
    if (!_isAppForeground || _isSheetOpen || _controller.isCompleted) {
      return;
    }
    if (_shouldStartTimerAfterSplash) {
      _controller.resumeTimer();
    } else {
      // Clear pause gate without starting clock so first player gesture starts it.
      _controller.clearTimerPause();
    }
  }

  Future<void> _hydrateProgress() async {
    await _controller.loadProgress();
    if (!mounted) return;
    _syncSoundSettings();
    if (_showingSplash || !_isAppForeground || _isSheetOpen) {
      _controller.pauseTimer();
    }
    if (!_controller.isCompleted) {
      _snapshotPreviousBest();
    }
  }

  void _syncSoundSettings() {
    _soundEngine.soundEnabled = _controller.soundEnabled;
    _soundEngine.hapticsEnabled = _controller.hapticsEnabled;
  }

  void _snapshotPreviousBest() {
    _previousBestTime =
        _controller.progress.bestTimeForLevel(_controller.currentLevelNumber);
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    _syncSoundSettings();
    if (!_controller.isCompleted) {
      _snapshotPreviousBest();
    }
    setState(() {});
  }

  void _onMoveEvent(MoveEvent event) {
    if (!mounted) return;
    _soundEngine.handleMoveEvent(event);

    switch (event.type) {
      case MoveEventType.wrongOrder:
        final int expected =
            event.expectedCheckpoint ?? _controller.nextExpectedCheckpoint;
        _showCalmToast(
          DotsCopy.wrongOrderToast(expected),
          warmAccent: false,
        );
      case MoveEventType.reachedEndIncomplete:
        _showCalmToast(DotsCopy.fillAllCells, warmAccent: true);
      case MoveEventType.hintApplied:
        final String copy = event.stepsChanged > 0
            ? DotsCopy.hintRewound
            : DotsCopy.hintApplied;
        _showCalmToast(copy, warmAccent: true);
      case MoveEventType.levelLoaded:
        _victoryDelayTimer?.cancel();
        _handlingVictoryAction = false;
        _clearToast();
        _snapshotPreviousBest();
        setState(() {
          _showVictoryOverlay = false;
          _isNewRecord = false;
        });
      case MoveEventType.reset:
        _victoryDelayTimer?.cancel();
        _handlingVictoryAction = false;
        _clearToast();
        setState(() {
          _showVictoryOverlay = false;
        });
      case MoveEventType.levelWon:
        _clearToast();
        final bool beatRecord = _previousBestTime == null ||
            _controller.elapsedSeconds < _previousBestTime!;
        _victoryDelayTimer?.cancel();
        _victoryDelayTimer = Timer(DotsMotion.winModalDelay, () {
          if (!mounted || !_controller.isCompleted) return;
          setState(() {
            _isNewRecord = beatRecord;
            _showVictoryOverlay = true;
          });
        });
      case MoveEventType.stepForward:
      case MoveEventType.stepBack:
      case MoveEventType.checkpointHit:
      case MoveEventType.blocked:
        break;
    }
  }

  void _showCalmToast(String message, {required bool warmAccent}) {
    _toastTimer?.cancel();
    setState(() {
      _toastMessage = message;
      _toastIsWarmAccent = warmAccent;
    });
    _toastTimer = Timer(DotsMotion.toastVisibleDuration, () {
      if (!mounted) return;
      setState(() {
        _toastMessage = null;
      });
    });
  }

  void _clearToast() {
    _toastTimer?.cancel();
    if (_toastMessage != null) {
      setState(() {
        _toastMessage = null;
      });
    }
  }

  void _toggleSound() {
    final bool next = !_controller.soundEnabled;
    _soundEngine.soundEnabled = next;
    unawaited(_controller.setSoundEnabled(next));
    if (next) {
      unawaited(_soundEngine.playStep(2));
    }
  }

  void _toggleHaptics() {
    final bool next = !_controller.hapticsEnabled;
    _soundEngine.hapticsEnabled = next;
    unawaited(_controller.setHapticsEnabled(next));
  }

  Future<void> _openLevelPicker() async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    _wasTimerRunningBeforeSheet = _controller.isTimerRunning;
    _controller.pauseTimer();

    var selectedNewLevel = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: DotsColors.sheetSurface,
      barrierColor: DotsColors.modalScrim,
      builder: (BuildContext sheetContext) {
        return LevelPickerSheet(
          controller: _controller,
          onSelectLevel: (int levelNumber) {
            if (levelNumber == _controller.currentLevelNumber &&
                !_controller.isCompleted) {
              // Keep active puzzle path & elapsed timer intact when tapping current level.
              return;
            }
            selectedNewLevel = true;
            _controller.loadLevel(levelNumber);
          },
        );
      },
    );

    _isSheetOpen = false;
    if (mounted &&
        _isAppForeground &&
        !_showingSplash &&
        !_controller.isCompleted &&
        !selectedNewLevel) {
      if (_wasTimerRunningBeforeSheet) {
        _controller.resumeTimer();
      } else {
        _controller.clearTimerPause();
      }
    }
  }

  Future<void> _openHowToPlay() async {
    if (_isSheetOpen) return;
    _isSheetOpen = true;
    _wasTimerRunningBeforeSheet = _controller.isTimerRunning;
    _controller.pauseTimer();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: DotsColors.sheetSurface,
      barrierColor: DotsColors.modalScrim,
      builder: (BuildContext sheetContext) => const HowToPlaySheet(),
    );

    _isSheetOpen = false;
    if (mounted &&
        _isAppForeground &&
        !_showingSplash &&
        !_controller.isCompleted) {
      if (_wasTimerRunningBeforeSheet) {
        _controller.resumeTimer();
      } else {
        _controller.clearTimerPause();
      }
    }
  }

  void _handleNextLevel() {
    if (_handlingVictoryAction) return;
    _handlingVictoryAction = true;
    _victoryDelayTimer?.cancel();
    setState(() {
      _showVictoryOverlay = false;
    });
    final bool advanced = _controller.nextLevel();
    if (!advanced) {
      _handlingVictoryAction = false;
    }
  }

  void _handleReplay() {
    if (_handlingVictoryAction) return;
    _handlingVictoryAction = true;
    _victoryDelayTimer?.cancel();
    setState(() {
      _showVictoryOverlay = false;
    });
    _controller.replayCurrentLevel();
  }

  void _handleOpenLevelPickerFromVictory() {
    unawaited(_openLevelPicker());
  }

  @override
  Widget build(BuildContext context) {
    final bool showLevelOneHint = _controller.currentLevelNumber == 1 &&
        _controller.highestVisitedCheckpoint < 2 &&
        !_controller.isCompleted;

    return Scaffold(
      backgroundColor: DotsColors.canvasWarm,
      body: AmbientSkyBackground(
        animate: widget.enableAmbientAnimations,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ExcludeSemantics(
              excluding: _showingSplash ||
                  (_showVictoryOverlay && _controller.isCompleted),
              child: IgnorePointer(
                ignoring: _showingSplash,
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (
                      BuildContext context,
                      BoxConstraints outerConstraints,
                    ) {
                      final bool isCompactLandscape =
                          outerConstraints.maxHeight < 470 &&
                          outerConstraints.maxWidth >
                              outerConstraints.maxHeight;

                      if (isCompactLandscape) {
                        return _buildLandscapeLayout(
                          outerConstraints,
                          showLevelOneHint: showLevelOneHint,
                        );
                      }
                      return _buildPortraitLayout(
                        showLevelOneHint: showLevelOneHint,
                      );
                    },
                  ),
                ),
              ),
            ),

            // Frosted warm parchment Victory Overlay after cascade beat
            if (_showVictoryOverlay && _controller.isCompleted)
              VictoryOverlay(
                controller: _controller,
                isNewRecord: _isNewRecord,
                onNextLevel: _handleNextLevel,
                onReplay: _handleReplay,
                onOpenLevelPicker: _handleOpenLevelPickerFromVictory,
              ),

            // Dream Games-style Connect Games studio splash overlay
            if (_showingSplash)
              StudioSplashOverlay(
                onCompleted: _onSplashCompleted,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortraitLayout({required bool showLevelOneHint}) {
    final bool isTablet = MediaQuery.sizeOf(context).shortestSide >= 600.0;
    final double maxContentWidth = isTablet ? 600.0 : 460.0;
    final double maxBoardLimit = isTablet ? 560.0 : 420.0;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isTablet ? 20 : 18,
            vertical: isTablet ? 16 : 10,
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double effectiveTextScale =
                  MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
              final bool hudStacks =
                  constraints.maxWidth < 310.0 || effectiveTextScale > 1.35;
              final double extraTextChrome =
                  ((effectiveTextScale - 1.0).clamp(0.0, 2.5)) * 28.0;
              final double reservedVerticalChrome =
                  (hudStacks ? 286.0 : (isTablet ? 260.0 : 240.0)) +
                      extraTextChrome;
              final double minBoardSide =
                  effectiveTextScale > 1.6 ? 150.0 : 170.0;
              final double maxBoardH = math.max(
                minBoardSide,
                constraints.maxHeight - reservedVerticalChrome,
              );
              final double maxBoardW = constraints.maxWidth;
              final double boardSize = math
                  .min(maxBoardW, maxBoardH)
                  .clamp(minBoardSide, maxBoardLimit);

              return Column(
                children: <Widget>[
                  DotsTopHud(
                    controller: _controller,
                    onOpenLevelPicker: _openLevelPicker,
                    onToggleSound: _toggleSound,
                    onToggleHaptics: _toggleHaptics,
                    onOpenHowToPlay: _openHowToPlay,
                  ),
                  const Spacer(flex: 2),

                  // Docked timer pill & quiet progress strip flush above board
                  BoardStatusStrip(
                    controller: _controller,
                    boardWidth: boardSize,
                  ),
                  const SizedBox(height: 8),

                  // Centerpiece 60-120fps tactile board
                  PuzzleBoard(
                    controller: _controller,
                    boardSize: boardSize,
                    enableAmbientAnimations: widget.enableAmbientAnimations,
                  ),
                  const SizedBox(height: 14),

                  // Reserved calm feedback slot (zero layout jump!)
                  SizedBox(
                    height: 34,
                    width: double.infinity,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: DotsMotion.calmOut,
                        switchOutCurve: Curves.easeIn,
                        child: _buildFeedbackSlot(
                          showLevelOneHint: showLevelOneHint,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Bottom 3D tactile action dock (İpucu · Geri Al · Sıfırla)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildActionDock(compact: false),
                  ),

                  const Spacer(flex: 3),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeLayout(
    BoxConstraints outerConstraints, {
    required bool showLevelOneHint,
  }) {
    final double horizontalPad =
        outerConstraints.maxWidth < 600 ? 12.0 : 18.0;
    const double verticalPad = 8.0;
    const double columnGap = 16.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPad,
            vertical: verticalPad,
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // Board lip is 4.5px; leave crisp margin so board never overflows vertically.
              final double maxBoardByHeight =
                  (constraints.maxHeight - 8.0).clamp(150.0, 420.0);
              final double maxBoardByWidth =
                  (constraints.maxWidth * 0.48).clamp(150.0, 420.0);
              final double boardSize =
                  math.min(maxBoardByHeight, maxBoardByWidth);
              final double rightWidth = math.max(
                180.0,
                constraints.maxWidth - boardSize - columnGap,
              );

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Center(
                    child: PuzzleBoard(
                      controller: _controller,
                      boardSize: boardSize,
                      enableAmbientAnimations: widget.enableAmbientAnimations,
                    ),
                  ),
                  const SizedBox(width: columnGap),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        DotsTopHud(
                          controller: _controller,
                          stacked: true,
                          onOpenLevelPicker: _openLevelPicker,
                          onToggleSound: _toggleSound,
                          onToggleHaptics: _toggleHaptics,
                          onOpenHowToPlay: _openHowToPlay,
                        ),
                        BoardStatusStrip(
                          controller: _controller,
                          boardWidth: rightWidth,
                        ),
                        SizedBox(
                          height: 30,
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              switchInCurve: DotsMotion.calmOut,
                              switchOutCurve: Curves.easeIn,
                              child: _buildFeedbackSlot(
                                showLevelOneHint: showLevelOneHint,
                              ),
                            ),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _buildActionDock(compact: true),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildActionDock({required bool compact}) {
    final double gap = compact ? 14.0 : 18.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        TactileDockAction(
          key: const ValueKey<String>('dock_hint_btn'),
          icon: Icons.lightbulb_outline_rounded,
          label: DotsCopy.hintLabel,
          iconColor: _controller.activeHint != null
              ? DotsColors.goldBadgeInk
              : DotsColors.inkPrimary,
          accentGlow: _controller.activeHint != null,
          compact: compact,
          onPressed: _controller.isCompleted
              ? null
              : () => _controller.requestHint(),
        ),
        SizedBox(width: gap),
        TactileDockAction(
          key: const ValueKey<String>('dock_undo_btn'),
          icon: Icons.undo_rounded,
          label: DotsCopy.undoLabel,
          compact: compact,
          onPressed: _controller.canUndo ? () => _controller.undo() : null,
        ),
        SizedBox(width: gap),
        TactileDockAction(
          key: const ValueKey<String>('dock_reset_btn'),
          icon: Icons.refresh_rounded,
          label: DotsCopy.resetLabel,
          compact: compact,
          onPressed: _controller.canReset ? () => _controller.reset() : null,
        ),
      ],
    );
  }

  Widget _buildFeedbackSlot({required bool showLevelOneHint}) {
    if (_toastMessage != null) {
      return FittedBox(
        key: ValueKey<String>('toast_$_toastMessage'),
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: _toastIsWarmAccent
                ? DotsColors.goldBadgeBg
                : DotsColors.pillSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _toastIsWarmAccent
                  ? DotsColors.hintGlow.withOpacity(0.5)
                  : DotsColors.pillBorder,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                _toastIsWarmAccent
                    ? Icons.auto_awesome_rounded
                    : Icons.info_outline_rounded,
                size: 15,
                color: _toastIsWarmAccent
                    ? DotsColors.goldBadgeInk
                    : DotsColors.inkSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                _toastMessage!,
                maxLines: 1,
                style: DotsTypography.body(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: _toastIsWarmAccent
                      ? DotsColors.goldBadgeInk
                      : DotsColors.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (showLevelOneHint) {
      return FittedBox(
        key: const ValueKey<String>('level_one_prompt'),
        fit: BoxFit.scaleDown,
        child: Text(
          DotsCopy.levelOnePrompt,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: DotsTypography.body(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: DotsColors.inkSecondary,
          ),
        ),
      );
    }

    return const SizedBox.shrink(key: ValueKey<String>('feedback_empty'));
  }
}
