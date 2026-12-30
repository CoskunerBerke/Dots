import 'package:flutter/material.dart';

/// Perceptually balanced color triplet for a numbered checkpoint tile.
@immutable
class CheckpointColorSet {
  const CheckpointColorSet({
    required this.face,
    required this.lip,
    required this.cellTint,
  });

  final Color face;
  final Color lip;
  final Color cellTint;
}

/// Exact warm sunlit parchment & OKLCH-balanced 16-color palette tokens for
/// Nokto (`2×2` through `7×7`, checkpoints `1..16`).
abstract final class DotsColors {
  // Canvas & ambient clouds
  static const Color canvasWarm = Color(0xFFFCF6E6);
  static const Color canvasCloudSoft = Color(0xFFF4EBD6);
  static const Color canvasCloudLight = Color(0xFFFFFDF6);

  // Board & grid
  static const Color boardFrame = Color(0xFFE7DCC6);
  static const Color boardFrameLip = Color(0xFFD7C7AA);
  static const Color boardSurface = Color(0xFFF3EBD8);
  static const Color cellEmpty = Color(0xFFF5EEDD);
  static const Color cellEmptyPulse = Color(0xFFEFE3C7);
  static const Color gridLine = Color(0xFFE2D6BE);

  // Pills, sheets & 3D action buttons
  static const Color pillSurface = Color(0xFFFBF5E6);
  static const Color pillBorder = Color(0xFFE5D9C2);
  static const Color sheetSurface = Color(0xFFFDF8EB);
  static const Color actionBtnFace = Color(0xFFF3EAD5);
  static const Color actionBtnLip = Color(0xFFDDD0B3);
  static const Color actionBtnDisabled = Color(0xFFEFE8D8);
  static const Color actionBtnDisabledLip = Color(0xFFE2DAC8);

  // Saga picker completion & active states
  static const Color completedTileFace = Color(0xFFE6EFE2);
  static const Color completedTileBorder = Color(0xFFB7D2B1);
  static const Color completedCheckInk = Color(0xFF1B926E);
  static const Color lockedTileFace = Color(0xFFF1EADC);
  static const Color lockedTileBorder = Color(0xFFE4DAC6);

  // Warm inks (never pure #000000)
  static const Color inkPrimary = Color(0xFF4A3F35);
  static const Color inkSecondary = Color(0xFF6C5F51);
  static const Color inkMuted = Color(0xFF8A7B6A);
  static const Color hintGlow = Color(0xFFD89B28);
  static const Color hintGlowSoft = Color(0xFFF5DCA3);

  // Lighting & tactile highlights
  static const Color tileHighlight = Color(0x42FFFFFF);
  static const Color tileDropShadow = Color(0x244A3F35);
  static const Color numeralShadow = Color(0x33000000);
  static const Color ribbonShadow = Color(0x224A3F35);
  static const Color modalScrim = Color(0x664A3F35);

  // Primary & success accents anchored to the warm checkpoint palette
  static const Color primaryCtaFace = Color(0xFF1B926E);
  static const Color primaryCtaLip = Color(0xFF116E52);
  static const Color goldBadgeBg = Color(0xFFF8E8BF);
  static const Color goldBadgeInk = Color(0xFF8A5D0A);

