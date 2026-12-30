import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';

/// Clean, fast 500-level Saga picker grouped into 50-level chapter tabs
/// (`1–50`, `51–100`, ..., `451–500`) with dynamic `Scrollable.ensureVisible`
/// tab scrolling, vertical active-tile scroll-to-view, instant jump back to
/// active level, crisp 5-column tactile tiles, and calm locked-level guidance.
class LevelPickerSheet extends StatefulWidget {
  const LevelPickerSheet({
    super.key,
    required this.controller,
    required this.onSelectLevel,
  });

  final GameController controller;
  final ValueChanged<int> onSelectLevel;

  @override
  State<LevelPickerSheet> createState() => _LevelPickerSheetState();
}

class _LevelPickerSheetState extends State<LevelPickerSheet> {
  static const int _chapterSize = 50;
  static const double _gridHorizontalPadding = 20.0;
  static const double _gridSpacing = 9.0;
  static const double _gridAspectRatio = 0.98;

  final ScrollController _chapterScrollController = ScrollController();
  final ScrollController _gridScrollController = ScrollController();
  late final List<GlobalKey> _chapterKeys;

  late int _selectedChapter;
  int _lastCrossAxisCount = 5;
  double _lastGridWidth = 360.0;
  bool _hasSelected = false;
  String? _lockedHintText;
  Timer? _lockedHintTimer;

  int get _totalLevels => widget.controller.totalLevels;

  int get _chapterCount =>
      math.max(1, (_totalLevels + _chapterSize - 1) ~/ _chapterSize);

  int _chapterIndexFor(int levelNumber) =>
      ((levelNumber - 1) ~/ _chapterSize).clamp(0, _chapterCount - 1);

  int get _currentChapter =>
      _chapterIndexFor(widget.controller.currentLevelNumber);

