import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'audio/sound_engine.dart';
import 'engine/game_controller.dart';
import 'screens/game_screen.dart';
import 'services/storage_service.dart';
import 'theme/dots_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const DotsApp());
}

/// Root Flutter application for Nokto by Connect Games — opens with a brief,
/// sunlit animated Connect Games studio splash straight onto the playable board.
class DotsApp extends StatelessWidget {
  const DotsApp({
    super.key,
    this.controller,
    this.storage,
    this.soundEngine,
    this.initialCampaignIndex,
    this.autoStartTimer = true,
    this.enableAmbientAnimations = true,
    this.showStudioSplash = true,
  });

  final GameController? controller;
  final StorageService? storage;
  final SoundEngine? soundEngine;
  final int? initialCampaignIndex;
  final bool autoStartTimer;
  final bool enableAmbientAnimations;
  final bool showStudioSplash;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: DotsCopy.appTitle,
      debugShowCheckedModeBanner: false,
      theme: DotsTheme.light(),
      home: GameScreen(
        controller: controller,
        storage: storage,
        soundEngine: soundEngine,
        initialCampaignIndex: initialCampaignIndex,
        autoStartTimer: autoStartTimer,
        enableAmbientAnimations: enableAmbientAnimations,
        showStudioSplash: showStudioSplash,
      ),
    );
  }
}
