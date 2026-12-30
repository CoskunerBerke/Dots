import 'package:flutter/material.dart';

import 'dots_tokens.dart';

/// Typography helpers using 100% offline bundled `Fredoka` and `Nunito` fonts
/// registered in `pubspec.yaml`.
///
/// Upstream `Fredoka` omits Turkish `Ğ, ğ, Ş, ş, İ`, so `'Nunito'` is placed
/// first in [fredokaFallback] to guarantee crisp matching rounded Turkish
/// diacritics completely offline in airplane mode.
abstract final class DotsTypography {
  static const String displayFamily = 'Fredoka';
  static const String bodyFamily = 'Nunito';

  static const List<String> fredokaFallback = <String>[
    bodyFamily,
    'SF Pro Rounded',
    'Roboto',
    'sans-serif',
  ];

  static const List<String> nunitoFallback = <String>[
    'SF Pro Rounded',
    'Roboto',
    'sans-serif',
  ];

  static TextStyle display({
    double fontSize = 30,
    FontWeight fontWeight = FontWeight.w600,
    Color color = DotsColors.inkPrimary,
    double letterSpacing = -0.3,
    double? height,
    List<Shadow>? shadows,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontFamilyFallback: fredokaFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      shadows: shadows,
    );
  }

  static TextStyle tileNumeral({
    required double fontSize,
    bool isTwoDigit = false,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontFamilyFallback: fredokaFallback,
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: Colors.white,
      letterSpacing: isTwoDigit ? -0.6 : 0.0,
      height: 1.0,
      shadows: const <Shadow>[
        Shadow(
          color: DotsColors.numeralShadow,
          offset: Offset(0, 1.2),
          blurRadius: 1.8,
        ),
      ],
    );
  }

  static TextStyle body({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w700,
    Color color = DotsColors.inkSecondary,
    double letterSpacing = 0.1,
    double? height,
  }) {
    return TextStyle(
      fontFamily: bodyFamily,
      fontFamilyFallback: nunitoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static TextStyle levelHeader({
    double fontSize = 15,
    Color color = DotsColors.inkSecondary,
  }) {
    return TextStyle(
      fontFamily: bodyFamily,
      fontFamilyFallback: nunitoFallback,
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      color: color,
      letterSpacing: 1.8,
    );
  }

  static TextStyle tabular({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w800,
    Color color = DotsColors.inkPrimary,
    double letterSpacing = 0.6,
  }) {
    return TextStyle(
      fontFamily: bodyFamily,
      fontFamilyFallback: nunitoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }
}

/// Calm, natural Turkish micro-copy table for Nokto's 1 → 500 Saga.
abstract final class DotsCopy {
  static const String appTitle = 'Nokto';
  static const String studioName = 'Connect Games';
  static const String studioSignature = 'Nokto · Connect Games';
  static const String levelOnePrompt =
      "1'den başla, tüm kareleri sırayla doldur";
  static const String fillAllCells = 'Tüm kareleri doldur!';
  static const String hintApplied = 'Sonraki adımlar işaretlendi';
  static const String hintRewound = 'Yol düzeltildi, buradan devam et';

  static const String hintLabel = 'İpucu';
  static const String undoLabel = 'Geri Al';
  static const String resetLabel = 'Sıfırla';

  static const String levelsTitle = 'Bölümler';
  static const String jumpToCurrent = 'Kaldığım Yer';
  static const String howToPlayTitle = 'Nasıl Oynanır';
  static const String understoodCta = 'Anladım';
  static const String privacyPolicyTitle = 'Gizlilik Politikası';
  static const String closeCta = 'Kapat';
  static const String supportEmail = 'coskunerberke3@gmail.com';
  static const String privacyPolicyUrl =
      'https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html';

  static const String statTime = 'Süre';
  static const String statBest = 'En İyi';
  static const String statHints = 'İpucu';
  static const String newRecord = 'Yeni Rekor!';

  static const String nextLevelCta = 'Sonraki Bölüm';
  static const String replayCta = 'Tekrar Oyna';
  static const String grandmasterHeadline = '500/500 Ustalık Tamamlandı!';
  static const String grandmasterSubtext =
      "Nokto'nun tüm 500 bölümünü başarıyla tamamladın. Muhteşem bir akıştı!";
  static const String finalLevelHeadline = 'Final Bölümü Tamamlandı!';
  static const String finalLevelIncompleteSubtext =
      '500. bölümü çözdün! Kalan bölümleri Bölümler ekranından tamamlayabilirsin.';

  static const String soundOnTooltip = 'Ses Açık';
  static const String soundOffTooltip = 'Ses Kapalı';
  static const String hapticsOnTooltip = 'Titreşim Açık';
  static const String hapticsOffTooltip = 'Titreşim Kapalı';

  static const List<String> victoryHeadlines = <String>[
    'Harika Akış!',
    'Kusursuz Denge!',
    'Çok Temiz Çözdün',
    'Güzel Odaklandın',
    'Zihnin Açıldı',
    'Tam İsabet',
    'Sakin ve Net',
    'Bütün Kareler Tamam',
  ];

  static String wrongOrderToast(int expected) => 'Önce $expected sayısına git';

  static String levelLockedToast(int unlockLevel) =>
      'Önce $unlockLevel. seviyeyi tamamla';

  static String levelHeaderText(int levelNumber) => 'SEVİYE $levelNumber';

  static String completedProgressLabel(int completed, int total) =>
      '$completed/$total Tamamlandı';

  static String victoryHeadline(int seed) {
    final int idx = seed.abs() % victoryHeadlines.length;
    return victoryHeadlines[idx];
  }

  static String formatDuration(int totalSeconds) {
    final int safe = totalSeconds < 0 ? 0 : totalSeconds;
    final int minutes = safe ~/ 60;
    final int seconds = safe % 60;
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    return '$mm:$ss';
  }
}

/// Global Flutter [ThemeData] anchored to the sunlit warm parchment aesthetic
/// with 100% bundled offline typography.
abstract final class DotsTheme {
  static ThemeData light() {
    final TextTheme baseText = ThemeData.light().textTheme.apply(
      fontFamily: DotsTypography.bodyFamily,
      fontFamilyFallback: DotsTypography.nunitoFallback,
      bodyColor: DotsColors.inkPrimary,
      displayColor: DotsColors.inkPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: DotsTypography.bodyFamily,
      fontFamilyFallback: DotsTypography.nunitoFallback,
      scaffoldBackgroundColor: DotsColors.canvasWarm,
      canvasColor: DotsColors.canvasWarm,
      colorScheme: const ColorScheme.light(
        primary: DotsColors.primaryCtaFace,
        onPrimary: Colors.white,
        secondary: DotsColors.hintGlow,
        onSecondary: Colors.white,
        surface: DotsColors.sheetSurface,
        onSurface: DotsColors.inkPrimary,
        outline: DotsColors.pillBorder,
      ),
      textTheme: baseText,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: DotsColors.inkPrimary,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: DotsTypography.body(
          fontSize: 12,
          color: DotsColors.canvasWarm,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: DotsColors.sheetSurface,
        surfaceTintColor: Colors.transparent,
        constraints: BoxConstraints(maxWidth: 560),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
    );
  }
}
