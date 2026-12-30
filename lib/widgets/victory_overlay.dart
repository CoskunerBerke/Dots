import 'dart:ui';

import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'tactile_button.dart';

/// Sunlit frosted-parchment victory celebration sheet that glides softly over
/// the completed artwork after the domino cascade beat, including a special
/// 500/500 Grandmaster Finale on the final level.
class VictoryOverlay extends StatelessWidget {
  const VictoryOverlay({
    super.key,
    required this.controller,
    required this.isNewRecord,
    required this.onNextLevel,
    required this.onReplay,
    required this.onOpenLevelPicker,
  });

  final GameController controller;
  final bool isNewRecord;
  final VoidCallback onNextLevel;
  final VoidCallback onReplay;
  final VoidCallback onOpenLevelPicker;

  @override
  Widget build(BuildContext context) {
    final PuzzleLevel level = controller.level;
    final bool isFinalLevel = controller.isFinalLevel;
    final bool allLevelsCompleted =
        controller.progress.completedCountInRange(controller.totalLevels) ==
            controller.totalLevels;
    final bool isGrandmasterFinale = isFinalLevel && allLevelsCompleted;

    final int headlineSeed =
        level.levelNumber + controller.progress.completedCount;
    final String headline = isGrandmasterFinale
        ? DotsCopy.grandmasterHeadline
        : (isFinalLevel
            ? DotsCopy.finalLevelHeadline
            : DotsCopy.victoryHeadline(headlineSeed));

    final String subtitle =
        'Seviye ${level.levelNumber} · ${level.rows}×${level.cols}';

    final int? bestSeconds =
        controller.progress.bestTimeForLevel(level.levelNumber);

    final Size viewport = MediaQuery.sizeOf(context);
    final bool compact = viewport.height < 440;
    final bool isTablet = viewport.shortestSide >= 600.0;

    final Widget primaryButton = isFinalLevel
        ? TactileKeycapButton(
            key: const ValueKey<String>('victory_levels_btn'),
            height: compact ? 44 : 52,
            borderRadius: compact ? 15 : 18,
            lipHeight: compact ? 3.5 : 4.5,
            faceColor: DotsColors.primaryCtaFace,
            lipColor: DotsColors.primaryCtaLip,
            borderColor: null,
            onPressed: onOpenLevelPicker,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  Icons.grid_view_rounded,
                  size: compact ? 18 : 20,
                  color: Colors.white,
                ),
                const SizedBox(width: 7),
                Text(
                  DotsCopy.levelsTitle,
                  maxLines: 1,
                  style: DotsTypography.body(
                    fontSize: compact ? 15 : 16.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          )
        : TactileKeycapButton(
            key: const ValueKey<String>('victory_next_btn'),
            height: compact ? 44 : 52,
            borderRadius: compact ? 15 : 18,
            lipHeight: compact ? 3.5 : 4.5,
            faceColor: DotsColors.primaryCtaFace,
            lipColor: DotsColors.primaryCtaLip,
            borderColor: null,
            onPressed: onNextLevel,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  DotsCopy.nextLevelCta,
                  maxLines: 1,
                  style: DotsTypography.body(
                    fontSize: compact ? 15 : 16.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: compact ? 18 : 20,
                  color: Colors.white,
                ),
              ],
            ),
          );

