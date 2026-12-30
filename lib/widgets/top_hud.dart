import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';

/// Top bar featuring the clean centered `SEVİYE N` tappable level pill plus
/// compact understated Levels, Help, Sound, and Haptics icons.
class DotsTopHud extends StatelessWidget {
  const DotsTopHud({
    super.key,
    required this.controller,
    required this.onOpenLevelPicker,
    required this.onToggleSound,
    required this.onToggleHaptics,
    required this.onOpenHowToPlay,
    this.stacked = false,
  });

  final GameController controller;
  final VoidCallback onOpenLevelPicker;
  final VoidCallback onToggleSound;
  final VoidCallback onToggleHaptics;
  final VoidCallback onOpenHowToPlay;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final String titleText =
        DotsCopy.levelHeaderText(controller.currentLevelNumber);

    final Widget levelPill = Semantics(
      button: true,
      label: '$titleText — ${DotsCopy.levelsTitle}',
      child: GestureDetector(
        key: const ValueKey<String>('hud_level_pill'),
        behavior: HitTestBehavior.opaque,
        onTap: onOpenLevelPicker,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 40, maxHeight: 54),
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: DotsColors.pillSurface.withOpacity(0.82),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: DotsColors.pillBorder.withOpacity(0.9),
              width: 1.2,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  titleText,
                  maxLines: 1,
                  style: DotsTypography.levelHeader(
                    fontSize: 14,
                    color: DotsColors.inkPrimary,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: DotsColors.inkSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final Widget levelsBtn = _QuietIconPill(
      key: const ValueKey<String>('hud_levels_btn'),
      icon: Icons.grid_view_rounded,
      tooltip: DotsCopy.levelsTitle,
      onTap: onOpenLevelPicker,
    );
    final Widget helpBtn = _QuietIconPill(
      key: const ValueKey<String>('hud_help_btn'),
      icon: Icons.help_outline_rounded,
      tooltip: DotsCopy.howToPlayTitle,
      onTap: onOpenHowToPlay,
    );
    final Widget soundBtn = _QuietIconPill(
      key: const ValueKey<String>('hud_sound_btn'),
      icon: controller.soundEnabled
          ? Icons.volume_up_rounded
          : Icons.volume_off_rounded,
      tooltip: controller.soundEnabled
          ? DotsCopy.soundOnTooltip
          : DotsCopy.soundOffTooltip,
      active: controller.soundEnabled,
      onTap: onToggleSound,
    );
    final Widget hapticsBtn = _QuietIconPill(
      key: const ValueKey<String>('hud_haptics_btn'),
      icon: controller.hapticsEnabled
          ? Icons.vibration_rounded
          : Icons.phonelink_erase_rounded,
      tooltip: controller.hapticsEnabled
          ? DotsCopy.hapticsOnTooltip
          : DotsCopy.hapticsOffTooltip,
      active: controller.hapticsEnabled,
      onTap: onToggleHaptics,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Stack on compact landscape right columns, ultra-narrow (<310px)
        // portrait screens, or large Dynamic Type so `SEVİYE 500` never truncates.
        final double effectiveTextScale =
            MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
        final bool shouldStack = stacked ||
            constraints.maxWidth < 310.0 ||
            effectiveTextScale > 1.35;
        if (shouldStack) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Center(child: levelPill),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  levelsBtn,
                  const SizedBox(width: 4),
                  helpBtn,
                  const SizedBox(width: 4),
                  soundBtn,
                  const SizedBox(width: 4),
                  hapticsBtn,
                ],
              ),
            ],
          );
        }

        return Row(
          children: <Widget>[
            // Symmetric 2-icon left cluster so SEVİYE N sits mathematically centered
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[levelsBtn, helpBtn],
            ),
            const SizedBox(width: 4),
            Expanded(child: Center(child: levelPill)),
            const SizedBox(width: 4),
            // Symmetric 2-icon right cluster
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[soundBtn, hapticsBtn],
            ),
          ],
        );
      },
    );
  }
}

/// Docked top-left `00:00` timer pill sitting flush above the board edge (exact
/// reference mockup anatomy) paired with a quiet cell-progress indicator on the
/// top-right edge.
class BoardStatusStrip extends StatelessWidget {
  const BoardStatusStrip({
    super.key,
    required this.controller,
    required this.boardWidth,
  });

  final GameController controller;
  final double boardWidth;

  @override
  Widget build(BuildContext context) {
    final String formattedTime =
        DotsCopy.formatDuration(controller.elapsedSeconds);
    final int filled = controller.path.length;
    final int total = controller.level.totalCells;
    final double progress = controller.fillProgress.clamp(0.0, 1.0);
    final Color accentColor =
        DotsColors.checkpoint(controller.highestVisitedCheckpoint).face;

    return SizedBox(
      width: boardWidth,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          // Docked top-left timer pill matching reference mockup
          Flexible(
            flex: 5,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 46),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Container(
                  key: const ValueKey<String>('board_timer_pill'),
                  constraints: const BoxConstraints(minHeight: 34),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 5,
                  ),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: DotsColors.pillSurface,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(14),
                      topRight: Radius.circular(14),
                      bottomLeft: Radius.circular(8),
                      bottomRight: Radius.circular(8),
                    ),
                    border: Border.fromBorderSide(
                      BorderSide(color: DotsColors.pillBorder, width: 1.4),
                    ),
                  ),
                  child: Text(
                    formattedTime,
                    maxLines: 1,
                    style: DotsTypography.tabular(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: DotsColors.inkPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(width: 8),

          // Calm top-right cell coverage pill
          Flexible(
            flex: 6,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 46),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Container(
                  key: const ValueKey<String>('board_progress_pill'),
                  constraints: const BoxConstraints(minHeight: 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: DotsColors.pillSurface.withOpacity(0.9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: DotsColors.pillBorder,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 34,
                        height: 6,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              const ColoredBox(color: DotsColors.boardFrame),
                              FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: progress,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  decoration: BoxDecoration(
                                    color: accentColor,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$filled/$total',
                        maxLines: 1,
                        style: DotsTypography.tabular(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: DotsColors.inkSecondary,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuietIconPill extends StatelessWidget {
  const _QuietIconPill({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = true,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: active
                      ? DotsColors.pillSurface.withOpacity(0.92)
                      : DotsColors.actionBtnDisabled.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: DotsColors.pillBorder,
                    width: 1.2,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: active ? DotsColors.inkPrimary : DotsColors.inkMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
