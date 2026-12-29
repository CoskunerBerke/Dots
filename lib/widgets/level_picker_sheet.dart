import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'tactile_button.dart';

/// Sleek warm-parchment Level Picker bottom sheet showing all 10 campaign
/// levels (grid badge, completion checkmark, best time) plus Endless Mode with
/// 3×3, 4×4, and 5×5 size selectors.
class LevelPickerSheet extends StatefulWidget {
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
  State<LevelPickerSheet> createState() => _LevelPickerSheetState();
}

class _LevelPickerSheetState extends State<LevelPickerSheet> {
  bool _hasSelected = false;

  void _selectAndClose(VoidCallback action) {
    if (_hasSelected) return;
    _hasSelected = true;
    // Idempotent popUntil guarantees the root GameScreen route can NEVER be
    // accidentally popped even under rapid double-taps or Web semantics events.
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final LevelProgress progress = widget.controller.progress;
    final List<PuzzleLevel> levels = widget.controller.campaignLevels;
    final int completedCount = levels
        .where(
          (PuzzleLevel l) => progress.isCampaignLevelCompleted(l.levelNumber),
        )
        .length;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Pinned drag handle & flush-right header so title never clips on scroll
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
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
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          DotsCopy.levelsTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DotsTypography.display(
                            fontSize: 23,
                            color: DotsColors.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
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
                          style: DotsTypography.tabular(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: DotsColors.inkSecondary,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Scrollable campaign grid + Endless Mode tier selector
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Campaign 1..10 responsive grid (1-column fallback on narrow or large-text screens)
                    LayoutBuilder(
                      builder: (
                        BuildContext context,
                        BoxConstraints gridConstraints,
                      ) {
                        final double scaledFont =
                            MediaQuery.textScalerOf(context).scale(14.0);
                        final int crossAxisCount =
                            (gridConstraints.maxWidth < 330 || scaledFont > 18.0)
                                ? 1
                                : 2;
                        final double aspectRatio =
                            crossAxisCount == 1 ? 4.4 : 2.55;

                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: levels.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 9,
                            childAspectRatio: aspectRatio,
                          ),
                          itemBuilder: (BuildContext context, int index) {
                            final PuzzleLevel level = levels[index];
                            final bool isCurrent =
                                widget.controller.mode == GameMode.campaign &&
                                widget.controller.campaignIndex == index;
                            final bool isCompleted = progress
                                .isCampaignLevelCompleted(level.levelNumber);
                            final int? bestTime = progress
                                .bestTimeForCampaignLevel(level.levelNumber);

                            return _CampaignLevelCard(
                              level: level,
                              isCurrent: isCurrent,
                              isCompleted: isCompleted,
                              bestTimeSeconds: bestTime,
                              onTap: () => _selectAndClose(
                                () => widget.onSelectCampaign(index),
                              ),
                            );
                          },
                        );
                      },
                    ),

                    const SizedBox(height: 15),
                    const Divider(color: DotsColors.pillBorder, height: 1),
                    const SizedBox(height: 14),

                    // Endless Mode section
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          DotsCopy.endlessTitle,
                          style: DotsTypography.display(
                            fontSize: 20,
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
                    const SizedBox(height: 10),

                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _EndlessSizeButton(
                            key: const ValueKey<String>('endless_size_3'),
                            gridLabel: '3×3',
                            subtitle: 'Rahat',
                            accentColor: DotsColors.checkpoint(4).face,
                            lipColor: DotsColors.checkpoint(4).lip,
                            onTap: () => _selectAndClose(
                              () => widget.onStartEndless(3),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _EndlessSizeButton(
                            key: const ValueKey<String>('endless_size_4'),
                            gridLabel: '4×4',
                            subtitle: 'Dengeli',
                            accentColor: DotsColors.checkpoint(6).face,
                            lipColor: DotsColors.checkpoint(6).lip,
                            onTap: () => _selectAndClose(
                              () => widget.onStartEndless(4),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: _EndlessSizeButton(
                            key: const ValueKey<String>('endless_size_5'),
                            gridLabel: '5×5',
                            subtitle: 'Usta',
                            accentColor: DotsColors.checkpoint(7).face,
                            lipColor: DotsColors.checkpoint(7).lip,
                            onTap: () => _selectAndClose(
                              () => widget.onStartEndless(5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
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
    final String semanticTitle =
        'Seviye ${level.levelNumber}, ${level.title ?? ''}, ${level.rows}x${level.cols}';

    return Semantics(
      button: true,
      selected: isCurrent,
      label: isCompleted ? '$semanticTitle, tamamlandı' : semanticTitle,
      child: GestureDetector(
        key: ValueKey<String>('level_card_${level.levelNumber}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: isCurrent
                ? DotsColors.cellTintFromFace(accent.face, strength: 0.72)
                : DotsColors.pillSurface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: isCurrent ? accent.face : DotsColors.pillBorder,
              width: isCurrent ? 2.0 : 1.2,
            ),
          ),
          child: Row(
            children: <Widget>[
              // Mini 3D numbered badge
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.face,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: accent.lip,
                      offset: const Offset(0, 2.2),
                    ),
                  ],
                ),
                child: Text(
                  '${level.levelNumber}',
                  style: DotsTypography.tileNumeral(
                    fontSize: 16,
                    isTwoDigit: level.levelNumber >= 10,
                  ),
                ),
              ),
              const SizedBox(width: 9),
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
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: DotsColors.inkPrimary,
                            ),
                          ),
                        ),
                        if (isCompleted)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 15,
                            color: DotsColors.checkpoint(5).face,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            bestTimeSeconds != null
                                ? '${level.rows}×${level.cols} · ${DotsCopy.formatDuration(bestTimeSeconds!)}'
                                : '${level.rows}×${level.cols}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DotsTypography.tabular(
                              fontSize: 11,
                              fontWeight: bestTimeSeconds != null
                                  ? FontWeight.w800
                                  : FontWeight.w700,
                              color: bestTimeSeconds != null
                                  ? DotsColors.inkSecondary
                                  : DotsColors.inkMuted,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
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
      height: 54,
      borderRadius: 15,
      lipHeight: 3.5,
      faceColor: accentColor,
      lipColor: lipColor,
      borderColor: null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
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
                fontSize: 16.5,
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