    final Widget replayButton = TactileKeycapButton(
      key: const ValueKey<String>('victory_replay_btn'),
      height: compact ? 44 : 46,
      borderRadius: compact ? 15 : 16,
      lipHeight: 3.5,
      faceColor: DotsColors.actionBtnFace,
      lipColor: DotsColors.actionBtnLip,
      borderColor: DotsColors.pillBorder,
      onPressed: onReplay,
      child: Text(
        DotsCopy.replayCta,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DotsTypography.body(
          fontSize: compact ? 14 : 15,
          fontWeight: FontWeight.w800,
          color: DotsColors.inkPrimary,
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 380),
      curve: DotsSpringCurve(DotsMotion.sheetModal, durationSeconds: 0.44),
      builder: (BuildContext context, double value, Widget? child) {
        final double clampedOpacity = value.clamp(0.0, 1.0);
        return Stack(
          children: <Widget>[
            // Soft warm frosted backdrop
            Positioned.fill(
              child: Opacity(
                opacity: clampedOpacity,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 4.5, sigmaY: 4.5),
                  child: const ColoredBox(color: DotsColors.modalScrim),
                ),
              ),
            ),
            // Sunlit floating celebration card
            Align(
              alignment: (compact || isTablet)
                  ? Alignment.center
                  : Alignment.bottomCenter,
              child: SafeArea(
                top: compact || isTablet,
                bottom: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    compact ? 10 : 16,
                    16,
                    compact ? 10 : 18,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (compact || isTablet) ? 460 : 420,
                    ),
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - value) * 44.0),
                      child: Opacity(
                        opacity: clampedOpacity,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: viewport.height * (compact ? 0.92 : 0.85),
        ),
        child: Container(
          key: const ValueKey<String>('victory_overlay_card'),
          decoration: BoxDecoration(
            color: DotsColors.sheetSurface.withOpacity(0.97),
            borderRadius: BorderRadius.circular(compact ? 24 : 28),
            border: Border.all(
              color: DotsColors.pillBorder,
              width: 1.6,
            ),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x2E4A3F35),
                offset: Offset(0, 14),
                blurRadius: 32,
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: compact
                ? const EdgeInsets.fromLTRB(18, 14, 18, 14)
                : const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Subtle sunlit rainbow dot bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    for (var i = 1; i <= 5; i++)
                      Container(
                        width: i == 3
                            ? (compact ? 9 : 12)
                            : (compact ? 6.5 : 8),
                        height: i == 3
                            ? (compact ? 9 : 12)
                            : (compact ? 6.5 : 8),
                        margin: const EdgeInsets.symmetric(horizontal: 3.5),
                        decoration: BoxDecoration(
                          color: DotsColors.checkpoint(i).face,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                SizedBox(height: compact ? 7 : 12),

                Text(
                  headline,
                  textAlign: TextAlign.center,
                  style: DotsTypography.display(
                    fontSize: isFinalLevel
                        ? (compact ? 21 : 26)
                        : (compact ? 24 : 30),
                    color: DotsColors.inkPrimary,
                  ),
                ),
                SizedBox(height: compact ? 2 : 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: DotsTypography.body(
                    fontSize: compact ? 12.5 : 13.5,
                    color: DotsColors.inkSecondary,
                  ),
                ),

                if (isNewRecord) ...<Widget>[
                  SizedBox(height: compact ? 6 : 10),
                  Center(
                    child: Container(
                      key: const ValueKey<String>('victory_new_record_badge'),
                      padding: EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: compact ? 3 : 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: DotsColors.goldBadgeBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: DotsColors.hintGlow.withOpacity(0.45),
                          width: 1.2,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.auto_awesome_rounded,
                              size: 14,
                              color: DotsColors.goldBadgeInk,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              DotsCopy.newRecord,
                              maxLines: 1,
                              style: DotsTypography.body(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: DotsColors.goldBadgeInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],

                if (isFinalLevel) ...<Widget>[
                  SizedBox(height: compact ? 6 : 10),
                  Text(
                    isGrandmasterFinale
                        ? DotsCopy.grandmasterSubtext
                        : DotsCopy.finalLevelIncompleteSubtext,
                    key: ValueKey<String>(
                      isGrandmasterFinale
                          ? 'victory_grandmaster_subtext'
                          : 'victory_final_incomplete_subtext',
                    ),
                    textAlign: TextAlign.center,
                    style: DotsTypography.body(
                      fontSize: compact ? 12 : 13,
                      color: DotsColors.inkSecondary,
                      height: 1.35,
                    ),
                  ),
                ],

                SizedBox(height: compact ? 10 : 18),

                // Clean tabular stats strip
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _VictoryStatTile(
                        label: DotsCopy.statTime,
                        value: DotsCopy.formatDuration(
                          controller.elapsedSeconds,
                        ),
                        compact: compact,
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (bestSeconds != null) ...<Widget>[
                      Expanded(
                        child: _VictoryStatTile(
                          label: DotsCopy.statBest,
                          value: DotsCopy.formatDuration(bestSeconds),
                          compact: compact,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: _VictoryStatTile(
                        label: DotsCopy.statHints,
                        value: '${controller.hintsUsed}',
                        compact: compact,
                      ),
                    ),
                  ],
                ),

                SizedBox(height: compact ? 12 : 20),

                if (compact)
                  Row(
                    children: <Widget>[
                      Expanded(flex: 2, child: replayButton),
                      const SizedBox(width: 10),
                      Expanded(flex: 3, child: primaryButton),
                    ],
                  )
                else ...<Widget>[
                  primaryButton,
                  const SizedBox(height: 10),
                  replayButton,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VictoryStatTile extends StatelessWidget {
  const _VictoryStatTile({
    required this.label,
    required this.value,
    this.compact = false,
  });

  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: compact ? 7 : 11,
        horizontal: 8,
      ),
      decoration: BoxDecoration(
        color: DotsColors.pillSurface,
        borderRadius: BorderRadius.circular(compact ? 13 : 16),
        border: Border.all(
          color: DotsColors.pillBorder,
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: DotsTypography.body(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w700,
                color: DotsColors.inkMuted,
              ),
            ),
          ),
          SizedBox(height: compact ? 1 : 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: DotsTypography.tabular(
                fontSize: compact ? 15 : 17,
                fontWeight: FontWeight.w800,
                color: DotsColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