  /// 1-indexed 16-checkpoint sunlit rainbow palette (`1..16`, all verified
  /// >= 3.25:1 WCAG AA Large/Bold white-on-face contrast with uniform ΔL≈0.10
  /// 3D bottom lips and smooth non-muddy adjacent rainbow transitions).
  static const List<CheckpointColorSet> checkpoints = <CheckpointColorSet>[
    CheckpointColorSet(
      face: Color(0xFFD94145),
      lip: Color(0xFFAF2A2E),
      cellTint: Color(0xFFEFC8BC),
    ), // 1 - Mercan Kırmızı
    CheckpointColorSet(
      face: Color(0xFFD86624),
      lip: Color(0xFFAE4C14),
      cellTint: Color(0xFFEFD0B4),
    ), // 2 - Tarçın Turuncu
    CheckpointColorSet(
      face: Color(0xFFC18210),
      lip: Color(0xFF986307),
      cellTint: Color(0xFFEAD6B0),
    ), // 3 - Bal Kehribar
    CheckpointColorSet(
      face: Color(0xFF4F9431),
      lip: Color(0xFF387020),
      cellTint: Color(0xFFD0DAB7),
    ), // 4 - Fıstık Yaprak
    CheckpointColorSet(
      face: Color(0xFF1B926E),
      lip: Color(0xFF116E52),
      cellTint: Color(0xFFC5DAC5),
    ), // 5 - Zeytin Zümrüt
    CheckpointColorSet(
      face: Color(0xFF2185C2),
      lip: Color(0xFF156699),
      cellTint: Color(0xFFC6D7D7),
    ), // 6 - Ege Gök Mavisi
    CheckpointColorSet(
      face: Color(0xFF785BC4),
      lip: Color(0xFF593EA1),
      cellTint: Color(0xFFDACED8),
    ), // 7 - Lavanta Mor
    CheckpointColorSet(
      face: Color(0xFFA64D94),
      lip: Color(0xFF803571),
      cellTint: Color(0xFFE4CBCD),
    ), // 8 - Orkide Erik
    CheckpointColorSet(
      face: Color(0xFFC2466F),
      lip: Color(0xFF992F53),
      cellTint: Color(0xFFEAC9C5),
    ), // 9 - Gül Böğürtlen
    CheckpointColorSet(
      face: Color(0xFF3B59A8),
      lip: Color(0xFF274082),
      cellTint: Color(0xFFCCCDD1),
    ), // 10 - Gece Safir
    CheckpointColorSet(
      face: Color(0xFF17838B),
      lip: Color(0xFF0D6268),
      cellTint: Color(0xFFC5D6CB),
    ), // 11 - Deniz Petrol
    CheckpointColorSet(
      face: Color(0xFF6A8A2A),
      lip: Color(0xFF4F6A1A),
      cellTint: Color(0xFFD7D8B6),
    ), // 12 - Adaçayı Zeytin
    CheckpointColorSet(
      face: Color(0xFFC46C22),
      lip: Color(0xFF9A5013),
      cellTint: Color(0xFFEAD2B5),
    ), // 13 - Sıcak Bakır
    CheckpointColorSet(
      face: Color(0xFFC94B38),
      lip: Color(0xFF9E3323),
      cellTint: Color(0xFFEBCAC1),
    ), // 14 - Kızıl Kiremit
    CheckpointColorSet(
      face: Color(0xFF8F3D73),
      lip: Color(0xFF6B2855),
      cellTint: Color(0xFFDFC7C6),
    ), // 15 - Mürdüm Vişne
    CheckpointColorSet(
      face: Color(0xFF8C5628),
      lip: Color(0xFF663C18),
      cellTint: Color(0xFFDFCDC0),
    ), // 16 - Sıcak Kestane Bronz (6.04:1 WCAG, distinct from #3B59A8)
  ];

  /// Alias exposing the full 16-color checkpoint palette.
  static const List<CheckpointColorSet> checkpointPalette = checkpoints;

  /// Safely returns the color set for a 1-indexed checkpoint number (`1..16`).
  static CheckpointColorSet checkpoint(int number) {
    if (number <= 1) {
      return checkpoints.first;
    }
    final int index = (number - 1) % checkpoints.length;
    return checkpoints[index];
  }

  /// Computes the 22% translucent pastel tint wash blended over [cellEmpty].
  static Color cellTintFromFace(Color faceColor, {double strength = 1.0}) {
    final double t = (0.22 * strength).clamp(0.0, 0.28);
    return Color.lerp(cellEmpty, faceColor, t) ?? cellEmpty;
  }
}
