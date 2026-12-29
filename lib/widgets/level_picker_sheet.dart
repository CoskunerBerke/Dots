import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'tactile_button.dart';

/// Sleek warm-parchment Level Picker bottom sheet showing all 10 campaign
/// levels (grid badge, completion checkmark, best time) plus Endless Mode with
/// 3×3, 4×4, and 5×5 size selectors.
class LevelPickerSheet extends StatelessWidget {
  const LevelPickerSheet({
    super.key,
    required this.controller,
    required this.onSelectCampaign,
    required this.onStartEndless,
  });

  final GameController controller;
  final ValueChanged<int> onSelectCampaign;
  final ValueChanged<int> onStartEndless;

  @override
  Widget build(BuildContext context) {
    final LevelProgress progress = controller.progress;
    final List<PuzzleLevel> levels = controller.campaignLevels;
    final int completedCount = progress.completedCampaignLevels.length;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Subtle drag handle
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
              const SizedBox(height: 16),

              // Header row
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      DotsCopy.levelsTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DotsTypography.display(
                        fontSize: 24,
                        color: DotsColors.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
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
                        '$completedCount/${levels.length} Tamamlandı',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DotsTypography.tabular(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: DotsColors.inkSecondary,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Campaign 1..10 responsive card grid
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final int crossAxisCount = constraints.maxWidth >= 380 ? 2 : 2;
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: levels.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2.05,
                    ),
                    itemBuilder: (BuildContext context, int index) {
                      final PuzzleLevel level = levels[index];
                      final bool isCurrent =
                          controller.mode == GameMode.campaign &&
                          controller.campaignIndex == index;
                      final bool isCompleted = progress
                          .isCampaignLevelCompleted(level.levelNumber);
                      final int? bestTime =
                          progress.bestTimeForCampaignLevel(level.levelNumber);

                      return _CampaignLevelCard(
                        level: level,
                        isCurrent: isCurrent,
                        isCompleted: isCompleted,
                        bestTimeSeconds: bestTime,
                        onTap: () {
                          Navigator.of(context).pop();
                          onSelectCampaign(index);
                        },
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 20),
              const Divider(color: DotsColors.pillBorder, height: 1),
              const SizedBox(height: 18),

              // Endless Mode section
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    DotsCopy.endlessTitle,
                    style: DotsTypography.display(
                      fontSize: 21,
                      color: DotsColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    progress.endlessCompletedCount > 0
                        ? '${progress.endlessCompletedCount} sonsuz bulmaca çözüldü'
                        : 'Her seferinde yeni ve çözülebilir bir tahta',
                    style: DotsTypography.body(
                      fontSize: 12.5,
                      color: DotsColors.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Row(
                children: <Widget>[
                  Expanded(
                    child: _EndlessSizeButton(
                      key: const ValueKey<String>('endless_size_3'),
                      gridLabel: '3×3',
                      subtitle: 'Rahat',
                      accentColor: DotsColors.checkpoint(4).face,
                      lipColor: DotsColors.checkpoint(4).lip,
                      onTap: () {
                        Navigator.of(context).pop();
                        onStartEndless(3);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _EndlessSizeButton(
                      key: const ValueKey<String>('endless_size_4'),
                      gridLabel: '4×4',
                      subtitle: 'Dengeli',
                      accentColor: DotsColors.checkpoint(6).face,
                      lipColor: DotsColors.checkpoint(6).lip,
                      onTap: () {
                        Navigator.of(context).pop();
                        onStartEndless(4);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _EndlessSizeButton(
                      key: const ValueKey<String>('endless_size_5'),
                      gridLabel: '5×5',
                      subtitle: 'Usta',
                      accentColor: DotsColors.checkpoint(7).face,
                      lipColor: DotsColors.checkpoint(7).lip,
                      onTap: () {
                        Navigator.of(context).pop();
                        onStartEndless(5);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CampaignLevelCard extends StatelessWidget {
  const _CampaignLevelCard({
    required this.level,
    required this.isCurrent,
    required this.isCompleted,
    required this.bestTimeSeconds,
    required this.onTap,
  });

  final PuzzleLevel level;
  final bool isCurrent;
  final bool isCompleted;
  final int? bestTimeSeconds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final CheckpointColorSet accent = DotsColors.checkpoint(level.levelNumber);

    return GestureDetector(
      key: ValueKey<String>('level_card_${level.levelNumber}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: isCurrent
              ? DotsColors.cellTintFromFace(accent.face, strength: 0.72)
              : DotsColors.pillSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isCurrent ? accent.face : DotsColors.pillBorder,
            width: isCurrent ? 2.0 : 1.3,
          ),
        ),
        child: Row(
          children: <Widget>[
            // Mini 3D numbered badge
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.face,
                borderRadius: BorderRadius.circular(10),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: accent.lip,
                    offset: const Offset(0, 2.5),
                  ),
                ],
              ),
              child: Text(
                '${level.levelNumber}',
                style: DotsTypography.tileNumeral(
                  fontSize: 17,
                  isTwoDigit: level.levelNumber >= 10,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          level.title ?? 'Seviye ${level.levelNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DotsTypography.body(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: DotsColors.inkPrimary,
                          ),
                        ),
                      ),
                      if (isCompleted)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: DotsColors.checkpoint(5).face,
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: <Widget>[
                      Text(
                        '${level.rows}×${level.cols}',
                        style: DotsTypography.tabular(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DotsColors.inkMuted,
                          letterSpacing: 0.2,
                        ),
                      ),
                      if (bestTimeSeconds != null) ...<Widget>[
                        Text(
                          ' · ',
                          style: DotsTypography.body(
                            fontSize: 11.5,
                            color: DotsColors.inkMuted,
                          ),
                        ),
                        Text(
                          DotsCopy.formatDuration(bestTimeSeconds!),
                          style: DotsTypography.tabular(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: DotsColors.inkSecondary,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EndlessSizeButton extends StatelessWidget {
  const _EndlessSizeButton({
    super.key,
    required this.gridLabel,
    required this.subtitle,
    required this.accentColor,
    required this.lipColor,
    required this.onTap,
  });

  final String gridLabel;
  final String subtitle;
  final Color accentColor;
  final Color lipColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TactileKeycapButton(
      height: 58,
      borderRadius: 16,
      lipHeight: 3.5,
      faceColor: accentColor,
      lipColor: lipColor,
      borderColor: null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      semanticLabel: '$gridLabel $subtitle Sonsuz Mod',
      onPressed: onTap,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              gridLabel,
              maxLines: 1,
              style: DotsTypography.display(
                fontSize: 17,
                color: Colors.white,
                letterSpacing: 0.2,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              style: DotsTypography.body(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Colors.white.withOpacity(0.92),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
