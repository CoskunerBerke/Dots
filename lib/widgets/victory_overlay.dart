import 'dart:ui';

import 'package:flutter/material.dart';

import '../engine/game_controller.dart';
import '../models/puzzle_models.dart';
import '../theme/dots_motion.dart';
import '../theme/dots_theme.dart';
import '../theme/dots_tokens.dart';
import 'tactile_button.dart';

/// Sunlit frosted-parchment victory celebration sheet that glides softly over
/// the completed artwork after the domino cascade beat.
class VictoryOverlay extends StatelessWidget {
  const VictoryOverlay({
    super.key,
    required this.controller,
    required this.isNewRecord,
    required this.onNextLevel,
    required this.onReplay,
  });

  final GameController controller;
  final bool isNewRecord;
  final VoidCallback onNextLevel;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    final PuzzleLevel level = controller.level;
    final bool isCampaign = controller.mode == GameMode.campaign;
    final bool allCampaignCompleted = controller.campaignLevels.every(
      (PuzzleLevel l) =>
          controller.progress.isCampaignLevelCompleted(l.levelNumber),
    );
    final bool isLastCampaignLevel =
        isCampaign && !controller.hasNextCampaignLevel;
    final bool isCampaignFinale = isLastCampaignLevel && allCampaignCompleted;

    final int headlineSeed = isCampaign
        ? level.levelNumber + controller.progress.completedCampaignLevels.length
        : controller.endlessIndex + controller.progress.endlessCompletedCount;
    final String headline = DotsCopy.victoryHeadline(headlineSeed);

    final String subtitle = isCampaign
        ? 'Seviye ${level.levelNumber}${level.title != null ? ' · ${level.title}' : ''}'
        : 'Sonsuz #${controller.endlessIndex} · ${level.rows}×${level.cols}';

    final int? bestSeconds = isCampaign
        ? controller.progress.bestTimeForCampaignLevel(level.levelNumber)
        : null;

    final String primaryCta = isCampaign
        ? (isLastCampaignLevel ? DotsCopy.enterEndlessCta : DotsCopy.nextLevelCta)
        : DotsCopy.nextEndlessCta;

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
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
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
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Container(
          key: const ValueKey<String>('victory_overlay_card'),
          decoration: BoxDecoration(
            color: DotsColors.sheetSurface.withOpacity(0.97),
            borderRadius: BorderRadius.circular(28),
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
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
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
                    width: i == 3 ? 12 : 8,
                    height: i == 3 ? 12 : 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3.5),
                    decoration: BoxDecoration(
                      color: DotsColors.checkpoint(i).face,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            Text(
              headline,
              textAlign: TextAlign.center,
              style: DotsTypography.display(
                fontSize: 30,
                color: DotsColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: DotsTypography.body(
                fontSize: 13.5,
                color: DotsColors.inkSecondary,
              ),
            ),

            if (isNewRecord && isCampaign) ...<Widget>[
              const SizedBox(height: 10),
              Center(
                child: Container(
                  key: const ValueKey<String>('victory_new_record_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: DotsColors.goldBadgeBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: DotsColors.hintGlow.withOpacity(0.45),
                      width: 1.2,
                    ),
                  ),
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
            ],

            if (isCampaignFinale) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                DotsCopy.campaignFinaleSubtext,
                textAlign: TextAlign.center,
                style: DotsTypography.body(
                  fontSize: 13,
                  color: DotsColors.inkSecondary,
                  height: 1.35,
                ),
              ),
            ],

            const SizedBox(height: 18),

            // Clean tabular stats strip
            Row(
              children: <Widget>[
                Expanded(
                  child: _VictoryStatTile(
                    label: DotsCopy.statTime,
                    value: DotsCopy.formatDuration(controller.elapsedSeconds),
                  ),
                ),
                const SizedBox(width: 10),
                if (bestSeconds != null) ...<Widget>[
                  Expanded(
                    child: _VictoryStatTile(
                      label: DotsCopy.statBest,
                      value: DotsCopy.formatDuration(bestSeconds),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: _VictoryStatTile(
                    label: DotsCopy.statHints,
                    value: '${controller.hintsUsed}',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Tactile primary CTA
            TactileKeycapButton(
              key: const ValueKey<String>('victory_next_btn'),
              height: 52,
              borderRadius: 18,
              lipHeight: 4.5,
              faceColor: DotsColors.primaryCtaFace,
              lipColor: DotsColors.primaryCtaLip,
              borderColor: null,
              onPressed: onNextLevel,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      primaryCta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DotsTypography.body(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // Secondary Replay CTA
            TactileKeycapButton(
              key: const ValueKey<String>('victory_replay_btn'),
              height: 46,
              borderRadius: 16,
              lipHeight: 3.5,
              faceColor: DotsColors.actionBtnFace,
              lipColor: DotsColors.actionBtnLip,
              borderColor: DotsColors.pillBorder,
              onPressed: onReplay,
              child: Text(
                DotsCopy.replayCta,
                style: DotsTypography.body(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: DotsColors.inkPrimary,
                ),
              ),
            ),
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
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
      decoration: BoxDecoration(
        color: DotsColors.pillSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DotsColors.pillBorder,
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: DotsTypography.body(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: DotsColors.inkMuted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: DotsTypography.tabular(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: DotsColors.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