  @override
  void initState() {
    super.initState();
    _chapterKeys = List<GlobalKey>.generate(
      _chapterCount,
      (_) => GlobalKey(),
    );
    _selectedChapter = _currentChapter;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollChapterTabIntoView(_selectedChapter, animate: false);
      _scrollActiveTileIntoView(animate: false);
    });
  }

  @override
  void dispose() {
    _lockedHintTimer?.cancel();
    _chapterScrollController.dispose();
    _gridScrollController.dispose();
    super.dispose();
  }

  void _scrollChapterTabIntoView(int chapterIndex, {required bool animate}) {
    if (!mounted ||
        chapterIndex < 0 ||
        chapterIndex >= _chapterKeys.length) {
      return;
    }
    final BuildContext? tabContext = _chapterKeys[chapterIndex].currentContext;
    if (tabContext == null) return;
    unawaited(
      Scrollable.ensureVisible(
        tabContext,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 240) : Duration.zero,
        curve: DotsMotion.calmOut,
      ),
    );
  }

  void _scrollActiveTileIntoView({required bool animate}) {
    if (!mounted || !_gridScrollController.hasClients) return;
    final ScrollPosition pos = _gridScrollController.position;
    if (_selectedChapter != _currentChapter) {
      if (pos.pixels > 0) {
        _gridScrollController.jumpTo(0.0);
      }
      return;
    }

    final int rangeStart = _selectedChapter * _chapterSize + 1;
    final int localIndex =
        (widget.controller.currentLevelNumber - rangeStart).clamp(0, _chapterSize - 1);
    final int cols = math.max(1, _lastCrossAxisCount);
    final int row = localIndex ~/ cols;
    final double usableW =
        math.max(120.0, _lastGridWidth - _gridHorizontalPadding * 2);
    final double tileWidth = (usableW - _gridSpacing * (cols - 1)) / cols;
    final double tileHeight = tileWidth / _gridAspectRatio;
    final double rowExtent = tileHeight + _gridSpacing;

    final double tileTop = row * rowExtent;
    final double viewportH = pos.viewportDimension;
    final double centeredTarget =
        (tileTop - (viewportH - tileHeight) * 0.42).clamp(0.0, pos.maxScrollExtent);

    if (animate) {
      unawaited(
        _gridScrollController.animateTo(
          centeredTarget,
          duration: const Duration(milliseconds: 240),
          curve: DotsMotion.calmOut,
        ),
      );
    } else {
      _gridScrollController.jumpTo(centeredTarget);
    }
  }

  void _selectChapter(int chapterIndex) {
    if (chapterIndex == _selectedChapter) return;
    setState(() {
      _selectedChapter = chapterIndex;
      _lockedHintText = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollChapterTabIntoView(chapterIndex, animate: true);
      _scrollActiveTileIntoView(animate: false);
    });
  }

  void _jumpToCurrentLevelChapter() {
    final int targetChapter = _currentChapter;
    setState(() {
      _selectedChapter = targetChapter;
      _lockedHintText = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollChapterTabIntoView(targetChapter, animate: true);
      _scrollActiveTileIntoView(animate: true);
    });
  }

  void _handleLevelTap(int levelNumber, {required bool isUnlocked}) {
    if (!isUnlocked) {
      _lockedHintTimer?.cancel();
      final int unlockTarget = widget.controller.highestUnlockedLevel;
      setState(() {
        _lockedHintText = DotsCopy.levelLockedToast(unlockTarget);
      });
      _lockedHintTimer = Timer(const Duration(milliseconds: 1800), () {
        if (!mounted) return;
        setState(() {
          _lockedHintText = null;
        });
      });
      return;
    }

    if (_hasSelected) return;
    _hasSelected = true;
    // Idempotent popUntil guarantees root GameScreen can NEVER be popped even
    // under rapid double-taps or Web accessibility semantics events.
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    widget.onSelectLevel(levelNumber);
  }

  @override
  Widget build(BuildContext context) {
    final GameController controller = widget.controller;
    final LevelProgress progress = controller.progress;
    final int totalLevels = _totalLevels;
    final int completedCount = progress.completedCountInRange(totalLevels);
    final int highestUnlocked = controller.highestUnlockedLevel;
    final int currentLevel = controller.currentLevelNumber;

    final int rangeStart = _selectedChapter * _chapterSize + 1;
    final int rangeEnd = math.min(totalLevels, rangeStart + _chapterSize - 1);
    final List<PuzzleLevel> chapterLevels =
        controller.repository.levelsInRange(rangeStart, rangeEnd);

    final bool showJumpToCurrent = _selectedChapter != _currentChapter;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.min(MediaQuery.sizeOf(context).height * 0.84, 720.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Pinned drag handle & clean 2-slot header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: DotsColors.boardFrameLip,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (
                      BuildContext context,
                      BoxConstraints headerConstraints,
                    ) {
                      return Row(
                        children: <Widget>[
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  DotsCopy.levelsTitle,
                                  maxLines: 1,
                                  style: DotsTypography.display(
                                    fontSize: 23,
                                    color: DotsColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: headerConstraints.maxWidth * 0.58,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: DotsColors.pillSurface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: DotsColors.pillBorder,
                                    width: 1.2,
                                  ),
                                ),
                                child: Text(
                                  DotsCopy.completedProgressLabel(
                                    completedCount,
                                    totalLevels,
                                  ),
                                  maxLines: 1,
                                  style: DotsTypography.tabular(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: DotsColors.inkSecondary,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),

            // Horizontal 50-level chapter tabs (`1–50`..`451–500`) mounted eagerly
            // inside SingleChildScrollView so Scrollable.ensureVisible works at
            // every text scale (1.0x–2.0x) without hardcoded pixel widths.
            if (_chapterCount > 1)
              SingleChildScrollView(
                controller: _chapterScrollController,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                child: Row(
                  children: <Widget>[
                    for (var idx = 0; idx < _chapterCount; idx++) ...<Widget>[
                      if (idx > 0) const SizedBox(width: 7),
                      _buildChapterTab(
                        idx: idx,
                        totalLevels: totalLevels,
                        highestUnlocked: highestUnlocked,
                      ),
                    ],
                  ],
                ),
              ),

            // Calm inline bar for locked-level toast or "Kaldığım Yer" jump chip
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: DotsMotion.calmOut,
              child: (_lockedHintText == null && !showJumpToCurrent)
                  ? const SizedBox(height: 10)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          if (showJumpToCurrent)
                            Semantics(
                              button: true,
                              label:
                                  '${DotsCopy.jumpToCurrent} (Seviye $currentLevel)',
                              child: GestureDetector(
                                key: const ValueKey<String>(
                                  'picker_jump_current_btn',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: _jumpToCurrentLevelChapter,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DotsColors.pillSurface,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: DotsColors.primaryCtaFace
                                          .withOpacity(0.55),
                                      width: 1.2,
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        const Icon(
                                          Icons.my_location_rounded,
                                          size: 13.5,
                                          color: DotsColors.primaryCtaFace,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${DotsCopy.jumpToCurrent} ($currentLevel)',
                                          maxLines: 1,
                                          style: DotsTypography.body(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: DotsColors.primaryCtaFace,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_lockedHintText != null)
                            Container(
                              key:
                                  const ValueKey<String>('picker_locked_toast'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: DotsColors.goldBadgeBg,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: DotsColors.hintGlow.withOpacity(0.45),
                                  width: 1.1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(
                                    Icons.lock_outline_rounded,
                                    size: 13.5,
                                    color: DotsColors.goldBadgeInk,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _lockedHintText!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DotsTypography.body(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: DotsColors.goldBadgeInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
            ),

            // Fast 5-column (4-col narrow/large-text) tactile tile grid (50 levels)
            Flexible(
              child: LayoutBuilder(
                builder: (
                  BuildContext context,
                  BoxConstraints gridConstraints,
                ) {
                  final double scaledFont =
                      MediaQuery.textScalerOf(context).scale(14.0);
                  final int crossAxisCount =
                      (gridConstraints.maxWidth < 330 || scaledFont > 18.0)
                          ? 4
                          : 5;
                  _lastCrossAxisCount = crossAxisCount;
                  _lastGridWidth = gridConstraints.maxWidth;

                  return GridView.builder(
                    controller: _gridScrollController,
                    padding: const EdgeInsets.fromLTRB(
                      _gridHorizontalPadding,
                      2,
                      _gridHorizontalPadding,
                      22,
                    ),
                    itemCount: chapterLevels.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: _gridSpacing,
                      crossAxisSpacing: _gridSpacing,
                      childAspectRatio: _gridAspectRatio,
                    ),
                    itemBuilder: (BuildContext context, int idx) {
                      final PuzzleLevel level = chapterLevels[idx];
                      final int levelNum = level.levelNumber;
                      final bool isCurrent = levelNum == currentLevel;
                      final bool isCompleted =
                          progress.isLevelCompleted(levelNum);
                      final bool isUnlocked = levelNum <= highestUnlocked;
                      final int? bestTime =
                          progress.bestTimeForLevel(levelNum);

                      return _SagaLevelTile(
                        level: level,
                        isCurrent: isCurrent,
                        isCompleted: isCompleted,
                        isUnlocked: isUnlocked,
                        bestTimeSeconds: bestTime,
                        onTap: () => _handleLevelTap(
                          levelNum,
                          isUnlocked: isUnlocked,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChapterTab({
    required int idx,
    required int totalLevels,
    required int highestUnlocked,
  }) {
    final int start = idx * _chapterSize + 1;
    final int end = math.min(totalLevels, start + _chapterSize - 1);
    final bool isSelected = idx == _selectedChapter;
    final bool hasUnlocked = start <= highestUnlocked;
    final bool isCurrentRange = idx == _currentChapter;

    return KeyedSubtree(
      key: _chapterKeys[idx],
      child: Semantics(
        button: true,
        selected: isSelected,
        label: '$start ile $end arası bölümler',
        child: GestureDetector(
          key: ValueKey<String>('chapter_tab_$idx'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _selectChapter(idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 7,
            ),
            decoration: BoxDecoration(
              color: isSelected
                  ? DotsColors.inkPrimary
                  : (hasUnlocked
                      ? DotsColors.pillSurface
                      : DotsColors.lockedTileFace),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isSelected
                    ? DotsColors.inkPrimary
                    : (isCurrentRange
                        ? DotsColors.primaryCtaFace
                        : DotsColors.pillBorder),
                width: isCurrentRange && !isSelected ? 1.6 : 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '$start–$end',
                  style: DotsTypography.tabular(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: isSelected
                        ? DotsColors.canvasWarm
                        : (hasUnlocked
                            ? DotsColors.inkPrimary
                            : DotsColors.inkMuted),
                    letterSpacing: 0.2,
                  ),
                ),
                if (isCurrentRange && !isSelected) ...<Widget>[
                  const SizedBox(width: 5),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: DotsColors.primaryCtaFace,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SagaLevelTile extends StatelessWidget {
  const _SagaLevelTile({
    required this.level,
    required this.isCurrent,
    required this.isCompleted,
    required this.isUnlocked,
    required this.bestTimeSeconds,
    required this.onTap,
  });

  final PuzzleLevel level;
  final bool isCurrent;
  final bool isCompleted;
  final bool isUnlocked;
  final int? bestTimeSeconds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int num = level.levelNumber;
    final Color accent = DotsColors.checkpoint(num).face;

    final Color bgColor;
    final Color borderColor;
    final double borderWidth;

    if (isCurrent) {
      bgColor = DotsColors.cellTintFromFace(accent, strength: 0.78);
      borderColor = accent;
      borderWidth = 2.2;
    } else if (isCompleted) {
      bgColor = DotsColors.completedTileFace;
      borderColor = DotsColors.completedTileBorder;
      borderWidth = 1.3;
    } else if (isUnlocked) {
      bgColor = DotsColors.pillSurface;
      borderColor = DotsColors.pillBorder;
      borderWidth = 1.3;
    } else {
      bgColor = DotsColors.lockedTileFace;
      borderColor = DotsColors.lockedTileBorder;
      borderWidth = 1.1;
    }

    final String statusText = isCurrent
        ? 'aktif'
        : (isCompleted
            ? 'tamamlandı'
            : (isUnlocked ? 'açık' : 'kilitli'));

    return Semantics(
      button: true,
      selected: isCurrent,
      enabled: isUnlocked,
      label: 'Seviye $num, ${level.rows}x${level.cols}, $statusText',
      child: GestureDetector(
        key: ValueKey<String>('level_card_$num'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: isUnlocked && !isCompleted
                ? <BoxShadow>[
                    BoxShadow(
                      color: isCurrent
                          ? accent.withOpacity(0.18)
                          : const Color(0x124A3F35),
                      offset: const Offset(0, 2.5),
                      blurRadius: isCurrent ? 6 : 3,
                    ),
                  ]
                : null,
          ),
          child: Stack(
            children: <Widget>[
              if (isCompleted)
                const Positioned(
                  right: 4,
                  top: 4,
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 13,
                    color: DotsColors.completedCheckInk,
                  ),
                ),
              if (isCurrent && !isCompleted)
                Positioned(
                  right: 5,
                  top: 5,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              Center(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '$num',
                          maxLines: 1,
                          style: DotsTypography.display(
                            fontSize: num >= 100 ? 16 : 18,
                            fontWeight: FontWeight.w600,
                            color: isUnlocked
                                ? DotsColors.inkPrimary
                                : DotsColors.inkMuted.withOpacity(0.75),
                          ),
                        ),
                        const SizedBox(height: 1),
                        if (!isUnlocked)
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 11.5,
                            color: DotsColors.inkMuted.withOpacity(0.72),
                          )
                        else if (bestTimeSeconds != null)
                          Text(
                            DotsCopy.formatDuration(bestTimeSeconds!),
                            maxLines: 1,
                            style: DotsTypography.tabular(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: DotsColors.inkSecondary,
                              letterSpacing: 0.1,
                            ),
                          )
                        else
                          Text(
                            '${level.rows}×${level.cols}',
                            maxLines: 1,
                            style: DotsTypography.tabular(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: DotsColors.inkMuted,
                              letterSpacing: 0.1,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
