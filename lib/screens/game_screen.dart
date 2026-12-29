import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../audio/sound_engine.dart';
import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../services/storage_service.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import '../widgets/ambient_sky_background.dart';
import '../widgets/how_to_play_sheet.dart';
import '../widgets/level_picker_sheet.dart';
import '../widgets/puzzle_board.dart';
import '../widgets/tactile_button.dart';
import '../widgets/top_hud.dart';
import '../widgets/victory_overlay.dart';

/// Primary zero-friction playable game screen for Dots.
///
/// Launches directly onto the interactive board (no splash or logo gate),
/// orchestrating lifecycle timer pause/resume, `SoundEngine` event routing,
/// calm feedback toasts, modal sheets, and the victory celebration sequence.
class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    this.controller,
    this.storage,
    this.soundEngine,
    this.initialCampaignIndex,
    this.autoStartTimer = true,
    this.enableAmbientAnimations = true,
  });

  final GameController? controller;
  final StorageService? storage;
  final SoundEngine? soundEngine;
  final int? initialCampaignIndex;
  final bool autoStartTimer;
  final bool enableAmbientAnimations;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final GameController _controller;
  late final bool _ownsController;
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = GameController(
        storage: widget.storage ?? SharedPreferencesStorageService(),
        initialCampaignIndex: widget.initialCampaignIndex ?? 0,
        autoStartTimer: widget.autoStartTimer,
      );
      _ownsController = true;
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

    if (_ownsController) {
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
    if (_ownsSoundEngine) {
      unawaited(_soundEngine.dispose());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_isSheetOpen && !_controller.isCompleted) {
          _controller.resumeTimer();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _controller.pauseTimer();
    }
  }

  Future<void> _hydrateProgress() async {
    await _controller.loadProgress();
    if (!mounted) return;
    _syncSoundSettings();

    // Auto-resume highest unlocked level on returning launches when caller did
    // not pin a specific initialCampaignIndex and the player hasn't moved yet.
    if (widget.initialCampaignIndex == null &&
        _controller.mode == GameMode.campaign &&
        _controller.path.length == 1 &&
        !_controller.isCompleted) {
      final int highest = _controller.progress.highestUnlockedCampaignLevel(
        _controller.campaignLevelCount,
      );
      final int targetIndex =
          (highest - 1).clamp(0, _controller.campaignLevelCount - 1);
      if (targetIndex != _controller.campaignIndex) {
        _controller.loadCampaignLevel(targetIndex);
      }
    }

    _snapshotPreviousBest();
  }

  void _syncSoundSettings() {
    _soundEngine.soundEnabled = _controller.soundEnabled;
    _soundEngine.hapticsEnabled = _controller.hapticsEnabled;
  }

  void _snapshotPreviousBest() {
    if (_controller.mode == GameMode.campaign) {
      _previousBestTime = _controller.progress.bestTimeForCampaignLevel(
        _controller.level.levelNumber,
      );
    } else {
      _previousBestTime = null;
    }
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    _syncSoundSettings();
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
        _clearToast();
        _snapshotPreviousBest();
        setState(() {
          _showVictoryOverlay = false;
          _isNewRecord = false;
        });
      case MoveEventType.reset:
        _victoryDelayTimer?.cancel();
        _clearToast();
        setState(() {
          _showVictoryOverlay = false;
        });
      case MoveEventType.levelWon:
        _clearToast();
        final bool beatRecord = _controller.mode == GameMode.campaign &&
            (_previousBestTime == null ||
                _controller.elapsedSeconds < _previousBestTime!);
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
      unawaited(_soundEngine.playStep(1));
    }
  }

  void _toggleHaptics() {
    final bool next = !_controller.hapticsEnabled;
    _soundEngine.hapticsEnabled = next;
    unawaited(_controller.setHapticsEnabled(next));
  }

  Future<void> _openLevelPicker() async {
    _isSheetOpen = true;
    _controller.pauseTimer();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DotsColors.sheetSurface,
      barrierColor: DotsColors.modalScrim,
      builder: (BuildContext sheetContext) {
        return LevelPickerSheet(
          controller: _controller,
          onSelectCampaign: (int index) {
            _controller.loadCampaignLevel(index);
          },
          onStartEndless: (int gridSize) {
            _controller.startEndlessLevel(gridSize: gridSize);
          },
        );
      },
    );
    _isSheetOpen = false;
    if (mounted && !_controller.isCompleted) {
      _controller.resumeTimer();
    }
  }

  Future<void> _openHowToPlay() async {
    _isSheetOpen = true;
    _controller.pauseTimer();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DotsColors.sheetSurface,
      barrierColor: DotsColors.modalScrim,
      builder: (BuildContext sheetContext) => const HowToPlaySheet(),
    );
    _isSheetOpen = false;
    if (mounted && !_controller.isCompleted) {
      _controller.resumeTimer();
    }
  }

  void _handleNextLevel() {
    _victoryDelayTimer?.cancel();
    setState(() {
      _showVictoryOverlay = false;
    });
    _controller.nextLevel();
  }

  void _handleReplay() {
    _victoryDelayTimer?.cancel();
    setState(() {
      _showVictoryOverlay = false;
    });
    if (_controller.mode == GameMode.campaign) {
      _controller.loadCampaignLevel(_controller.campaignIndex);
    } else {
      _controller.startEndlessLevel(
        gridSize: _controller.level.rows,
        seed: _controller.level.seed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showLevelOneHint = _controller.mode == GameMode.campaign &&
        _controller.level.levelNumber == 1 &&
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
              excluding: _showVictoryOverlay && _controller.isCompleted,
              child: SafeArea(
                child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    child: LayoutBuilder(
                      builder: (
                        BuildContext context,
                        BoxConstraints constraints,
                      ) {
                        const double reservedVerticalChrome = 232.0;
                        final double maxBoardH = math.max(
                          170.0,
                          constraints.maxHeight - reservedVerticalChrome,
                        );
                        final double maxBoardW = constraints.maxWidth;
                        final double boardSize = math
                            .min(maxBoardW, maxBoardH)
                            .clamp(170.0, 420.0);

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
                              enableAmbientAnimations:
                                  widget.enableAmbientAnimations,
                            ),
                            const SizedBox(height: 14),

                            // Reserved calm feedback slot (zero layout jump!)
                            SizedBox(
                              height: 34,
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
                            Row(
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
                                  onPressed: _controller.isCompleted
                                      ? null
                                      : () => _controller.requestHint(),
                                ),
                                const SizedBox(width: 18),
                                TactileDockAction(
                                  key: const ValueKey<String>('dock_undo_btn'),
                                  icon: Icons.undo_rounded,
                                  label: DotsCopy.undoLabel,
                                  onPressed: _controller.canUndo
                                      ? () => _controller.undo()
                                      : null,
                                ),
                                const SizedBox(width: 18),
                                TactileDockAction(
                                  key: const ValueKey<String>('dock_reset_btn'),
                                  icon: Icons.refresh_rounded,
                                  label: DotsCopy.resetLabel,
                                  onPressed: _controller.canReset
                                      ? () => _controller.reset()
                                      : null,
                                ),
                              ],
                            ),

                            const Spacer(flex: 3),
                          ],
                        );
                      },
                    ),
                  ),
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
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedbackSlot({required bool showLevelOneHint}) {
    if (_toastMessage != null) {
      return Container(
        key: ValueKey<String>('toast_$_toastMessage'),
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
            Flexible(
              child: Text(
                _toastMessage!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DotsTypography.body(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: _toastIsWarmAccent
                      ? DotsColors.goldBadgeInk
                      : DotsColors.inkPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (showLevelOneHint) {
      return Text(
        DotsCopy.levelOnePrompt,
        key: const ValueKey<String>('level_one_prompt'),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DotsTypography.body(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: DotsColors.inkSecondary,
        ),
      );
    }

    return const SizedBox.shrink(key: ValueKey<String>('feedback_empty'));
  }
}
